/**
 * Sample client source for a firm that holds its clients as Financial Services
 * Cloud households, in the standard ("core") FSC data model:
 *
 * - A household is an Account with a PartyRelationshipGroup of type Household.
 *   The household Account's id is the CRM id sent to RetiFlo.
 * - Its members are the people related to it by AccountContactRelation.
 * - The primary person is the member flagged IsPrimaryMember.
 * - The partner is another member whose Roles include a spouse or partner role.
 * - Filing status and advisor email are RetiFlo_Filing_Status__c and
 *   RetiFlo_Advisor_Email__c on the household Account.
 *
 * A member may be a Person Account or a plain Contact; either way their person
 * details are read and written through the Contact.
 *
 * The four things that differ between household models are the constants and
 * the three load* methods below. For the FSC managed package, a household is an
 * Account of the Household record type (no group record), and the primary flag
 * is FinServ__Primary__c on the relation; everything else has the same shape.
 *
 * FSC objects and fields are reached by name at run time, so this class still
 * compiles in an org without them; there it reports itself unavailable.
 */
@SuppressWarnings('PMD.CyclomaticComplexity, PMD.CognitiveComplexity')
public with sharing class RetiFloHouseholdClientSource implements RetiFloClientSource {
    // ----- what identifies a household, its primary member and the partner -----
    private static final String GROUP_OBJECT = 'PartyRelationshipGroup';
    private static final String HOUSEHOLD_TYPE = 'Household';
    private static final String RELATION_OBJECT = 'AccountContactRelation';
    private static final String PRIMARY_FLAG = 'IsPrimaryMember';
    /** Roles, in lower case, that make a member the partner. */
    private static final Set<String> PARTNER_ROLES = new Set<String>{ 'spouse', 'partner', 'domestic partner' };
    /** The role given to a partner this class adds to a household. */
    private static final String NEW_PARTNER_ROLE = 'Spouse';

    private static final Map<String, Schema.SObjectField> CONTACT_FIELDS = Schema.SObjectType.Contact.fields.getMap();
    private static final String STATE_FIELD = CONTACT_FIELDS.containsKey('mailingstatecode') ? 'MailingStateCode' : 'MailingState';
    private static final Boolean HAS_PERSON_ACCOUNTS = CONTACT_FIELDS.containsKey('ispersonaccount');

    /** A household Account with the members that matter here. */
    private class Household {
        Account account;
        SObject primary;
        SObject partner;
    }

    /**
     * @return true when the org has the FSC household objects and the primary-member flag, and the running user can read them
     */
    public Boolean isAvailable() {
        Type groupType = Type.forName(GROUP_OBJECT);
        Type relationType = Type.forName(RELATION_OBJECT);
        if (groupType == null || relationType == null) {
            return false;
        }
        // The org having the model is not enough: the running user needs access to it too
        // (in core FSC that comes with the FinancialServicesCloudExtension permission set).
        Schema.DescribeSObjectResult groups = ((SObject) groupType.newInstance()).getSObjectType().getDescribe();
        Schema.DescribeSObjectResult relations = ((SObject) relationType.newInstance()).getSObjectType().getDescribe();
        return groups.isAccessible() && relations.isAccessible() && relations.fields.getMap().containsKey(PRIMARY_FLAG.toLowerCase());
    }

    /**
     * @param maxRows The most profiles to return
     * @return the households, by household name
     */
    public List<RetiFloClientProfile> listProfiles(Integer maxRows) {
        List<RetiFloClientProfile> profiles = new List<RetiFloClientProfile>();
        for (Household household : loadHouseholds(null, maxRows)) {
            profiles.add(toProfile(household));
        }
        return profiles;
    }

    /**
     * @param externalIds The CRM ids to look for; ids that are not household Account ids are skipped
     * @return the profiles found, by externalId as it was given
     */
    public Map<String, RetiFloClientProfile> getProfiles(Set<String> externalIds) {
        Map<Id, String> givenById = new Map<Id, String>();
        for (String externalId : externalIds ?? new Set<String>()) {
            Id accountId = toAccountId(externalId);
            if (accountId != null) {
                givenById.put(accountId, externalId);
            }
        }
        Map<String, RetiFloClientProfile> profiles = new Map<String, RetiFloClientProfile>();
        if (givenById.isEmpty()) {
            return profiles;
        }
        for (Household household : loadHouseholds(givenById.keySet(), givenById.size())) {
            RetiFloClientProfile profile = toProfile(household);
            profile.externalId = givenById.get(household.account.Id);
            profiles.put(profile.externalId, profile);
        }
        return profiles;
    }

    /**
     * @param desired A profile carrying the household Account's id as externalId and the values to write
     * @param fields The fields to write; others are left alone
     * @throws RetiFloSyncException when the id names no household, or a person detail is chosen and the household has no primary member
     */
    public void save(RetiFloClientProfile desired, Set<String> fields) {
        Id accountId = toAccountId(desired?.externalId);
        List<Household> found = accountId == null ? new List<Household>() : loadHouseholds(new Set<Id>{ accountId }, 1);
        if (found.isEmpty()) {
            throw RetiFloSyncException.of(
                RetiFloSyncException.CODE_NOT_A_CLIENT,
                'No household was found for the id "' + desired?.externalId + '".'
            );
        }
        Household household = found[0];
        Set<String> chosen = fields ?? new Set<String>();

        if (chosen.contains(RetiFloClientProfile.FILING_STATUS) || chosen.contains(RetiFloClientProfile.ADVISOR_EMAIL)) {
            Account changed = new Account(Id = household.account.Id);
            if (chosen.contains(RetiFloClientProfile.FILING_STATUS)) {
                changed.RetiFlo_Filing_Status__c = desired.filingStatus;
            }
            if (chosen.contains(RetiFloClientProfile.ADVISOR_EMAIL)) {
                changed.RetiFlo_Advisor_Email__c = desired.advisorEmail;
            }
            Database.update(changed, true, AccessLevel.USER_MODE);
        }

        Boolean touchesPrimary = intersects(chosen, RetiFloClientProfile.PRIMARY_FIELDS);
        Boolean touchesPartner =
            chosen.contains(RetiFloClientProfile.HAS_PARTNER) || intersects(chosen, RetiFloClientProfile.PARTNER_FIELDS);
        if ((touchesPrimary || touchesPartner) && household.primary == null) {
            throw RetiFloSyncException.of(
                RetiFloSyncException.CODE_INCOMPLETE,
                'The household has no primary member, so there is no person to write these details to.'
            );
        }
        if (touchesPrimary && desired.primary != null) {
            Contact primary = new Contact(Id = (Id) household.primary.get('ContactId'));
            applyPerson(primary, desired.primary, chosen, true);
            if (chosen.contains(RetiFloClientProfile.PRIMARY_EMAIL)) {
                primary.Email = desired.primary.email;
            }
            if (chosen.contains(RetiFloClientProfile.PRIMARY_STATE)) {
                primary.put(STATE_FIELD, desired.primary.state);
            }
            Database.update(primary, true, AccessLevel.USER_MODE);
        }
        if (touchesPartner) {
            savePartner(household, desired, chosen);
        }
    }

    private void savePartner(Household household, RetiFloClientProfile desired, Set<String> chosen) {
        if (desired.partner == null) {
            if (household.partner != null) {
                // RetiFlo has no partner: the member stays in the household but stops being the partner.
                SObject relation = household.partner.getSObjectType().newSObject(household.partner.Id);
                relation.put('Roles', withoutPartnerRoles((String) household.partner.get('Roles')));
                Database.update(relation, true, AccessLevel.USER_MODE);
            }
            return;
        }
        if (household.partner == null) {
            SObject relation = ((SObject) Type.forName(RELATION_OBJECT).newInstance()).getSObjectType().newSObject();
            relation.put('AccountId', household.account.Id);
            relation.put('ContactId', createPerson(household, desired.partner));
            relation.put('Roles', NEW_PARTNER_ROLE);
            relation.put('IsActive', true);
            Database.insert(relation, true, AccessLevel.USER_MODE);
            return;
        }
        Contact partner = new Contact(Id = (Id) household.partner.get('ContactId'));
        Set<String> partnerFields = chosen.contains(RetiFloClientProfile.HAS_PARTNER) ? RetiFloClientProfile.PARTNER_FIELDS : chosen;
        applyPerson(partner, desired.partner, partnerFields, false);
        Database.update(partner, true, AccessLevel.USER_MODE);
    }

    /** Creates the partner as the same kind of record the primary member is, and returns their Contact id. */
    private static Id createPerson(Household household, RetiFloModels.Person person) {
        SObject primaryContact = household.primary.getSObject('Contact');
        String lastName = String.isBlank(person.lastName) ? (String) primaryContact.get('LastName') : person.lastName;
        if (HAS_PERSON_ACCOUNTS && primaryContact.get('IsPersonAccount') == true) {
            Account created = new Account();
            created.put('RecordTypeId', primaryContact.getSObject('Account').get('RecordTypeId'));
            created.put('FirstName', person.firstName);
            created.put('LastName', lastName);
            created.put('PersonBirthdate', person.dateOfBirth);
            Database.insert(created, true, AccessLevel.USER_MODE);
            Id createdId = created.Id;
            return (Id) Database.query('SELECT PersonContactId FROM Account WHERE Id = :createdId', AccessLevel.USER_MODE)[0]
                .get('PersonContactId');
        }
        Contact createdContact = new Contact(
            AccountId = (Id) primaryContact.get('AccountId'),
            FirstName = person.firstName,
            LastName = lastName,
            Birthdate = person.dateOfBirth
        );
        Database.insert(createdContact, true, AccessLevel.USER_MODE);
        return createdContact.Id;
    }

    private static void applyPerson(Contact target, RetiFloModels.Person person, Set<String> chosen, Boolean isPrimary) {
        String firstName = isPrimary ? RetiFloClientProfile.PRIMARY_FIRST_NAME : RetiFloClientProfile.PARTNER_FIRST_NAME;
        String lastName = isPrimary ? RetiFloClientProfile.PRIMARY_LAST_NAME : RetiFloClientProfile.PARTNER_LAST_NAME;
        String dateOfBirth = isPrimary ? RetiFloClientProfile.PRIMARY_DATE_OF_BIRTH : RetiFloClientProfile.PARTNER_DATE_OF_BIRTH;
        if (chosen.contains(firstName)) {
            target.FirstName = person.firstName;
        }
        // A person must have a last name, so a blank one from RetiFlo is not written.
        if (chosen.contains(lastName) && String.isNotBlank(person.lastName)) {
            target.LastName = person.lastName;
        }
        if (chosen.contains(dateOfBirth)) {
            target.Birthdate = person.dateOfBirth;
        }
    }

    private static Boolean intersects(Set<String> chosen, Set<String> fieldGroup) {
        for (String field : fieldGroup) {
            if (chosen.contains(field)) {
                return true;
            }
        }
        return false;
    }

    private static Boolean isPartnerRole(String roles) {
        for (String role : (roles ?? '').split(';')) {
            if (PARTNER_ROLES.contains(role.trim().toLowerCase())) {
                return true;
            }
        }
        return false;
    }

    private static String withoutPartnerRoles(String roles) {
        List<String> kept = new List<String>();
        for (String role : (roles ?? '').split(';')) {
            if (String.isNotBlank(role) && !PARTNER_ROLES.contains(role.trim().toLowerCase())) {
                kept.add(role.trim());
            }
        }
        return kept.isEmpty() ? null : String.join(kept, ';');
    }

    private static Id toAccountId(String externalId) {
        if (String.isBlank(externalId) || !(externalId instanceof Id)) {
            return null;
        }
        Id recordId = (Id) externalId;
        return recordId.getSobjectType() == Account.SObjectType ? recordId : null;
    }

    // ----- loading: the three queries that know the household model -----

    private static List<Household> loadHouseholds(Set<Id> accountIds, Integer maxRows) {
        Set<Id> householdIds = loadHouseholdIds(accountIds, maxRows);
        Map<Id, Household> households = new Map<Id, Household>();
        List<Household> ordered = new List<Household>();
        for (Account account : [
            SELECT Id, Name, RetiFlo_Filing_Status__c, RetiFlo_Advisor_Email__c, Owner.Email
            FROM Account
            WHERE Id IN :householdIds
            WITH USER_MODE
            ORDER BY Name, Id
        ]) {
            Household household = new Household();
            household.account = account;
            households.put(account.Id, household);
            ordered.add(household);
        }
        for (SObject relation : loadMembers(householdIds)) {
            Household household = households.get((Id) relation.get('AccountId'));
            if (relation.get(PRIMARY_FLAG) == true) {
                household.primary = household.primary ?? relation;
            } else if (household.partner == null && isPartnerRole((String) relation.get('Roles'))) {
                household.partner = relation;
            }
        }
        return ordered;
    }

    // The query text is built from constants only; ids and the limit are bind variables.
    @SuppressWarnings('PMD.UnusedLocalVariable, PMD.ApexSOQLInjection')
    private static Set<Id> loadHouseholdIds(Set<Id> accountIds, Integer maxRows) {
        Integer rowLimit = maxRows == null || maxRows < 1 ? 1 : maxRows;
        String householdType = HOUSEHOLD_TYPE;
        String soql =
            'SELECT AccountId FROM ' +
            GROUP_OBJECT +
            ' WHERE Type = :householdType AND AccountId != null' +
            (accountIds == null ? '' : ' AND AccountId IN :accountIds') +
            ' ORDER BY Name, Id LIMIT :rowLimit';
        Set<Id> householdIds = new Set<Id>();
        for (SObject householdGroup : Database.query(soql, AccessLevel.USER_MODE)) {
            householdIds.add((Id) householdGroup.get('AccountId'));
        }
        return householdIds;
    }

    // The query text is built from constants only; the ids are a bind variable.
    @SuppressWarnings('PMD.UnusedLocalVariable, PMD.ApexSOQLInjection')
    private static List<SObject> loadMembers(Set<Id> householdIds) {
        if (householdIds.isEmpty()) {
            return new List<SObject>();
        }
        String soql =
            'SELECT Id, AccountId, ContactId, Roles, ' +
            PRIMARY_FLAG +
            ', Contact.AccountId, Contact.FirstName, Contact.LastName, Contact.Email, Contact.Birthdate, Contact.' +
            STATE_FIELD +
            (HAS_PERSON_ACCOUNTS ? ', Contact.IsPersonAccount, Contact.Account.RecordTypeId' : '') +
            ' FROM ' +
            RELATION_OBJECT +
            ' WHERE AccountId IN :householdIds AND IsActive = true ORDER BY CreatedDate, Id';
        return Database.query(soql, AccessLevel.USER_MODE);
    }

    // ----- records to profile -----

    private static RetiFloClientProfile toProfile(Household household) {
        RetiFloClientProfile profile = new RetiFloClientProfile();
        profile.externalId = household.account.Id;
        profile.accountId = household.account.Id;
        profile.primary = toPerson(household.primary, true);
        profile.partner = toPerson(household.partner, false);
        profile.contactId = (Id) household.primary?.get('ContactId');
        profile.filingStatus = household.account.RetiFlo_Filing_Status__c;
        profile.advisorEmail = household.account.RetiFlo_Advisor_Email__c;
        profile.defaultAdvisorEmail = household.account.Owner?.Email;
        // A household is listed by its own name, with the primary person's after it.
        String primaryName = RetiFloClientProfile.nameOf(profile.primary);
        profile.displayName = household.account.Name + (String.isBlank(primaryName) ? '' : ' (' + primaryName + ')');
        return profile;
    }

    private static RetiFloModels.Person toPerson(SObject relation, Boolean withContactDetails) {
        SObject contact = relation?.getSObject('Contact');
        if (contact == null) {
            return null;
        }
        RetiFloModels.Person person = new RetiFloModels.Person();
        person.firstName = (String) contact.get('FirstName');
        person.lastName = (String) contact.get('LastName');
        person.dateOfBirth = (Date) contact.get('Birthdate');
        if (withContactDetails) {
            person.email = (String) contact.get('Email');
            person.state = (String) contact.get(STATE_FIELD);
        }
        return person;
    }
}

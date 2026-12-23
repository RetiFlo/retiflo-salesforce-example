/**
 * Sample client source for a firm that holds each client as a Person Account.
 *
 * - The Person Account is the primary person; its Account id is the CRM id sent to RetiFlo.
 * - The partner is another Person Account, named through RetiFlo_Partner__pc
 *   (the Contact field RetiFlo_Partner__c as it appears on a Person Account).
 *   A Person Account that is only someone's partner is not listed as a client,
 *   and neither is one that belongs to an FSC household.
 * - Filing status and advisor email are RetiFlo_Filing_Status__pc and
 *   RetiFlo_Advisor_Email__pc; the owner's email is the fallback advisor for a create.
 *
 * Person Account fields are reached by name at run time, so this class still
 * compiles in an org without Person Accounts; there it reports itself unavailable.
 */
@SuppressWarnings('PMD.CyclomaticComplexity')
public with sharing class RetiFloPersonAccountClientSource implements RetiFloClientSource {
    private static final Map<String, Schema.SObjectField> ACCOUNT_FIELDS = Schema.SObjectType.Account.fields.getMap();
    // With State and Country picklists on, the two-letter code is in PersonMailingStateCode.
    private static final String STATE_FIELD = ACCOUNT_FIELDS.containsKey('personmailingstatecode')
        ? 'PersonMailingStateCode'
        : 'PersonMailingState';
    private static final String PARTNER_FIELD = 'RetiFlo_Partner__pc';
    private static final String PARTNER_RELATION = 'RetiFlo_Partner__pr';
    private static final String FILING_FIELD = 'RetiFlo_Filing_Status__pc';
    private static final String ADVISOR_FIELD = 'RetiFlo_Advisor_Email__pc';

    /**
     * @return true when the org has Person Accounts and the RetiFlo fields on them
     */
    public Boolean isAvailable() {
        return ACCOUNT_FIELDS.containsKey('ispersonaccount') && ACCOUNT_FIELDS.containsKey(PARTNER_FIELD.toLowerCase());
    }

    /**
     * @param maxRows The most profiles to return
     * @return the Person Accounts that are clients, by last then first name
     */
    public List<RetiFloClientProfile> listProfiles(Integer maxRows) {
        Set<Id> partnerContactIds = new Set<Id>();
        String partnerQuery = 'SELECT ' + PARTNER_FIELD + ' FROM Account WHERE IsPersonAccount = true AND ' + PARTNER_FIELD + ' != null';
        for (Account holder : (List<Account>) Database.query(partnerQuery, AccessLevel.USER_MODE)) {
            partnerContactIds.add((Id) holder.get(PARTNER_FIELD));
        }
        List<RetiFloClientProfile> profiles = new List<RetiFloClientProfile>();
        for (Account person : query(null, maxRows)) {
            // Someone's partner who names no partner of their own rides on the other person's plan.
            Id personContactId = (Id) person.get('PersonContactId');
            if (partnerContactIds.contains(personContactId) && person.get(PARTNER_FIELD) == null) {
                continue;
            }
            // A member of an FSC household is part of that household's client, not a client of their own.
            if (RetiFloHouseholdMembers.contactIds().contains(personContactId)) {
                continue;
            }
            profiles.add(toProfile(person));
        }
        return profiles;
    }

    /**
     * @param externalIds The CRM ids to look for; ids that are not Person Account ids are skipped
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
        for (Account person : query(givenById.keySet(), givenById.size())) {
            RetiFloClientProfile profile = toProfile(person);
            profile.externalId = givenById.get(person.Id);
            profiles.put(profile.externalId, profile);
        }
        return profiles;
    }

    /**
     * @param desired A profile carrying the Person Account's id as externalId and the values to write
     * @param fields The fields to write; others are left alone
     * @throws RetiFloSyncException when the id names no Person Account
     */
    public void save(RetiFloClientProfile desired, Set<String> fields) {
        Id accountId = toAccountId(desired?.externalId);
        List<Account> found = accountId == null ? new List<Account>() : query(new Set<Id>{ accountId }, 1);
        if (found.isEmpty()) {
            throw RetiFloSyncException.of(
                RetiFloSyncException.CODE_NOT_A_CLIENT,
                'No Person Account client was found for the id "' + desired?.externalId + '".'
            );
        }
        Account current = found[0];
        Account changed = new Account(Id = current.Id);
        Set<String> chosen = fields ?? new Set<String>();
        if (desired.primary != null) {
            putIfChosen(changed, 'FirstName', desired.primary.firstName, chosen, RetiFloClientProfile.PRIMARY_FIRST_NAME);
            // A person must have a last name, so a blank one from RetiFlo is not written.
            if (String.isNotBlank(desired.primary.lastName)) {
                putIfChosen(changed, 'LastName', desired.primary.lastName, chosen, RetiFloClientProfile.PRIMARY_LAST_NAME);
            }
            putIfChosen(changed, 'PersonEmail', desired.primary.email, chosen, RetiFloClientProfile.PRIMARY_EMAIL);
            putIfChosen(changed, 'PersonBirthdate', desired.primary.dateOfBirth, chosen, RetiFloClientProfile.PRIMARY_DATE_OF_BIRTH);
            putIfChosen(changed, STATE_FIELD, desired.primary.state, chosen, RetiFloClientProfile.PRIMARY_STATE);
        }
        putIfChosen(changed, FILING_FIELD, desired.filingStatus, chosen, RetiFloClientProfile.FILING_STATUS);
        putIfChosen(changed, ADVISOR_FIELD, desired.advisorEmail, chosen, RetiFloClientProfile.ADVISOR_EMAIL);
        savePartner(current, changed, desired, chosen);
        Database.update(changed, true, AccessLevel.USER_MODE);
    }

    private void savePartner(Account current, Account changed, RetiFloClientProfile desired, Set<String> chosen) {
        Boolean wholePartner = chosen.contains(RetiFloClientProfile.HAS_PARTNER);
        Boolean somePartnerField = false;
        for (String field : RetiFloClientProfile.PARTNER_FIELDS) {
            somePartnerField = somePartnerField || chosen.contains(field);
        }
        if (!wholePartner && !somePartnerField) {
            return;
        }
        Id partnerContactId = (Id) current.get(PARTNER_FIELD);
        if (desired.partner == null) {
            // RetiFlo has no partner: unlink, but keep the person's own Person Account.
            changed.put(PARTNER_FIELD, null);
        } else if (partnerContactId == null) {
            Account created = new Account();
            created.put('RecordTypeId', current.get('RecordTypeId'));
            created.put('FirstName', desired.partner.firstName);
            created.put('LastName', String.isBlank(desired.partner.lastName) ? current.get('LastName') : desired.partner.lastName);
            created.put('PersonBirthdate', desired.partner.dateOfBirth);
            Database.insert(created, true, AccessLevel.USER_MODE);
            Id createdId = created.Id;
            Account withContact = (Account) Database.query(
                'SELECT PersonContactId FROM Account WHERE Id = :createdId',
                AccessLevel.USER_MODE
            )[0];
            changed.put(PARTNER_FIELD, withContact.get('PersonContactId'));
        } else {
            // The partner is a Person Account too; its person details are written through its Contact.
            Contact partner = new Contact(Id = partnerContactId);
            Set<String> partnerFields = wholePartner ? RetiFloClientProfile.PARTNER_FIELDS : chosen;
            if (partnerFields.contains(RetiFloClientProfile.PARTNER_FIRST_NAME)) {
                partner.FirstName = desired.partner.firstName;
            }
            if (partnerFields.contains(RetiFloClientProfile.PARTNER_LAST_NAME) && String.isNotBlank(desired.partner.lastName)) {
                partner.LastName = desired.partner.lastName;
            }
            if (partnerFields.contains(RetiFloClientProfile.PARTNER_DATE_OF_BIRTH)) {
                partner.Birthdate = desired.partner.dateOfBirth;
            }
            Database.update(partner, true, AccessLevel.USER_MODE);
        }
    }

    @SuppressWarnings('PMD.ExcessiveParameterList')
    private static void putIfChosen(Account target, String fieldName, Object value, Set<String> chosen, String profileField) {
        if (chosen.contains(profileField)) {
            target.put(fieldName, value);
        }
    }

    private static Id toAccountId(String externalId) {
        if (String.isBlank(externalId) || !(externalId instanceof Id)) {
            return null;
        }
        Id recordId = (Id) externalId;
        return recordId.getSobjectType() == Account.SObjectType ? recordId : null;
    }

    // The query text is built from constants only; ids and the limit are bind variables.
    @SuppressWarnings('PMD.UnusedLocalVariable, PMD.ApexSOQLInjection')
    private static List<Account> query(Set<Id> accountIds, Integer maxRows) {
        Integer rowLimit = maxRows == null || maxRows < 1 ? 1 : maxRows;
        String soql =
            'SELECT Id, RecordTypeId, PersonContactId, FirstName, LastName, PersonEmail, PersonBirthdate, ' +
            STATE_FIELD +
            ', ' +
            FILING_FIELD +
            ', ' +
            ADVISOR_FIELD +
            ', Owner.Email, ' +
            PARTNER_FIELD +
            ', ' +
            PARTNER_RELATION +
            '.FirstName, ' +
            PARTNER_RELATION +
            '.LastName, ' +
            PARTNER_RELATION +
            '.Birthdate FROM Account WHERE IsPersonAccount = true' +
            (accountIds == null ? '' : ' AND Id IN :accountIds') +
            ' ORDER BY LastName, FirstName, Id LIMIT :rowLimit';
        return (List<Account>) Database.query(soql, AccessLevel.USER_MODE);
    }

    private static RetiFloClientProfile toProfile(Account person) {
        RetiFloClientProfile profile = new RetiFloClientProfile();
        profile.externalId = person.Id;
        profile.accountId = person.Id;
        profile.contactId = (Id) person.get('PersonContactId');
        profile.primary = new RetiFloModels.Person();
        profile.primary.firstName = (String) person.get('FirstName');
        profile.primary.lastName = (String) person.get('LastName');
        profile.primary.email = (String) person.get('PersonEmail');
        profile.primary.dateOfBirth = (Date) person.get('PersonBirthdate');
        profile.primary.state = (String) person.get(STATE_FIELD);
        SObject partner = person.getSObject(PARTNER_RELATION);
        if (partner != null) {
            profile.partner = new RetiFloModels.Person();
            profile.partner.firstName = (String) partner.get('FirstName');
            profile.partner.lastName = (String) partner.get('LastName');
            profile.partner.dateOfBirth = (Date) partner.get('Birthdate');
        }
        profile.filingStatus = (String) person.get(FILING_FIELD);
        profile.advisorEmail = (String) person.get(ADVISOR_FIELD);
        profile.defaultAdvisorEmail = (String) person.getSObject('Owner')?.get('Email');
        profile.displayName = RetiFloClientProfile.nameOf(profile.primary);
        return profile;
    }
}

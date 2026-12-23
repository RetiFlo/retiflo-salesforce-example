/**
 * Sample client source for a firm that holds each client as a plain Contact.
 *
 * - The Contact is the primary person; its id is the CRM id sent to RetiFlo.
 * - The partner is the Contact named in RetiFlo_Partner__c. A Contact that is
 *   only someone's partner is not listed as a client of its own, and neither
 *   is one that belongs to an FSC household.
 * - Filing status and advisor email are RetiFlo_Filing_Status__c and
 *   RetiFlo_Advisor_Email__c on the Contact; the owner's email is the fallback
 *   advisor for a create.
 * - Person Accounts' contacts are left to the Person Account source.
 *
 * To adapt it to another model, copy the class, change what is read in
 * query() and toProfile() and what is written in save(), and register the
 * copy with a RetiFlo_Client_Source__mdt record.
 */
public with sharing class RetiFloContactClientSource implements RetiFloClientSource {
    private static final Map<String, Schema.SObjectField> CONTACT_FIELDS = Schema.SObjectType.Contact.fields.getMap();
    // With State and Country picklists on, the two-letter code is in MailingStateCode.
    private static final String STATE_FIELD = CONTACT_FIELDS.containsKey('mailingstatecode') ? 'MailingStateCode' : 'MailingState';
    private static final Boolean HAS_PERSON_ACCOUNTS = CONTACT_FIELDS.containsKey('ispersonaccount');

    /**
     * @return true: every org has Contacts
     */
    public Boolean isAvailable() {
        return true;
    }

    /**
     * @param maxRows The most profiles to return
     * @return the Contacts that are clients, by last then first name
     */
    public List<RetiFloClientProfile> listProfiles(Integer maxRows) {
        Set<Id> partnersOnly = new Set<Id>();
        for (Contact holder : [SELECT RetiFlo_Partner__c FROM Contact WHERE RetiFlo_Partner__c != NULL WITH USER_MODE]) {
            partnersOnly.add(holder.RetiFlo_Partner__c);
        }
        List<RetiFloClientProfile> profiles = new List<RetiFloClientProfile>();
        for (Contact person : query(null, maxRows)) {
            // Someone's partner who names no partner of their own rides on the other Contact's plan.
            if (partnersOnly.contains(person.Id) && person.RetiFlo_Partner__c == null) {
                continue;
            }
            // A member of an FSC household is part of that household's client, not a client of their own.
            if (RetiFloHouseholdMembers.contactIds().contains(person.Id)) {
                continue;
            }
            profiles.add(toProfile(person));
        }
        return profiles;
    }

    /**
     * @param externalIds The CRM ids to look for; ids that are not Contact ids are skipped
     * @return the profiles found, by externalId as it was given
     */
    public Map<String, RetiFloClientProfile> getProfiles(Set<String> externalIds) {
        Map<Id, String> givenById = new Map<Id, String>();
        for (String externalId : externalIds ?? new Set<String>()) {
            Id contactId = toContactId(externalId);
            if (contactId != null) {
                givenById.put(contactId, externalId);
            }
        }
        Map<String, RetiFloClientProfile> profiles = new Map<String, RetiFloClientProfile>();
        if (givenById.isEmpty()) {
            return profiles;
        }
        for (Contact person : query(givenById.keySet(), givenById.size())) {
            RetiFloClientProfile profile = toProfile(person);
            profile.externalId = givenById.get(person.Id);
            profiles.put(profile.externalId, profile);
        }
        return profiles;
    }

    /**
     * @param desired A profile carrying the Contact's id as externalId and the values to write
     * @param fields The fields to write; others are left alone
     * @throws RetiFloSyncException when the id names no client Contact
     */
    public void save(RetiFloClientProfile desired, Set<String> fields) {
        Id contactId = toContactId(desired?.externalId);
        List<Contact> found = contactId == null ? new List<Contact>() : query(new Set<Id>{ contactId }, 1);
        if (found.isEmpty()) {
            throw RetiFloSyncException.of(
                RetiFloSyncException.CODE_NOT_A_CLIENT,
                'No client Contact was found for the id "' + desired?.externalId + '".'
            );
        }
        Contact current = found[0];
        Contact changed = new Contact(Id = current.Id);
        Set<String> chosen = fields ?? new Set<String>();
        if (desired.primary != null) {
            applyPerson(changed, desired.primary, chosen, true);
            if (chosen.contains(RetiFloClientProfile.PRIMARY_EMAIL)) {
                changed.Email = desired.primary.email;
            }
            if (chosen.contains(RetiFloClientProfile.PRIMARY_STATE)) {
                changed.put(STATE_FIELD, desired.primary.state);
            }
        }
        if (chosen.contains(RetiFloClientProfile.FILING_STATUS)) {
            changed.RetiFlo_Filing_Status__c = desired.filingStatus;
        }
        if (chosen.contains(RetiFloClientProfile.ADVISOR_EMAIL)) {
            changed.RetiFlo_Advisor_Email__c = desired.advisorEmail;
        }
        savePartner(current, changed, desired, chosen);
        Database.update(changed, true, AccessLevel.USER_MODE);
    }

    private void savePartner(Contact current, Contact changed, RetiFloClientProfile desired, Set<String> chosen) {
        Boolean wholePartner = chosen.contains(RetiFloClientProfile.HAS_PARTNER);
        Boolean somePartnerField = false;
        for (String field : RetiFloClientProfile.PARTNER_FIELDS) {
            somePartnerField = somePartnerField || chosen.contains(field);
        }
        if (!wholePartner && !somePartnerField) {
            return;
        }
        if (desired.partner == null) {
            // RetiFlo has no partner: unlink, but keep the person's Contact.
            changed.RetiFlo_Partner__c = null;
        } else if (current.RetiFlo_Partner__c == null) {
            Contact created = new Contact(
                AccountId = current.AccountId,
                FirstName = desired.partner.firstName,
                LastName = String.isBlank(desired.partner.lastName) ? current.LastName : desired.partner.lastName,
                Birthdate = desired.partner.dateOfBirth
            );
            Database.insert(created, true, AccessLevel.USER_MODE);
            changed.RetiFlo_Partner__c = created.Id;
        } else {
            Contact partner = new Contact(Id = current.RetiFlo_Partner__c);
            Set<String> partnerFields = wholePartner ? RetiFloClientProfile.PARTNER_FIELDS : chosen;
            applyPerson(partner, desired.partner, partnerFields, false);
            Database.update(partner, true, AccessLevel.USER_MODE);
        }
    }

    private static void applyPerson(Contact target, RetiFloModels.Person person, Set<String> chosen, Boolean isPrimary) {
        String firstName = isPrimary ? RetiFloClientProfile.PRIMARY_FIRST_NAME : RetiFloClientProfile.PARTNER_FIRST_NAME;
        String lastName = isPrimary ? RetiFloClientProfile.PRIMARY_LAST_NAME : RetiFloClientProfile.PARTNER_LAST_NAME;
        String dateOfBirth = isPrimary ? RetiFloClientProfile.PRIMARY_DATE_OF_BIRTH : RetiFloClientProfile.PARTNER_DATE_OF_BIRTH;
        if (chosen.contains(firstName)) {
            target.FirstName = person.firstName;
        }
        // A Contact must have a last name, so a blank one from RetiFlo is not written.
        if (chosen.contains(lastName) && String.isNotBlank(person.lastName)) {
            target.LastName = person.lastName;
        }
        if (chosen.contains(dateOfBirth)) {
            target.Birthdate = person.dateOfBirth;
        }
    }

    private static Id toContactId(String externalId) {
        if (String.isBlank(externalId) || !(externalId instanceof Id)) {
            return null;
        }
        Id recordId = (Id) externalId;
        return recordId.getSobjectType() == Contact.SObjectType ? recordId : null;
    }

    // The query text is built from constants only; ids and the limit are bind variables.
    @SuppressWarnings('PMD.UnusedLocalVariable, PMD.ApexSOQLInjection')
    private static List<Contact> query(Set<Id> contactIds, Integer maxRows) {
        Integer rowLimit = maxRows == null || maxRows < 1 ? 1 : maxRows;
        List<String> filters = new List<String>();
        if (contactIds != null) {
            filters.add('Id IN :contactIds');
        }
        if (HAS_PERSON_ACCOUNTS) {
            filters.add('IsPersonAccount = false');
        }
        String soql =
            'SELECT Id, AccountId, FirstName, LastName, Email, Birthdate, ' +
            STATE_FIELD +
            ', RetiFlo_Filing_Status__c, RetiFlo_Advisor_Email__c, Owner.Email, RetiFlo_Partner__c,' +
            ' RetiFlo_Partner__r.FirstName, RetiFlo_Partner__r.LastName, RetiFlo_Partner__r.Birthdate' +
            ' FROM Contact' +
            (filters.isEmpty() ? '' : ' WHERE ' + String.join(filters, ' AND ')) +
            ' ORDER BY LastName, FirstName, Id LIMIT :rowLimit';
        return (List<Contact>) Database.query(soql, AccessLevel.USER_MODE);
    }

    private static RetiFloClientProfile toProfile(Contact person) {
        RetiFloClientProfile profile = new RetiFloClientProfile();
        profile.externalId = person.Id;
        profile.contactId = person.Id;
        profile.accountId = person.AccountId;
        profile.primary = new RetiFloModels.Person();
        profile.primary.firstName = person.FirstName;
        profile.primary.lastName = person.LastName;
        profile.primary.email = person.Email;
        profile.primary.dateOfBirth = person.Birthdate;
        profile.primary.state = (String) person.get(STATE_FIELD);
        if (person.RetiFlo_Partner__c != null) {
            profile.partner = new RetiFloModels.Person();
            profile.partner.firstName = person.RetiFlo_Partner__r.FirstName;
            profile.partner.lastName = person.RetiFlo_Partner__r.LastName;
            profile.partner.dateOfBirth = person.RetiFlo_Partner__r.Birthdate;
        }
        profile.filingStatus = person.RetiFlo_Filing_Status__c;
        profile.advisorEmail = person.RetiFlo_Advisor_Email__c;
        profile.defaultAdvisorEmail = person.Owner?.Email;
        profile.displayName = RetiFloClientProfile.nameOf(profile.primary);
        return profile;
    }
}

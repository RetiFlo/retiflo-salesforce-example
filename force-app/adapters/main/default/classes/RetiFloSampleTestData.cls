/**
 * Builds the records the sample client sources' tests need.
 */
@IsTest
public class RetiFloSampleTestData {
    private static final Boolean HAS_STATE_PICKLISTS = Schema.SObjectType.Contact.fields.getMap().containsKey('mailingstatecode');

    /**
     * @param name The account's name
     * @return an inserted business Account
     */
    public static Account createAccount(String name) {
        Account household = new Account(Name = name);
        insert household;
        return household;
    }

    /**
     * Builds client Contacts without inserting them: singles in Iowa.
     * @param accountId The Account to put them under
     * @param count How many to build
     * @return the Contacts, named Client 0001, Client 0002, ...
     */
    public static List<Contact> buildSingles(Id accountId, Integer count) {
        List<Contact> people = new List<Contact>();
        for (Integer i = 1; i <= count; i++) {
            Contact person = new Contact(
                AccountId = accountId,
                FirstName = 'Client',
                LastName = String.valueOf(i).leftPad(4, '0'),
                Email = 'client' + i + '@example.com',
                Birthdate = Date.newInstance(1960, 1, 1).addDays(i),
                RetiFlo_Filing_Status__c = 'single'
            );
            setState(person, 'IA');
            people.add(person);
        }
        return people;
    }

    /**
     * Creates a couple: a primary Contact naming a partner Contact.
     * @param accountId The Account to put them under
     * @param lastName The couple's last name
     * @return the inserted primary Contact, with RetiFlo_Partner__c set
     */
    public static Contact createCouple(Id accountId, String lastName) {
        Contact partner = new Contact(
            AccountId = accountId,
            FirstName = 'Layne',
            LastName = lastName,
            Birthdate = Date.newInstance(1970, 9, 30)
        );
        insert partner;
        Contact primary = new Contact(
            AccountId = accountId,
            FirstName = 'Chris',
            LastName = lastName,
            Email = 'chris.' + lastName.toLowerCase() + '@example.com',
            Birthdate = Date.newInstance(1968, 4, 12),
            RetiFlo_Partner__c = partner.Id,
            RetiFlo_Filing_Status__c = 'married_filing_jointly',
            RetiFlo_Advisor_Email__c = 'jay@smithassoc.example'
        );
        setState(primary, 'IA');
        insert primary;
        return primary;
    }

    /**
     * Sets a Contact's mailing state whichever way the org stores it.
     * @param person The Contact
     * @param stateCode The two-letter state code
     */
    public static void setState(Contact person, String stateCode) {
        if (HAS_STATE_PICKLISTS) {
            person.put('MailingCountryCode', 'US');
            person.put('MailingStateCode', stateCode);
        } else {
            person.MailingState = stateCode;
        }
    }

    /**
     * Creates a Person Account. Call only where Person Accounts are enabled.
     * @param firstName First name
     * @param lastName Last name
     * @param dateOfBirth Date of birth
     * @return the inserted Person Account, with PersonContactId and RecordTypeId read back
     */
    public static Account createPersonAccount(String firstName, String lastName, Date dateOfBirth) {
        SObject recordType = Database.query(
            'SELECT Id FROM RecordType WHERE SobjectType = \'Account\' AND IsPersonType = true AND IsActive = true LIMIT 1'
        )[0];
        Account person = new Account();
        person.put('RecordTypeId', recordType.Id);
        person.put('FirstName', firstName);
        person.put('LastName', lastName);
        person.put('PersonEmail', (firstName + '.' + lastName).toLowerCase() + '@example.com');
        person.put('PersonBirthdate', dateOfBirth);
        if (Schema.SObjectType.Account.fields.getMap().containsKey('personmailingstatecode')) {
            person.put('PersonMailingCountryCode', 'US');
            person.put('PersonMailingStateCode', 'IA');
        } else {
            person.put('PersonMailingState', 'IA');
        }
        insert person;
        Id personId = person.Id;
        return (Account) Database.query('SELECT Id, RecordTypeId, PersonContactId, LastName FROM Account WHERE Id = :personId')[0];
    }

    /**
     * Creates an FSC household: an Account with a household group. Call only where FSC households are enabled.
     * @param name The household's name
     * @return the inserted household Account
     */
    public static Account createHousehold(String name) {
        Account household = new Account(Name = name);
        insert household;
        SObject householdGroup = ((SObject) Type.forName('PartyRelationshipGroup').newInstance()).getSObjectType().newSObject();
        householdGroup.put('Name', name);
        householdGroup.put('AccountId', household.Id);
        householdGroup.put('Type', 'Household');
        insert householdGroup;
        return household;
    }

    /**
     * Makes a person a member of a household.
     * @param householdId The household Account
     * @param contactId The person's Contact (a Person Account's PersonContactId, or a plain Contact)
     * @param isPrimary Whether the person is the household's primary member
     * @param roles The member's roles, or null
     * @return the inserted relation
     */
    public static SObject addMember(Id householdId, Id contactId, Boolean isPrimary, String roles) {
        SObject relation = ((SObject) Type.forName('AccountContactRelation').newInstance()).getSObjectType().newSObject();
        relation.put('AccountId', householdId);
        relation.put('ContactId', contactId);
        relation.put('IsPrimaryMember', isPrimary);
        relation.put('Roles', roles);
        relation.put('IsActive', true);
        insert relation;
        return relation;
    }
}

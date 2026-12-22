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
}

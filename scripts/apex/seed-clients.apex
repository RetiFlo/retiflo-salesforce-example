// Seeds fictitious clients for the Contact model, to try the RetiFlo Sync screen.
// Run:  sf apex run --file scripts/apex/seed-clients.apex
// Safe to run twice: it does nothing when the sample Account already exists.
// Every person is invented and every email is at example.com.

String SAMPLE_ACCOUNT = 'RetiFlo Sample Clients (Contacts)';
if (![SELECT Id FROM Account WHERE Name = :SAMPLE_ACCOUNT LIMIT 1].isEmpty()) {
    System.debug('Sample clients already exist; nothing was created.');
    return;
}
// RetiFlo needs an advisor of the firm for each client. The screen sends a client's advisor email, or
// when the client has none, the email of the Salesforce user who owns the record.
//
// ADVISOR_EMAIL: the email an advisor of the firm signs in to RetiFlo with.
// OWNER_USERNAME: the username of a Salesforce user whose email is an advisor's RetiFlo sign-in email.
//
// - Both null: no client gets an advisor email and you own every record.
// - Only ADVISOR_EMAIL: every client gets that advisor email.
// - Only OWNER_USERNAME: no client gets an advisor email and that user owns every client.
// - Both: the clients alternate. One gets the advisor email; the next has none and is owned by that user.
String ADVISOR_EMAIL = null;
String OWNER_USERNAME = null;

Id advisorOwnerId = null;
if (OWNER_USERNAME != null) {
    List<User> owners = [SELECT Id FROM User WHERE Username = :OWNER_USERNAME AND IsActive = true LIMIT 1];
    if (owners.isEmpty()) {
        System.debug('No active user has the username ' + OWNER_USERNAME + '; nothing was created.');
        return;
    }
    advisorOwnerId = owners[0].Id;
}

Account sample = new Account(Name = SAMPLE_ACCOUNT);
insert sample;

Boolean statePicklists = Schema.SObjectType.Contact.fields.getMap().containsKey('mailingstatecode');

// first, last, date of birth, state, filing status, partner first name (or null), partner date of birth
List<List<String>> people = new List<List<String>>{
    // Complete clients
    new List<String>{ 'Dana', 'Ortiz', '1961-01-05', 'TX', 'single', null, null },
    new List<String>{ 'Marcus', 'Bell', '1958-07-19', 'IA', 'married_filing_jointly', 'Renee', '1960-03-02' },
    new List<String>{ 'Priya', 'Nair', '1965-11-30', 'CA', 'married_filing_separately', 'Arun', '1963-08-14' },
    new List<String>{ 'Walter', 'Kowalski', '1955-02-11', 'IL', 'head_of_household', null, null },
    new List<String>{ 'June', 'Abbott', '1952-09-23', 'FL', 'qualifying_surviving_spouse', null, null },
    new List<String>{ 'Tomas', 'Reyes', '1970-05-08', 'AZ', 'married_filing_jointly', 'Elena', '1972-12-01' },
    new List<String>{ 'Hannah', 'Lindqvist', '1967-04-17', 'MN', 'single', null, null },
    // Deliberately wrong, to exercise the checks on this side and RetiFlo's refusals
    new List<String>{ 'Nodob', 'Missing', null, 'OH', 'single', null, null }, // no date of birth
    new List<String>{ 'Island', 'Resident', '1959-06-06', 'PR', 'single', null, null }, // a state RetiFlo does not serve
    new List<String>{ 'Joint', 'Nopartner', '1962-10-10', 'NY', 'married_filing_jointly', null, null }, // joint filing, no partner
    new List<String>{ 'Longstate', 'Spelled', '1964-01-20', 'Iowa', 'single', null, null } // state not a two-letter code
};

List<Contact> partners = new List<Contact>();
List<Contact> primaries = new List<Contact>();
for (List<String> row : people) {
    Boolean ownedByAdvisor = advisorOwnerId != null && (ADVISOR_EMAIL == null || Math.mod(primaries.size(), 2) == 1);
    Contact primary = new Contact(
        AccountId = sample.Id,
        FirstName = row[0],
        LastName = row[1],
        Email = (row[0] + '.' + row[1]).toLowerCase() + '@example.com',
        Birthdate = row[2] == null ? null : Date.valueOf(row[2]),
        RetiFlo_Filing_Status__c = row[4],
        RetiFlo_Advisor_Email__c = ownedByAdvisor ? null : ADVISOR_EMAIL
    );
    if (ownedByAdvisor) {
        primary.OwnerId = advisorOwnerId;
    }
    if (statePicklists && row[3].length() == 2) {
        primary.put('MailingCountryCode', 'US');
        primary.put('MailingStateCode', row[3]);
    } else if (!statePicklists) {
        primary.MailingState = row[3];
    }
    primaries.add(primary);
    partners.add(
        row[5] == null
            ? null
            : new Contact(AccountId = sample.Id, FirstName = row[5], LastName = row[1], Birthdate = Date.valueOf(row[6]))
    );
}

List<Contact> partnersToInsert = new List<Contact>();
for (Contact partner : partners) {
    if (partner != null) {
        partnersToInsert.add(partner);
    }
}
insert partnersToInsert;
for (Integer i = 0; i < primaries.size(); i++) {
    if (partners[i] != null) {
        primaries[i].RetiFlo_Partner__c = partners[i].Id;
    }
}
insert primaries;
System.debug('Created ' + primaries.size() + ' sample clients and ' + partnersToInsert.size() + ' partners.');

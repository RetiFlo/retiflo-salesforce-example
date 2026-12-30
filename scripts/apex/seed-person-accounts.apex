// Seeds fictitious clients for the Person Account model, to try the RetiFlo Sync screen.
// Needs an org with Person Accounts enabled.
// Run:  sf apex run --file scripts/apex/seed-person-accounts.apex
// Safe to run twice: it does nothing when its marker person already exists.
// Every person is invented and every email is at example.com.

String MARKER_LAST_NAME = 'Okafor';
if (Database.countQuery('SELECT COUNT() FROM Account WHERE IsPersonAccount = true AND LastName = :MARKER_LAST_NAME') > 0) {
    System.debug('Sample Person Accounts already exist; nothing was created.');
    return;
}
// The advisor to record on every sample client: the email an advisor of the firm signs in to RetiFlo
// with. Leave null to send each record owner's email instead, which RetiFlo may not recognize.
String ADVISOR_EMAIL = null;

Id personRecordType = Database.query(
    'SELECT Id FROM RecordType WHERE SobjectType = \'Account\' AND IsPersonType = true AND IsActive = true LIMIT 1'
)[0].Id;
Boolean statePicklists = Schema.SObjectType.Account.fields.getMap().containsKey('personmailingstatecode');

// first, last, date of birth, state, filing status, partner first name (or null), partner date of birth
List<List<String>> people = new List<List<String>>{
    // Complete clients
    new List<String>{ 'Ngozi', 'Okafor', '1963-03-14', 'GA', 'married_filing_jointly', 'Emeka', '1961-12-09' },
    new List<String>{ 'Carol', 'Whitfield', '1957-08-02', 'WA', 'single', null, null },
    new List<String>{ 'Luis', 'Mendoza', '1969-10-27', 'NM', 'head_of_household', null, null },
    new List<String>{ 'Aiko', 'Tanaka', '1966-06-18', 'OR', 'married_filing_separately', 'Kenji', '1964-02-25' },
    // Deliberately wrong, to exercise the checks on this side and RetiFlo's refusals
    new List<String>{ 'Future', 'Born', '2090-01-01', 'CO', 'single', null, null }, // date of birth in the future
    new List<String>{ 'Widowed', 'Withpartner', '1950-05-05', 'VT', 'qualifying_surviving_spouse', 'Extra', '1951-06-06' } // surviving spouse with a partner
};

List<Account> primaries = new List<Account>();
List<Account> partners = new List<Account>();
for (List<String> row : people) {
    Account primary = new Account();
    primary.put('RecordTypeId', personRecordType);
    primary.put('FirstName', row[0]);
    primary.put('LastName', row[1]);
    primary.put('PersonEmail', (row[0] + '.' + row[1]).toLowerCase() + '@example.com');
    primary.put('PersonBirthdate', Date.valueOf(row[2]));
    if (statePicklists) {
        primary.put('PersonMailingCountryCode', 'US');
        primary.put('PersonMailingStateCode', row[3]);
    } else {
        primary.put('PersonMailingState', row[3]);
    }
    primary.put('RetiFlo_Filing_Status__pc', row[4]);
    primary.put('RetiFlo_Advisor_Email__pc', ADVISOR_EMAIL);
    primaries.add(primary);
    Account partner;
    if (row[5] != null) {
        partner = new Account();
        partner.put('RecordTypeId', personRecordType);
        partner.put('FirstName', row[5]);
        partner.put('LastName', row[1]);
        partner.put('PersonBirthdate', Date.valueOf(row[6]));
    }
    partners.add(partner);
}

List<Account> partnersToInsert = new List<Account>();
for (Account partner : partners) {
    if (partner != null) {
        partnersToInsert.add(partner);
    }
}
insert partnersToInsert;
Map<Id, Id> contactByAccount = new Map<Id, Id>();
for (Account partner : (List<Account>) Database.query('SELECT Id, PersonContactId FROM Account WHERE Id IN :partnersToInsert')) {
    contactByAccount.put(partner.Id, (Id) partner.get('PersonContactId'));
}
for (Integer i = 0; i < primaries.size(); i++) {
    if (partners[i] != null) {
        primaries[i].put('RetiFlo_Partner__pc', contactByAccount.get(partners[i].Id));
    }
}
insert primaries;
System.debug('Created ' + primaries.size() + ' sample Person Account clients and ' + partnersToInsert.size() + ' partners.');

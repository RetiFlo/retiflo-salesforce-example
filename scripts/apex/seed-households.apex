// Seeds fictitious Financial Services Cloud households, to try the RetiFlo Sync screen.
// Needs an org with Person Accounts and the FSC household model (see config/fsc-scratch-def.json).
// Run:  sf apex run --file scripts/apex/seed-households.apex
// Safe to run twice: it does nothing when its marker household already exists.
// Every person is invented and every email is at example.com.

String MARKER = 'Castellano Household';
if (![SELECT Id FROM Account WHERE Name = :MARKER LIMIT 1].isEmpty()) {
    System.debug('Sample households already exist; nothing was created.');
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

Id personRecordType = Database.query(
    'SELECT Id FROM RecordType WHERE SobjectType = \'Account\' AND IsPersonType = true AND IsActive = true LIMIT 1'
)[0].Id;
Schema.SObjectType groupType = ((SObject) Type.forName('PartyRelationshipGroup').newInstance()).getSObjectType();
Schema.SObjectType relationType = ((SObject) Type.forName('AccountContactRelation').newInstance()).getSObjectType();
Boolean statePicklists = Schema.SObjectType.Account.fields.getMap().containsKey('personmailingstatecode');

// household name, filing status, then members as "First|Last|date of birth|state|role"; the role is
// Primary, Spouse or Other. A household's first Primary member is its primary person.
List<List<String>> households = new List<List<String>>{
    // Complete households
    new List<String>{ 'Castellano Household', 'married_filing_jointly', 'Marco|Castellano|1960-04-21|NJ|Primary', 'Lucia|Castellano|1962-07-30|NJ|Spouse', 'Gia|Castellano|2003-11-12|NJ|Other' },
    new List<String>{ 'Brandt Household', 'single', 'Ingrid|Brandt|1956-01-28|WI|Primary' },
    new List<String>{ 'Osei-Mensah Household', 'married_filing_separately', 'Kwame|Osei-Mensah|1964-09-03|MD|Primary', 'Abena|Osei-Mensah|1966-03-16|MD|Spouse' },
    new List<String>{ 'Dubois Household', 'head_of_household', 'Celine|Dubois|1971-12-05|LA|Primary', 'Theo|Dubois|2008-02-19|LA|Other' },
    // Deliberately wrong, to exercise the checks on this side and RetiFlo's refusals
    new List<String>{ 'Leaderless Household', 'single', 'Nobody|Primary|1958-08-08|NV|Other' }, // no primary member
    new List<String>{ 'Halfpair Household', 'married_filing_jointly', 'Solo|Halfpair|1959-05-15|KS|Primary' } // joint filing, no partner
};

List<Account> householdAccounts = new List<Account>();
for (List<String> row : households) {
    Boolean ownedByAdvisor = advisorOwnerId != null && (ADVISOR_EMAIL == null || Math.mod(householdAccounts.size(), 2) == 1);
    Account household = new Account(
        Name = row[0],
        RetiFlo_Filing_Status__c = row[1],
        RetiFlo_Advisor_Email__c = ownedByAdvisor ? null : ADVISOR_EMAIL
    );
    if (ownedByAdvisor) {
        household.OwnerId = advisorOwnerId;
    }
    householdAccounts.add(household);
}
insert householdAccounts;

List<SObject> groups = new List<SObject>();
List<Account> people = new List<Account>();
List<Integer> householdOfPerson = new List<Integer>();
List<String> roleOfPerson = new List<String>();
for (Integer h = 0; h < households.size(); h++) {
    SObject householdGroup = groupType.newSObject();
    householdGroup.put('Name', households[h][0]);
    householdGroup.put('AccountId', householdAccounts[h].Id);
    householdGroup.put('Type', 'Household');
    groups.add(householdGroup);
    for (Integer m = 2; m < households[h].size(); m++) {
        List<String> member = households[h][m].split('\\|');
        Account person = new Account();
        person.put('RecordTypeId', personRecordType);
        person.put('FirstName', member[0]);
        person.put('LastName', member[1]);
        person.put('PersonEmail', (member[0] + '.' + member[1]).toLowerCase() + '@example.com');
        person.put('PersonBirthdate', Date.valueOf(member[2]));
        if (statePicklists) {
            person.put('PersonMailingCountryCode', 'US');
            person.put('PersonMailingStateCode', member[3]);
        } else {
            person.put('PersonMailingState', member[3]);
        }
        people.add(person);
        householdOfPerson.add(h);
        roleOfPerson.add(member[4]);
    }
}
insert groups;
insert people;

Map<Id, Id> contactByAccount = new Map<Id, Id>();
for (Account person : (List<Account>) Database.query('SELECT Id, PersonContactId FROM Account WHERE Id IN :people')) {
    contactByAccount.put(person.Id, (Id) person.get('PersonContactId'));
}
List<SObject> relations = new List<SObject>();
for (Integer p = 0; p < people.size(); p++) {
    SObject relation = relationType.newSObject();
    relation.put('AccountId', householdAccounts[householdOfPerson[p]].Id);
    relation.put('ContactId', contactByAccount.get(people[p].Id));
    relation.put('IsPrimaryMember', roleOfPerson[p] == 'Primary');
    relation.put('Roles', roleOfPerson[p] == 'Primary' ? null : roleOfPerson[p]);
    relation.put('IsActive', true);
    relations.add(relation);
}
insert relations;
System.debug('Created ' + householdAccounts.size() + ' sample households with ' + people.size() + ' members.');

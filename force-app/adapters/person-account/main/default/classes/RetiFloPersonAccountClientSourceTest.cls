/**
 * Tests the sample client source for Person Accounts. Each test does nothing
 * in an org without Person Accounts, where the source reports itself unavailable.
 */
@IsTest
private class RetiFloPersonAccountClientSourceTest {
    private static final String COUPLE_NAME = 'Andrews';
    private static final String PARTNER_FIELD = 'RetiFlo_Partner__pc';

    private static Boolean unavailable() {
        return !new RetiFloPersonAccountClientSource().isAvailable();
    }

    @TestSetup
    static void setupTestData() {
        RetiFloTestAccess.grantAll();
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            Account partner = RetiFloSampleTestData.createPersonAccount('Layne', COUPLE_NAME, Date.newInstance(1970, 9, 30));
            Account primary = RetiFloSampleTestData.createPersonAccount('Chris', COUPLE_NAME, Date.newInstance(1968, 4, 12));
            Account changed = new Account(Id = primary.Id);
            changed.put(PARTNER_FIELD, partner.get('PersonContactId'));
            changed.put('RetiFlo_Filing_Status__pc', 'married_filing_jointly');
            changed.put('RetiFlo_Advisor_Email__pc', 'jay@smithassoc.example');
            update changed;
        }
    }

    private static Account person(String firstName) {
        String lastName = COUPLE_NAME;
        return (Account) Database.query(
            'SELECT Id, PersonContactId, FirstName, LastName, PersonBirthdate, ' +
                PARTNER_FIELD +
                ' FROM Account WHERE IsPersonAccount = true AND FirstName = :firstName AND LastName = :lastName'
        )[0];
    }

    private static RetiFloClientProfile desiredFor(Id accountId) {
        RetiFloClientProfile desired = new RetiFloClientProfile();
        desired.externalId = accountId;
        desired.primary = new RetiFloModels.Person();
        return desired;
    }

    @IsTest
    static void shouldReportUnavailable_WhenOrgHasNoPersonAccounts() {
        System.runAs(RetiFloTestAccess.me()) {
            Boolean hasPersonAccounts = Schema.SObjectType.Account.fields.getMap().containsKey('ispersonaccount');
            Assert.areEqual(hasPersonAccounts, new RetiFloPersonAccountClientSource().isAvailable(), 'Available exactly where Person Accounts are');
        }
    }

    @IsTest
    static void shouldListCoupleOnce_WhenPartnerIsAlsoAPersonAccount() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }

            // When
            Test.startTest();
            List<RetiFloClientProfile> profiles = new RetiFloPersonAccountClientSource().listProfiles(100);
            Test.stopTest();

            // Then
            Assert.areEqual(1, profiles.size(), 'The partner is not listed as a client of their own');
            RetiFloClientProfile profile = profiles[0];
            Account primary = person('Chris');
            Assert.areEqual(String.valueOf(primary.Id), profile.externalId, 'The Account id is the CRM id');
            Assert.areEqual(primary.Id, profile.accountId, 'The Account is linked');
            Assert.areEqual((Id) primary.get('PersonContactId'), profile.contactId, 'The person\'s Contact is linked');
            Assert.areEqual('Chris Andrews', profile.displayName, 'The display name is the full name');
            Assert.areEqual('chris.andrews@example.com', profile.primary.email, 'The email is read');
            Assert.areEqual('IA', profile.primary.state, 'The state is read');
            Assert.areEqual(Date.newInstance(1968, 4, 12), profile.primary.dateOfBirth, 'The date of birth is read');
            Assert.areEqual('Layne', profile.partner.firstName, 'The partner is read through the lookup');
            Assert.areEqual(Date.newInstance(1970, 9, 30), profile.partner.dateOfBirth, 'The partner\'s date of birth is read');
            Assert.areEqual('married_filing_jointly', profile.filingStatus, 'The filing status is read');
            Assert.areEqual('jay@smithassoc.example', profile.advisorEmail, 'The recorded advisor is read');
            Assert.areEqual(UserInfo.getUserEmail(), profile.defaultAdvisorEmail, 'The owner\'s email is the fallback advisor');
            Assert.areEqual(0, profile.validate().size(), 'The couple is complete');
        }
    }

    @IsTest
    static void shouldSkipIdsThatAreNotPersonAccounts_WhenGettingProfiles() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account primary = person('Chris');
            Account business = RetiFloSampleTestData.createAccount('A business');
            Set<String> ids = new Set<String>{ primary.Id, business.Id, (Id) primary.get('PersonContactId'), 'not-an-id' };

            // When
            Test.startTest();
            Map<String, RetiFloClientProfile> profiles = new RetiFloPersonAccountClientSource().getProfiles(ids);
            Test.stopTest();

            // Then
            Assert.areEqual(1, profiles.size(), 'Only the Person Account id is answered');
            Assert.isTrue(profiles.containsKey(primary.Id), 'The profile is keyed by the id as given');
        }
    }

    @IsTest
    static void shouldWriteOnlyChosenFields_WhenSaving() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account primary = person('Chris');
            RetiFloClientProfile desired = desiredFor(primary.Id);
            desired.primary.firstName = 'Christopher';
            desired.primary.lastName = 'Changed';
            desired.primary.email = 'new@example.com';
            desired.primary.state = 'TX';
            desired.primary.dateOfBirth = Date.newInstance(1968, 4, 13);
            desired.filingStatus = 'married_filing_separately';
            desired.advisorEmail = 'ruby@smithassoc.example';
            Set<String> fields = new Set<String>{
                RetiFloClientProfile.PRIMARY_FIRST_NAME,
                RetiFloClientProfile.PRIMARY_EMAIL,
                RetiFloClientProfile.PRIMARY_STATE,
                RetiFloClientProfile.PRIMARY_DATE_OF_BIRTH,
                RetiFloClientProfile.FILING_STATUS,
                RetiFloClientProfile.ADVISOR_EMAIL
            };

            // When
            Test.startTest();
            RetiFloPersonAccountClientSource source = new RetiFloPersonAccountClientSource();
            source.save(desired, fields);
            Test.stopTest();

            // Then
            RetiFloClientProfile saved = source.getProfiles(new Set<String>{ primary.Id }).get(primary.Id);
            Assert.areEqual('Christopher', saved.primary.firstName, 'The chosen first name is written');
            Assert.areEqual(COUPLE_NAME, saved.primary.lastName, 'The unchosen last name is left alone');
            Assert.areEqual('new@example.com', saved.primary.email, 'The chosen email is written');
            Assert.areEqual('TX', saved.primary.state, 'The chosen state is written');
            Assert.areEqual(Date.newInstance(1968, 4, 13), saved.primary.dateOfBirth, 'The chosen date of birth is written');
            Assert.areEqual('married_filing_separately', saved.filingStatus, 'The chosen filing status is written');
            Assert.areEqual('ruby@smithassoc.example', saved.advisorEmail, 'The chosen advisor is written');
            Assert.areEqual('Layne', saved.partner.firstName, 'The partner is left alone');
        }
    }

    @IsTest
    static void shouldUpdateExistingPartner_WhenPartnerFieldIsChosen() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account primary = person('Chris');
            RetiFloClientProfile desired = desiredFor(primary.Id);
            desired.partner = new RetiFloModels.Person();
            desired.partner.firstName = 'Lane';
            desired.partner.dateOfBirth = Date.newInstance(1971, 1, 1);

            // When
            Test.startTest();
            new RetiFloPersonAccountClientSource().save(desired, new Set<String>{ RetiFloClientProfile.PARTNER_DATE_OF_BIRTH });
            Test.stopTest();

            // Then
            Account partner = person('Layne');
            Assert.areEqual(Date.newInstance(1971, 1, 1), (Date) partner.get('PersonBirthdate'), 'The chosen partner field is written');
        }
    }

    @IsTest
    static void shouldCreatePartnerPersonAccount_WhenRetiFloHasOneAndSalesforceHasNone() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account single = RetiFloSampleTestData.createPersonAccount('Dana', 'Ortiz', Date.newInstance(1961, 1, 5));
            RetiFloClientProfile desired = desiredFor(single.Id);
            desired.partner = new RetiFloModels.Person();
            desired.partner.firstName = 'Pat';
            desired.partner.dateOfBirth = Date.newInstance(1962, 2, 2);

            // When
            Test.startTest();
            RetiFloPersonAccountClientSource source = new RetiFloPersonAccountClientSource();
            source.save(desired, new Set<String>{ RetiFloClientProfile.HAS_PARTNER });
            Test.stopTest();

            // Then
            RetiFloClientProfile saved = source.getProfiles(new Set<String>{ single.Id }).get(single.Id);
            Assert.areEqual('Pat', saved.partner.firstName, 'A partner is created and linked');
            Assert.areEqual('Ortiz', saved.partner.lastName, 'A missing last name falls back on the primary\'s');
            Assert.areEqual(Date.newInstance(1962, 2, 2), saved.partner.dateOfBirth, 'The partner\'s date of birth is written');
            Assert.areEqual(
                1,
                Database.countQuery('SELECT COUNT() FROM Account WHERE IsPersonAccount = true AND FirstName = \'Pat\''),
                'The partner is a Person Account of their own'
            );
        }
    }

    @IsTest
    static void shouldUnlinkButKeepPartner_WhenRetiFloHasNoPartner() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account primary = person('Chris');

            // When
            Test.startTest();
            new RetiFloPersonAccountClientSource().save(desiredFor(primary.Id), new Set<String>{ RetiFloClientProfile.HAS_PARTNER });
            Test.stopTest();

            // Then
            Assert.isNull(person('Chris').get(PARTNER_FIELD), 'The partner is unlinked');
            Assert.isNotNull(person('Layne').Id, 'The partner\'s Person Account is kept');
        }
    }

    @IsTest
    static void shouldThrow_WhenSavingToAnIdThatIsNotAPersonAccount() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            RetiFloClientProfile desired = desiredFor(RetiFloSampleTestData.createAccount('A business').Id);

            // When/Then
            Test.startTest();
            try {
                new RetiFloPersonAccountClientSource().save(desired, new Set<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME });
                Assert.fail('Expected RetiFloSyncException to be thrown');
            } catch (RetiFloSyncException e) {
                Assert.areEqual(RetiFloSyncException.CODE_NOT_A_CLIENT, e.code, 'The id is reported as not a client');
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void shouldBeRegistered_WhenRegistryIsRead() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            Map<String, RetiFloClientSource> sources = RetiFloClientSources.active();
            Assert.isInstanceOfType(sources.get('PersonAccount'), RetiFloPersonAccountClientSource.class, 'Registered as "PersonAccount"');
            Assert.areEqual('Person Accounts', RetiFloClientSources.labelOf('PersonAccount'), 'Labelled for a person');
        }
    }

    @IsTest
    static void shouldBeLeftToThisSource_WhenContactSourceListsClients() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // The Contact source is deployed separately, so it is reached by name and may be absent.
            RetiFloClientSource contacts = RetiFloClientSources.active().get('Contact');
            Integer asContacts = contacts == null ? 0 : contacts.listProfiles(100).size();
            Assert.areEqual(0, asContacts, 'Person Accounts are not listed as plain Contacts');
        }
    }
}

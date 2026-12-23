/**
 * Tests the sample client source for plain Contacts: which Contacts are
 * clients, how they read as profiles, and how corrected values are written back.
 */
@IsTest
private class RetiFloContactClientSourceTest {
    private static final String COUPLE_NAME = 'Andrews';
    private static final Integer BULK_COUNT = 251;

    @TestSetup
    static void setupTestData() {
        RetiFloTestAccess.grantAll();
        System.runAs(RetiFloTestAccess.me()) {
            Account household = RetiFloSampleTestData.createAccount('Andrews household');
            RetiFloSampleTestData.createCouple(household.Id, COUPLE_NAME);
        }
    }

    private static Contact primaryContact() {
        return [SELECT Id, AccountId, RetiFlo_Partner__c FROM Contact WHERE LastName = :COUPLE_NAME AND FirstName = 'Chris'];
    }

    private static RetiFloClientProfile desiredFor(Id contactId) {
        RetiFloClientProfile desired = new RetiFloClientProfile();
        desired.externalId = contactId;
        desired.primary = new RetiFloModels.Person();
        return desired;
    }

    @IsTest
    static void shouldListCoupleOnce_WhenPartnerIsAlsoAContact() {
        System.runAs(RetiFloTestAccess.me()) {
            // When
            Test.startTest();
            List<RetiFloClientProfile> profiles = new RetiFloContactClientSource().listProfiles(100);
            Test.stopTest();

            // Then
            Assert.areEqual(1, profiles.size(), 'The partner is not listed as a client of their own');
            RetiFloClientProfile profile = profiles[0];
            Contact primary = primaryContact();
            Assert.areEqual(String.valueOf(primary.Id), profile.externalId, 'The Contact id is the CRM id');
            Assert.areEqual(primary.Id, profile.contactId, 'The Contact is linked');
            Assert.areEqual(primary.AccountId, profile.accountId, 'The Account is linked');
            Assert.areEqual('Chris Andrews', profile.displayName, 'The display name is the full name');
            Assert.areEqual('IA', profile.primary.state, 'The state is read');
            Assert.areEqual(Date.newInstance(1968, 4, 12), profile.primary.dateOfBirth, 'The date of birth is read');
            Assert.areEqual('Layne', profile.partner.firstName, 'The partner is read from the lookup');
            Assert.areEqual('married_filing_jointly', profile.filingStatus, 'The filing status is read');
            Assert.areEqual('jay@smithassoc.example', profile.advisorEmail, 'The recorded advisor is read');
            Assert.areEqual(UserInfo.getUserEmail(), profile.defaultAdvisorEmail, 'The owner\'s email is the fallback advisor');
            Assert.areEqual(0, profile.validate().size(), 'The couple is complete');
        }
    }

    @IsTest
    static void shouldListEveryClient_WhenThereAreManyContacts() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            Id accountId = [SELECT Id FROM Account LIMIT 1].Id;
            insert RetiFloSampleTestData.buildSingles(accountId, BULK_COUNT);

            // When
            Test.startTest();
            List<RetiFloClientProfile> profiles = new RetiFloContactClientSource().listProfiles(1000);
            Test.stopTest();

            // Then
            Assert.areEqual(BULK_COUNT + 1, profiles.size(), 'Every single plus the couple is listed');
        }
    }

    @IsTest
    static void shouldRespectRowLimit_WhenListing() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            Id accountId = [SELECT Id FROM Account LIMIT 1].Id;
            insert RetiFloSampleTestData.buildSingles(accountId, 5);

            // When
            Test.startTest();
            List<RetiFloClientProfile> profiles = new RetiFloContactClientSource().listProfiles(3);
            Test.stopTest();

            // Then
            Assert.areEqual(3, profiles.size(), 'No more than the limit is returned');
        }
    }

    @IsTest
    static void shouldSkipIdsThatAreNotContacts_WhenGettingProfiles() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            Contact primary = primaryContact();
            Set<String> ids = new Set<String>{ primary.Id, primary.AccountId, 'not-an-id', '' };

            // When
            Test.startTest();
            Map<String, RetiFloClientProfile> profiles = new RetiFloContactClientSource().getProfiles(ids);
            Test.stopTest();

            // Then
            Assert.areEqual(1, profiles.size(), 'Only the Contact id is answered');
            Assert.isTrue(profiles.containsKey(primary.Id), 'The profile is keyed by the id as given');
        }
    }

    @IsTest
    static void shouldReturnNothing_WhenNoIdsAreGiven() {
        System.runAs(RetiFloTestAccess.me()) {
            Assert.areEqual(0, new RetiFloContactClientSource().getProfiles(null).size(), 'No ids, no profiles');
        }
    }

    @IsTest
    static void shouldWriteOnlyChosenPrimaryFields_WhenSaving() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            Contact primary = primaryContact();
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
            RetiFloContactClientSource source = new RetiFloContactClientSource();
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
            // Given
            Contact primary = primaryContact();
            RetiFloClientProfile desired = desiredFor(primary.Id);
            desired.partner = new RetiFloModels.Person();
            desired.partner.firstName = 'Lane';
            desired.partner.dateOfBirth = Date.newInstance(1971, 1, 1);

            // When
            Test.startTest();
            new RetiFloContactClientSource().save(desired, new Set<String>{ RetiFloClientProfile.PARTNER_DATE_OF_BIRTH });
            Test.stopTest();

            // Then
            Contact partner = [SELECT FirstName, Birthdate FROM Contact WHERE Id = :primary.RetiFlo_Partner__c];
            Assert.areEqual(Date.newInstance(1971, 1, 1), partner.Birthdate, 'The chosen partner field is written');
            Assert.areEqual('Layne', partner.FirstName, 'The unchosen partner field is left alone');
        }
    }

    @IsTest
    static void shouldCreatePartnerContact_WhenRetiFloHasOneAndSalesforceHasNone() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            Id accountId = [SELECT Id FROM Account LIMIT 1].Id;
            Contact single = RetiFloSampleTestData.buildSingles(accountId, 1)[0];
            insert single;
            RetiFloClientProfile desired = desiredFor(single.Id);
            desired.partner = new RetiFloModels.Person();
            desired.partner.firstName = 'Pat';
            desired.partner.dateOfBirth = Date.newInstance(1962, 2, 2);

            // When
            Test.startTest();
            new RetiFloContactClientSource().save(desired, new Set<String>{ RetiFloClientProfile.HAS_PARTNER });
            Test.stopTest();

            // Then
            Contact saved = [
                SELECT RetiFlo_Partner__r.FirstName, RetiFlo_Partner__r.LastName, RetiFlo_Partner__r.AccountId, RetiFlo_Partner__r.Birthdate
                FROM Contact
                WHERE Id = :single.Id
            ];
            Assert.areEqual('Pat', saved.RetiFlo_Partner__r.FirstName, 'A partner Contact is created and linked');
            Assert.areEqual(single.LastName, saved.RetiFlo_Partner__r.LastName, 'A missing last name falls back on the primary\'s');
            Assert.areEqual(accountId, saved.RetiFlo_Partner__r.AccountId, 'The partner joins the same Account');
            Assert.areEqual(Date.newInstance(1962, 2, 2), saved.RetiFlo_Partner__r.Birthdate, 'The partner\'s date of birth is written');
        }
    }

    @IsTest
    static void shouldUnlinkButKeepPartner_WhenRetiFloHasNoPartner() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            Contact primary = primaryContact();
            Id partnerId = primary.RetiFlo_Partner__c;

            // When
            Test.startTest();
            new RetiFloContactClientSource().save(desiredFor(primary.Id), new Set<String>{ RetiFloClientProfile.HAS_PARTNER });
            Test.stopTest();

            // Then
            Assert.isNull(primaryContact().RetiFlo_Partner__c, 'The partner is unlinked');
            Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Id = :partnerId], 'The partner\'s Contact is kept');
        }
    }

    @IsTest
    static void shouldThrow_WhenSavingToAnIdThatIsNotAClientContact() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile desired = desiredFor(null);
            desired.externalId = [SELECT Id FROM Account LIMIT 1].Id;

            // When/Then
            Test.startTest();
            try {
                new RetiFloContactClientSource().save(desired, new Set<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME });
                Assert.fail('Expected RetiFloSyncException to be thrown');
            } catch (RetiFloSyncException e) {
                Assert.areEqual(RetiFloSyncException.CODE_NOT_A_CLIENT, e.code, 'The id is reported as not a client');
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void shouldBeRegisteredAndAvailable_WhenRegistryIsRead() {
        System.runAs(RetiFloTestAccess.me()) {
            // When
            Map<String, RetiFloClientSource> sources = RetiFloClientSources.active();

            // Then
            Assert.isTrue(sources.containsKey('Contact'), 'The Contact source is registered as "Contact"');
            Assert.isInstanceOfType(sources.get('Contact'), RetiFloContactClientSource.class, 'It is built from its class name');
            Assert.isTrue(new RetiFloContactClientSource().isAvailable(), 'Contacts exist in every org');
        }
    }

    @IsTest
    static void shouldCompareInSync_WhenCopyMatchesContact() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given: RetiFlo returns the same details the couple has in Salesforce
            Contact primary = primaryContact();
            String body = RetiFloApiMock.clientJson(primary.Id, 'invited').replace('chris@example.com', 'chris.andrews@example.com');
            RetiFloModels.Client client = (RetiFloModels.Client) JSON.deserialize(body, RetiFloModels.Client.class);

            // When
            Test.startTest();
            List<RetiFlo_Client__c> copies = RetiFloSnapshotStore.store(new List<RetiFloModels.Client>{ client }, System.now());
            Test.stopTest();

            // Then
            Assert.areEqual(RetiFloSnapshotStore.STATE_IN_SYNC, copies[0].Sync_State__c, 'The Contact and the copy agree');
            Assert.areEqual(primary.Id, copies[0].Contact__c, 'The copy is linked to the Contact');
            Assert.areEqual(primary.AccountId, copies[0].Account__c, 'The copy is linked to the Account');
            Assert.areEqual('Contact', copies[0].Source_Model__c, 'The copy names the Contact source');
        }
    }
}

/**
 * Tests comparing the two sides and applying a chosen value to either:
 * the differences listed, what a change sends to RetiFlo, and what is written
 * to Salesforce from the stored copy.
 */
@IsTest
private class RetiFloSyncServiceApplyTest {
    @TestSetup
    static void grantAccess() {
        RetiFloTestAccess.grantCore();
    }

    private static final String EXTERNAL_ID = 'EXT-1';

    private static RetiFloFakeClientSource salesforceWithCouple() {
        RetiFloFakeClientSource source = new RetiFloFakeClientSource().use();
        source.addCouple(EXTERNAL_ID);
        return source;
    }

    /** Stores a copy in which RetiFlo calls the primary person Christopher. */
    private static void storeCopyNamedChristopher(String status) {
        String body = RetiFloApiMock.clientJson(EXTERNAL_ID, status).replace('"firstName":"Chris"', '"firstName":"Christopher"');
        RetiFloModels.Client client = (RetiFloModels.Client) JSON.deserialize(body, RetiFloModels.Client.class);
        RetiFloSnapshotStore.store(new List<RetiFloModels.Client>{ client }, System.now());
    }

    @IsTest
    static void shouldListTheDifferingField_WhenCopyDiffers() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            storeCopyNamedChristopher('invited');

            // When
            List<RetiFloClientDifference> differences = new RetiFloSyncService().differences(EXTERNAL_ID);

            // Then
            Assert.areEqual(1, differences.size(), 'One field differs');
            Assert.areEqual(RetiFloClientProfile.PRIMARY_FIRST_NAME, differences[0].field, 'It is the first name');
            Assert.areEqual('Chris', differences[0].salesforceValue, 'Salesforce\'s value');
            Assert.areEqual('Christopher', differences[0].retifloValue, 'RetiFlo\'s value');
            RetiFlo_Client__c copy = [SELECT Sync_State__c, Difference_Count__c FROM RetiFlo_Client__c];
            Assert.areEqual(RetiFloSnapshotStore.STATE_DIFFERENCES, copy.Sync_State__c, 'The copy is marked as differing');
            Assert.areEqual(1, copy.Difference_Count__c, 'The count is stored');
        }
    }

    @IsTest
    static void shouldListNothing_WhenThereIsNoCopy() {
        System.runAs(RetiFloTestAccess.me()) {
            salesforceWithCouple();
            Assert.areEqual(0, new RetiFloSyncService().differences(EXTERNAL_ID).size(), 'Nothing to compare without a copy');
        }
    }

    @IsTest
    static void shouldSendPrimaryWholeAndNothingElse_WhenPushingOnePrimaryField() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            storeCopyNamedChristopher('invited');
            RetiFloApiMock mock = new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService()
                .pushToRetiFlo(EXTERNAL_ID, new Set<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME });
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.success, 'The change should succeed: ' + outcome.message);
            Assert.areEqual(RetiFloSnapshotStore.STATE_IN_SYNC, outcome.syncState, 'The two sides agree after the change');
            Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(mock.lastRequest().getBody());
            Map<String, Object> primary = (Map<String, Object>) sent.get('primary');
            Assert.areEqual('PATCH', mock.lastRequest().getMethod(), 'A change is a PATCH');
            Assert.areEqual('Chris', primary.get('firstName'), 'Salesforce\'s value is sent');
            Assert.areEqual('chris@example.com', primary.get('email'), 'The primary person is sent whole');
            Assert.isFalse(sent.containsKey('partner'), 'The partner is not sent');
            Assert.isFalse(sent.containsKey('hasPartner'), 'hasPartner is not sent');
            Assert.isFalse(sent.containsKey('filingStatus'), 'The filing status is not sent');
            Assert.isFalse(sent.containsKey('advisorEmail'), 'The advisor is not sent');
        }
    }

    @IsTest
    static void shouldReturnRefusal_WhenPersonOwnsTheirData() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            storeCopyNamedChristopher('active');
            new RetiFloApiMock()
                .answer(409, RetiFloApiMock.problemJson('client_owns_their_data', 'The person has accepted.'))
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService()
                .pushToRetiFlo(EXTERNAL_ID, new Set<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME });
            Test.stopTest();

            // Then
            Assert.isFalse(outcome.success, 'The change is refused');
            Assert.areEqual('client_owns_their_data', outcome.code, 'RetiFlo\'s code is returned');
            Assert.areEqual(
                'Christopher',
                [SELECT Primary_First_Name__c FROM RetiFlo_Client__c].Primary_First_Name__c,
                'The copy keeps RetiFlo\'s value'
            );
        }
    }

    @IsTest
    static void shouldNotCall_WhenNothingIsChosenToPush() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().pushToRetiFlo(EXTERNAL_ID, new Set<String>());
            Test.stopTest();

            // Then
            Assert.areEqual(RetiFloSyncService.CODE_NOTHING_TO_DO, outcome.code, 'The empty choice is reported');
            Assert.areEqual(0, mock.requests.size(), 'RetiFlo is not called');
        }
    }

    @IsTest
    static void shouldWriteChosenFieldAndReassess_WhenPullingToSalesforce() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloFakeClientSource source = salesforceWithCouple();
            storeCopyNamedChristopher('active');
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService()
                .pullToSalesforce(EXTERNAL_ID, new Set<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME });
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.success, 'The write should succeed: ' + outcome.message);
            Assert.areEqual('Christopher', source.profiles.get(EXTERNAL_ID).primary.firstName, 'RetiFlo\'s value is written to Salesforce');
            Assert.areEqual(1, source.savedFields.size(), 'The source is asked to save once');
            Assert.areEqual(RetiFloSnapshotStore.STATE_IN_SYNC, outcome.syncState, 'The two sides agree after the write');
            Assert.areEqual(0, outcome.differenceCount, 'No differences remain');
            Assert.areEqual(0, mock.requests.size(), 'RetiFlo is not called');
        }
    }

    @IsTest
    static void shouldRefuse_WhenPullingWithoutACopy() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();

            // When
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService()
                .pullToSalesforce(EXTERNAL_ID, new Set<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME });

            // Then
            Assert.areEqual(RetiFloSyncException.CODE_NO_COPY, outcome.code, 'The missing copy is reported');
        }
    }

    @IsTest
    static void shouldRefuse_WhenNothingIsChosenToPull() {
        System.runAs(RetiFloTestAccess.me()) {
            salesforceWithCouple();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().pullToSalesforce(EXTERNAL_ID, null);
            Assert.areEqual(RetiFloSyncService.CODE_NOTHING_TO_DO, outcome.code, 'The empty choice is reported');
        }
    }

    @IsTest
    static void shouldPreferListedCopy_WhenAnIdWasReusedAfterWithdrawal() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given: an older copy marked Gone and a current one under the same CRM id
            salesforceWithCouple();
            insert new RetiFlo_Client__c(
                Name = 'Withdrawn earlier',
                Client_Id__c = '99999999-2222-4333-8444-555555555555',
                External_Id__c = EXTERNAL_ID,
                Sync_State__c = RetiFloSnapshotStore.STATE_GONE,
                Last_Fetched__c = System.now().addMinutes(5)
            );
            storeCopyNamedChristopher('invited');

            // When
            RetiFlo_Client__c found = RetiFloSnapshotStore.findByExternalId(EXTERNAL_ID);

            // Then
            Assert.areEqual('Christopher Andrews', found.Name, 'The copy RetiFlo still lists wins over the Gone one');
            Assert.isNull(RetiFloSnapshotStore.findByExternalId(' '), 'A blank id finds nothing');
        }
    }

    @IsTest
    static void shouldFallBackToOwnerEmail_WhenNoAdvisorIsRecorded() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = new RetiFloFakeClientSource().addCouple(EXTERNAL_ID);
            profile.advisorEmail = null;

            // When
            RetiFloModels.ClientRequest request = RetiFloSyncService.buildCreateRequest(profile, RetiFloModels.MODE_HANDS_OFF);

            // Then
            Assert.areEqual('owner@smithassoc.example', request.advisorEmail, 'The owner\'s email is the fallback advisor');
            Assert.areEqual(RetiFloModels.MODE_HANDS_OFF, request.mode, 'The mode is carried');
            Assert.isTrue(request.hasPartner, 'A couple has a partner');
            Assert.isNull(request.partner.email, 'A partner is sent without an email');
        }
    }

    @IsTest
    static void shouldSendNoPartner_WhenCreatingASinglePerson() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = new RetiFloFakeClientSource().addCouple(EXTERNAL_ID);
            profile.partner = null;
            profile.filingStatus = 'single';

            // When
            RetiFloModels.ClientRequest request = RetiFloSyncService.buildCreateRequest(profile, RetiFloModels.MODE_CREATED);

            // Then
            Assert.isFalse(request.hasPartner, 'A single person has no partner');
            Assert.isNull(request.partner, 'No partner is sent');
        }
    }

    @IsTest
    static void shouldSendPartnerWithHasPartner_WhenPartnerFieldIsChosen() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = new RetiFloFakeClientSource().addCouple(EXTERNAL_ID);

            // When
            RetiFloModels.ClientRequest request = RetiFloSyncService.buildUpdateRequest(
                profile,
                new Set<String>{ RetiFloClientProfile.PARTNER_DATE_OF_BIRTH }
            );

            // Then
            Assert.isTrue(request.hasPartner, 'hasPartner goes with the partner');
            Assert.areEqual('Layne', request.partner.firstName, 'The partner is sent whole');
            Assert.isNull(request.primary, 'The primary person is not sent');
            Assert.isNull(request.filingStatus, 'The filing status is not sent');
        }
    }

    @IsTest
    static void shouldSendOnlyFilingAndAdvisor_WhenThoseAreChosen() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = new RetiFloFakeClientSource().addCouple(EXTERNAL_ID);

            // When
            RetiFloModels.ClientRequest request = RetiFloSyncService.buildUpdateRequest(
                profile,
                new Set<String>{ RetiFloClientProfile.FILING_STATUS, RetiFloClientProfile.ADVISOR_EMAIL }
            );

            // Then
            Assert.areEqual('married_filing_jointly', request.filingStatus, 'The filing status is sent');
            Assert.areEqual('jay@smithassoc.example', request.advisorEmail, 'The advisor is sent');
            Assert.isNull(request.primary, 'The primary person is not sent');
            Assert.isNull(request.hasPartner, 'hasPartner is not sent');
        }
    }

    @IsTest
    static void shouldSendOwnerEmail_WhenAdvisorIsChosenAndNoneIsRecorded() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = new RetiFloFakeClientSource().addCouple(EXTERNAL_ID);
            profile.advisorEmail = null;

            // When
            RetiFloModels.ClientRequest request = RetiFloSyncService.buildUpdateRequest(
                profile,
                new Set<String>{ RetiFloClientProfile.ADVISOR_EMAIL }
            );

            // Then
            Assert.areEqual('owner@smithassoc.example', request.advisorEmail, 'The owner is the advisor when none is recorded');
            Assert.isNull(request.primary, 'Nothing else is sent');
        }
    }

    @IsTest
    static void shouldBuildNothing_WhenAdvisorIsChosenAndThereIsNone() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = new RetiFloFakeClientSource().addCouple(EXTERNAL_ID);
            profile.advisorEmail = null;
            profile.defaultAdvisorEmail = null;

            // When
            RetiFloModels.ClientRequest request = RetiFloSyncService.buildUpdateRequest(
                profile,
                new Set<String>{ RetiFloClientProfile.ADVISOR_EMAIL }
            );

            // Then
            Assert.isNull(request, 'With no advisor at all there is nothing to send');
        }
    }

    @IsTest
    static void shouldNotDifferOnAdvisor_WhenRetiFloHoldsTheOwnerAndNoneIsRecorded() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given: no advisor recorded in Salesforce, and RetiFlo holds the record owner, as a create sends
            RetiFloFakeClientSource source = salesforceWithCouple();
            source.profiles.get(EXTERNAL_ID).advisorEmail = null;
            String body = RetiFloApiMock.clientJson(EXTERNAL_ID, 'created').replace('jay@smithassoc.example', 'Owner@SmithAssoc.example');
            RetiFloModels.Client client = (RetiFloModels.Client) JSON.deserialize(body, RetiFloModels.Client.class);
            RetiFloSnapshotStore.store(new List<RetiFloModels.Client>{ client }, System.now());

            // When
            Test.startTest();
            List<RetiFloClientDifference> differences = new RetiFloSyncService().differences(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual(0, differences.size(), 'The owner is the advisor Salesforce would send, so the two sides agree');
        }
    }

    @IsTest
    static void shouldUndoEveryWrite_WhenSourceFailsPartWay() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given: a source that writes a record and then fails
            RetiFloFakeClientSource source = salesforceWithCouple();
            source.failAfterWriting = true;
            storeCopyNamedChristopher('active');

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService()
                .pullToSalesforce(EXTERNAL_ID, new Set<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME });
            Test.stopTest();

            // Then
            Assert.isFalse(outcome.success, 'The write is reported as failed');
            Assert.areEqual(RetiFloSyncException.CODE_SOURCE, outcome.code, 'With the source\'s own code');
            Assert.areEqual(0, [SELECT COUNT() FROM RetiFlo_Api_Log__c], 'The record written before the failure is undone');
            Assert.areEqual(1, [SELECT COUNT() FROM RetiFlo_Client__c], 'The stored copy is untouched');
        }
    }
}

/**
 * Tests the sync operations that talk to RetiFlo: create, refresh, invite,
 * withdraw and link. RetiFlo is mocked and the Salesforce side is a fake
 * client source, so no client model is needed.
 */
@IsTest
private class RetiFloSyncServiceTest {
    @TestSetup
    static void grantAccess() {
        RetiFloTestAccess.grantCore();
    }

    private static final String EXTERNAL_ID = 'EXT-1';
    private static final String CLIENT_ID = '0b0f6a0e-1111-4222-8333-444455556666';
    private static final String KEY = 'create-EXT-1-attempt-1';

    private static RetiFloFakeClientSource salesforceWithCouple() {
        RetiFloFakeClientSource source = new RetiFloFakeClientSource().use();
        source.addCouple(EXTERNAL_ID);
        return source;
    }

    private static String endedJson() {
        return '{"apiVersion":"1","externalId":"' +
            EXTERNAL_ID +
            '","clientId":"' +
            CLIENT_ID +
            '","status":"ended","mode":"invite","advisorEmail":null,"primary":null,"filingStatus":null,' +
            '"partner":null,"hasPartner":null,"createdAt":"2026-12-01T15:04:05.000Z","endedAt":"2026-12-20T10:00:00.000Z"}';
    }

    @IsTest
    static void shouldStoreCopyInSync_WhenCreateSucceeds() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            RetiFloApiMock mock = new RetiFloApiMock()
                .answer(201, RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited').removeEnd('}') + ',"outcome":"created"}')
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().create(EXTERNAL_ID, RetiFloModels.MODE_INVITE, KEY);
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.success, 'The create should succeed: ' + outcome.message);
            Assert.areEqual('created', outcome.result, 'The result is created');
            Assert.isFalse(outcome.replay, 'A first create is not a replay');
            Assert.areEqual('invited', outcome.status, 'The status is returned');
            Assert.areEqual(RetiFloSnapshotStore.STATE_IN_SYNC, outcome.syncState, 'A client just created matches Salesforce');
            RetiFlo_Client__c copy = [
                SELECT Client_Id__c, External_Id__c, Source_Model__c, Primary_Email__c, Has_Partner__c, Difference_Count__c
                FROM RetiFlo_Client__c
            ];
            Assert.areEqual(CLIENT_ID, copy.Client_Id__c, 'The copy carries RetiFlo\'s id');
            Assert.areEqual(RetiFloFakeClientSource.NAME, copy.Source_Model__c, 'The copy names its client source');
            Assert.areEqual(0, copy.Difference_Count__c, 'No differences are counted');
            Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(mock.lastRequest().getBody());
            Assert.areEqual('jay@smithassoc.example', sent.get('advisorEmail'), 'The recorded advisor is sent');
            Assert.areEqual(1, [SELECT COUNT() FROM RetiFlo_Api_Log__c], 'The call is logged');
        }
    }

    @IsTest
    static void shouldReportReplayAndWarnings_WhenCreateRepeats() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock()
                .answer(
                    200,
                    RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited').removeEnd('}') +
                        ',"outcome":"created","idempotentReplay":true,' +
                        '"warnings":[{"code":"advisor_not_matched","message":"No advisor has that email."}]}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().create(EXTERNAL_ID, RetiFloModels.MODE_INVITE, KEY);
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.replay, 'A repeated create is reported as a replay');
            Assert.areEqual(1, outcome.warnings.size(), 'The warning is carried');
            Assert.isTrue(outcome.warnings[0].startsWith('advisor_not_matched'), 'The warning leads with its code');
        }
    }

    @IsTest
    static void shouldKeepLogAndReturnRefusal_WhenRetiFloRefusesCreate() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock()
                .answer(409, RetiFloApiMock.problemJson('person_already_has_account', 'That email already has an account.'))
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().create(EXTERNAL_ID, RetiFloModels.MODE_INVITE, KEY);
            Test.stopTest();

            // Then
            Assert.isFalse(outcome.success, 'The create should fail');
            Assert.areEqual('person_already_has_account', outcome.code, 'RetiFlo\'s code is returned');
            Assert.areEqual(409, outcome.httpStatus, 'The status is returned');
            Assert.areEqual(0, [SELECT COUNT() FROM RetiFlo_Client__c], 'No copy is stored');
            Assert.areEqual(
                1,
                [SELECT COUNT() FROM RetiFlo_Api_Log__c WHERE Problem_Code__c = 'person_already_has_account'],
                'The refused call is still logged'
            );
        }
    }

    @IsTest
    static void shouldNotCall_WhenClientIsIncomplete() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloFakeClientSource source = salesforceWithCouple();
            source.profiles.get(EXTERNAL_ID).primary.dateOfBirth = null;
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().create(EXTERNAL_ID, RetiFloModels.MODE_CREATED, KEY);
            Test.stopTest();

            // Then
            Assert.areEqual(RetiFloSyncException.CODE_INCOMPLETE, outcome.code, 'The gap is reported with the local code');
            Assert.isTrue(outcome.message.contains('date of birth'), 'The message names the gap');
            Assert.areEqual(0, mock.requests.size(), 'RetiFlo is not called');
        }
    }

    @IsTest
    static void shouldNotCall_WhenIdIsNotASalesforceClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloFakeClientSource().use();
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().create('EXT-unknown', RetiFloModels.MODE_CREATED, KEY);
            Test.stopTest();

            // Then
            Assert.areEqual(RetiFloSyncException.CODE_NOT_A_CLIENT, outcome.code, 'The unknown id is reported');
            Assert.areEqual(0, mock.requests.size(), 'RetiFlo is not called');
        }
    }

    @IsTest
    static void shouldStorePageAndReturnCursor_WhenRefreshing() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given: one client linked to Salesforce, one the firm added in the app
            salesforceWithCouple();
            String appClient =
                '{"apiVersion":"1","externalId":null,"clientId":"11111111-2222-4333-8444-555555555555","status":"active","mode":null,' +
                '"advisorEmail":null,"primary":{"firstName":"Dana","lastName":"Ortiz","email":"dana@example.com","dateOfBirth":"1961-01-05","state":"TX"},' +
                '"filingStatus":"single","hasPartner":false,"partner":null,"createdAt":"2026-12-02T15:04:05.000Z"}';
            RetiFloApiMock mock = new RetiFloApiMock()
                .answer(200, RetiFloApiMock.whoAmIJson('all'))
                .answer(
                    200,
                    '{"apiVersion":"1","clients":[' + RetiFloApiMock.clientJson(EXTERNAL_ID, 'active') + ',' + appClient + '],"nextCursor":"next=="}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().refreshPage(null, null);
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.success, 'The page should be read: ' + outcome.message);
            Assert.areEqual(2, outcome.count, 'Both clients are stored');
            Assert.areEqual('next==', outcome.nextCursor, 'The next cursor is returned');
            Assert.isNotNull(outcome.refreshStartedAt, 'The refresh start is returned for later pages');
            Assert.isTrue(mock.lastRequest().getEndpoint().endsWith('/clients?limit=200'), 'A full page is asked for');
            Map<String, String> stateByName = new Map<String, String>();
            for (RetiFlo_Client__c copy : [SELECT Name, Sync_State__c, Advisor_Access__c FROM RetiFlo_Client__c]) {
                stateByName.put(copy.Name, copy.Sync_State__c);
                Assert.areEqual('all', copy.Advisor_Access__c, 'The firm\'s advisor access mode is stored with each copy');
            }
            Assert.areEqual(RetiFloSnapshotStore.STATE_IN_SYNC, stateByName.get('Chris Andrews'), 'The linked client is compared');
            Assert.areEqual(RetiFloSnapshotStore.STATE_RETIFLO_ONLY, stateByName.get('Dana Ortiz'), 'The app\'s client has no Salesforce side');
        }
    }

    @IsTest
    static void shouldMarkUnreturnedCopiesGone_WhenRefreshFinishes() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given: a copy from an earlier refresh that this refresh will not return
            salesforceWithCouple();
            insert new RetiFlo_Client__c(
                Name = 'Old client',
                Client_Id__c = '99999999-2222-4333-8444-555555555555',
                Status__c = 'created',
                Sync_State__c = RetiFloSnapshotStore.STATE_RETIFLO_ONLY,
                Last_Fetched__c = System.now().addDays(-1)
            );
            new RetiFloApiMock()
                .answer(200, RetiFloApiMock.whoAmIJson(null))
                .answer(200, '{"apiVersion":"1","clients":[' + RetiFloApiMock.clientJson(EXTERNAL_ID, 'active') + '],"nextCursor":null}')
                .install();
            RetiFloSyncService service = new RetiFloSyncService();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome page = service.refreshPage(null, null);
            RetiFloSyncService.Outcome finished = service.finishRefresh(page.refreshStartedAt);
            Test.stopTest();

            // Then
            Assert.isNull(page.nextCursor, 'The only page is the last');
            Assert.areEqual(1, finished.count, 'One copy is marked Gone');
            Assert.areEqual(
                RetiFloSnapshotStore.STATE_GONE,
                [SELECT Sync_State__c FROM RetiFlo_Client__c WHERE Name = 'Old client'].Sync_State__c,
                'The unreturned copy is Gone'
            );
            Assert.areEqual(
                RetiFloSnapshotStore.STATE_IN_SYNC,
                [SELECT Sync_State__c FROM RetiFlo_Client__c WHERE External_Id__c = :EXTERNAL_ID].Sync_State__c,
                'The returned copy is untouched'
            );
        }
    }

    @IsTest
    static void shouldRefuse_WhenFinishingRefreshWithoutStartTime() {
        System.runAs(RetiFloTestAccess.me()) {
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().finishRefresh(null);
            Assert.isFalse(outcome.success, 'A refresh cannot finish without its start time');
            Assert.areEqual(RetiFloSyncService.CODE_NOTHING_TO_DO, outcome.code, 'The local code is returned');
        }
    }

    @IsTest
    static void shouldReturnRefusal_WhenRefreshIsRateLimited() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock()
                .answer(429, '{"apiVersion":"1","code":"rate_limited","message":"Slow down.","retryAfterSeconds":12}')
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().refreshPage('cursor==', System.now());
            Test.stopTest();

            // Then
            Assert.areEqual('rate_limited', outcome.code, 'The refusal is returned');
            Assert.areEqual(12, outcome.retryAfterSeconds, 'The wait is returned');
        }
    }

    @IsTest
    static void shouldMarkNotComparable_WhenEngagementHasEnded() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock().answer(200, endedJson()).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().refreshOne(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('ended', outcome.status, 'The status is returned');
            Assert.areEqual(RetiFloSnapshotStore.STATE_NOT_COMPARABLE, outcome.syncState, 'There is no identity to compare');
            RetiFlo_Client__c copy = [SELECT Name, Primary_First_Name__c, Identity_Readable__c FROM RetiFlo_Client__c];
            Assert.isNull(copy.Primary_First_Name__c, 'No identity is kept in the copy');
            Assert.isFalse(copy.Identity_Readable__c, 'The copy is flagged as having no identity');
            Assert.isTrue(copy.Name.startsWith('RetiFlo client'), 'The copy is named without the person\'s name');
        }
    }

    @IsTest
    static void shouldReturnNotFound_WhenRetiFloHasNoSuchClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(404, RetiFloApiMock.problemJson('client_not_found', 'No such client.')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().refreshOne(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('client_not_found', outcome.code, 'The refusal is returned');
        }
    }

    @IsTest
    static void shouldReturnInvitedStatus_WhenInvitationIsSent() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().sendInvitation(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.success, 'The invitation should be sent: ' + outcome.message);
            Assert.areEqual('invited', outcome.status, 'The status is returned');
            Assert.areEqual(
                Datetime.newInstanceGmt(2026, 12, 15, 15, 4, 6),
                [SELECT Invitation_Expires_At__c FROM RetiFlo_Client__c].Invitation_Expires_At__c,
                'The invitation dates are stored'
            );
        }
    }

    @IsTest
    static void shouldReturnRefusal_WhenInvitationAlreadyAccepted() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(409, RetiFloApiMock.problemJson('already_accepted', 'Already accepted.')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().sendInvitation(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('already_accepted', outcome.code, 'The refusal is returned');
        }
    }

    @IsTest
    static void shouldMarkCopyGone_WhenClientIsWithdrawn() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock()
                .answer(
                    200,
                    '{"apiVersion":"1","externalId":null,"clientId":"' +
                        CLIENT_ID +
                        '","status":"withdrawn","mode":"invite","advisorEmail":null,"createdAt":"2026-12-01T15:04:05.000Z"}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().withdraw(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('withdrawn', outcome.status, 'The status is returned');
            Assert.areEqual(RetiFloSnapshotStore.STATE_GONE, outcome.syncState, 'A withdrawn client is gone');
            Assert.areEqual(EXTERNAL_ID, outcome.externalId, 'The outcome still names the client it was asked about');
        }
    }

    @IsTest
    static void shouldReturnRefusal_WhenWithdrawingActiveClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(409, RetiFloApiMock.problemJson('engagement_active', 'End it in the app.')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().withdraw(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('engagement_active', outcome.code, 'The refusal is returned');
        }
    }

    @IsTest
    static void shouldLinkCopyToSalesforce_WhenAttachingId() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            RetiFloApiMock mock = new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'active')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().link(CLIENT_ID, EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.success, 'The link should succeed: ' + outcome.message);
            Assert.isTrue(mock.lastRequest().getEndpoint().contains('/by-id/' + CLIENT_ID + '/'), 'RetiFlo\'s id is in the address');
            Assert.areEqual(EXTERNAL_ID, [SELECT External_Id__c FROM RetiFlo_Client__c].External_Id__c, 'The copy carries the CRM id');
        }
    }

    @IsTest
    static void shouldNotCall_WhenLinkingToUnknownSalesforceClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloFakeClientSource().use();
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().link(CLIENT_ID, 'EXT-unknown');
            Test.stopTest();

            // Then
            Assert.areEqual(RetiFloSyncException.CODE_NOT_A_CLIENT, outcome.code, 'The unknown id is reported');
            Assert.areEqual(CLIENT_ID, outcome.clientId, 'The outcome names the RetiFlo client');
            Assert.areEqual(0, mock.requests.size(), 'RetiFlo is not called');
        }
    }

    @IsTest
    static void shouldSucceedWithWarning_WhenCopyCannotBeSaved() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given: RetiFlo creates the client, but its id is too long for the copy's key field, so the copy fails
            salesforceWithCouple();
            String longId = CLIENT_ID + '-and-more-characters-than-the-field-holds';
            new RetiFloApiMock()
                .answer(201, RetiFloApiMock.clientJson(EXTERNAL_ID, 'created').replace(CLIENT_ID, longId).removeEnd('}') + ',"outcome":"created"}')
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = new RetiFloSyncService().create(EXTERNAL_ID, RetiFloModels.MODE_CREATED, KEY);
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.success, 'RetiFlo created the client, so the create succeeded: ' + outcome.message);
            Assert.areEqual('created', outcome.status, 'The status RetiFlo returned is reported');
            Assert.areEqual(longId, outcome.clientId, 'RetiFlo\'s id is reported');
            Assert.areEqual(1, outcome.warnings.size(), 'One warning is given');
            Assert.isTrue(outcome.warnings[0].startsWith(RetiFloSyncService.CODE_COPY_NOT_SAVED), 'It says the copy was not saved');
            Assert.areEqual(0, [SELECT COUNT() FROM RetiFlo_Client__c], 'No copy was stored');
            Assert.areEqual(1, [SELECT COUNT() FROM RetiFlo_Api_Log__c], 'The call is still logged');
        }
    }
}

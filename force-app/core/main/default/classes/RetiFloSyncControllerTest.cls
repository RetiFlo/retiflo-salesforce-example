/**
 * Tests the sync screen's entry points and the rows of its list.
 */
@IsTest
private class RetiFloSyncControllerTest {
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

    private static void storeCopy(String externalId, String status) {
        String body = externalId == null
            ? RetiFloApiMock.clientJson('x', status).replace('"externalId":"x"', '"externalId":null')
            : RetiFloApiMock.clientJson(externalId, status);
        RetiFloModels.Client client = (RetiFloModels.Client) JSON.deserialize(body, RetiFloModels.Client.class);
        RetiFloSnapshotStore.store(new List<RetiFloModels.Client>{ client }, System.now());
    }

    @IsTest
    static void shouldListSourceWithItsName_WhenNoRegistrationRecordExists() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();

            // When
            List<RetiFloSyncController.SourceOption> options = RetiFloSyncController.getSources();

            // Then
            Assert.areEqual(1, options.size(), 'The one active source is offered');
            Assert.areEqual(RetiFloFakeClientSource.NAME, options[0].name, 'By its developer name');
            Assert.areEqual(RetiFloFakeClientSource.NAME, options[0].label, 'Labelled by its name when it has no record');
        }
    }

    @IsTest
    static void shouldShowClientAsNotInRetiFlo_WhenItHasNoCopy() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloFakeClientSource source = salesforceWithCouple();
            source.profiles.get(EXTERNAL_ID).primary.dateOfBirth = null;

            // When
            List<RetiFloClientRows.Row> rows = RetiFloSyncController.getRows(RetiFloClientRows.ALL_SOURCES);

            // Then
            Assert.areEqual(1, rows.size(), 'The Salesforce client is listed');
            RetiFloClientRows.Row row = rows[0];
            Assert.areEqual(EXTERNAL_ID, row.key, 'The row is keyed by the CRM id');
            Assert.areEqual('Chris Andrews', row.name, 'The name is shown');
            Assert.areEqual('Layne Andrews', row.partnerName, 'The partner is shown');
            Assert.areEqual('jay@smithassoc.example', row.advisorEmail, 'The recorded advisor is shown');
            Assert.isFalse(row.advisorFromOwner, 'A recorded advisor is not the owner fallback');
            Assert.isFalse(row.inRetiFlo, 'It is not in RetiFlo yet');
            Assert.isNull(row.syncState, 'There is nothing to compare yet');
            Assert.isTrue(row.issues.contains('date of birth'), 'The missing date of birth is flagged');
            Assert.isNull(row.recordUrl, 'A CRM id that is not a record id has no record link');
        }
    }

    @IsTest
    static void shouldShowCopyState_WhenClientIsInRetiFlo() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            storeCopy(EXTERNAL_ID, 'invited');

            // When
            List<RetiFloClientRows.Row> rows = RetiFloSyncController.getRows(RetiFloFakeClientSource.NAME);

            // Then
            RetiFloClientRows.Row row = rows[0];
            Assert.isTrue(row.inRetiFlo, 'It is in RetiFlo');
            Assert.areEqual(CLIENT_ID, row.clientId, 'RetiFlo\'s id is shown');
            Assert.areEqual('invited', row.retifloStatus, 'The status is shown');
            Assert.areEqual(RetiFloSnapshotStore.STATE_IN_SYNC, row.syncState, 'The sync state is shown');
            Assert.areEqual(0, row.differenceCount, 'No differences are counted');
            Assert.isTrue(row.identityEditable, 'An invited client can still be changed from the CRM');
            Assert.areEqual('', row.issues, 'A complete client has no issues');
        }
    }

    @IsTest
    static void shouldAppendRetiFloOnlyClients_WhenACopyHasNoSalesforceSide() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            storeCopy(null, 'active');

            // When
            List<RetiFloClientRows.Row> rows = RetiFloSyncController.getRows(null);

            // Then
            Assert.areEqual(2, rows.size(), 'The Salesforce client and the RetiFlo-only client are listed');
            RetiFloClientRows.Row retifloOnly = rows[1];
            Assert.areEqual('rf:' + CLIENT_ID, retifloOnly.key, 'A RetiFlo-only row is keyed by RetiFlo\'s id');
            Assert.isNull(retifloOnly.externalId, 'It has no CRM id');
            Assert.areEqual(RetiFloSnapshotStore.STATE_RETIFLO_ONLY, retifloOnly.syncState, 'It is marked RetiFlo only');
            Assert.isFalse(retifloOnly.identityEditable, 'An accepted client cannot be changed from the CRM');
        }
    }

    @IsTest
    static void shouldRaiseHandledError_WhenSourceNameIsUnknown() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloFakeClientSource().use();

            // When/Then
            try {
                RetiFloSyncController.getRows('Nope');
                Assert.fail('Expected AuraHandledException to be thrown');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('Nope'), 'The message names the unknown source');
            }
        }
    }

    @IsTest
    static void shouldReturnFirmAndLimits_WhenConnectionWorks() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock()
                .answer(
                    200,
                    '{"apiVersion":"1","limits":{"requestsPerMinute":60,"createsPerDay":500,"rotationGraceHours":24},' +
                        '"firm":{"name":"Smith Associates","advisorAccess":"all"},' +
                        '"credential":{"name":"Salesforce","scopes":["clients:read","clients:write"],"issuedAt":"2026-12-01T15:04:05.000Z"}}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Connection connection = RetiFloSyncController.testConnection();
            Test.stopTest();

            // Then
            Assert.isTrue(connection.success, 'The connection works');
            Assert.areEqual('Smith Associates', connection.firmName, 'The firm is shown');
            Assert.areEqual('all', connection.advisorAccess, 'The advisor access mode is shown');
            Assert.areEqual(2, connection.scopes.size(), 'The scopes are shown');
            Assert.areEqual(60, connection.requestsPerMinute, 'The per-minute limit is shown');
            Assert.areEqual(500, connection.createsPerDay, 'The daily create limit is shown');
            Assert.areEqual(1, [SELECT COUNT() FROM RetiFlo_Api_Log__c], 'The call is logged');
        }
    }

    @IsTest
    static void shouldReturnRefusal_WhenKeyIsInvalid() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(401, RetiFloApiMock.problemJson('credential_invalid', 'Unknown credential.')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Connection connection = RetiFloSyncController.testConnection();
            Test.stopTest();

            // Then
            Assert.isFalse(connection.success, 'The connection fails');
            Assert.areEqual('credential_invalid', connection.code, 'RetiFlo\'s code is shown');
            Assert.areEqual(0, connection.scopes.size(), 'No scopes are shown');
        }
    }

    @IsTest
    static void shouldSendIncompleteClient_WhenChecksAreSkipped() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloFakeClientSource source = salesforceWithCouple();
            source.profiles.get(EXTERNAL_ID).primary.dateOfBirth = null;
            RetiFloApiMock mock = new RetiFloApiMock()
                .answer(422, '{"apiVersion":"1","code":"field_required","message":"dateOfBirth is required.","field":"/primary/dateOfBirth"}')
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = RetiFloSyncController.createClient(EXTERNAL_ID, RetiFloModels.MODE_CREATED, KEY, true);
            Test.stopTest();

            // Then
            Assert.areEqual(1, mock.requests.size(), 'RetiFlo is called despite the gap');
            Assert.areEqual('field_required', outcome.code, 'RetiFlo\'s own refusal is returned');
            Assert.areEqual('/primary/dateOfBirth', outcome.field, 'The field RetiFlo names is returned');
        }
    }

    @IsTest
    static void shouldCreate_WhenClientIsComplete() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock().answer(201, RetiFloApiMock.clientJson(EXTERNAL_ID, 'created')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = RetiFloSyncController.createClient(EXTERNAL_ID, RetiFloModels.MODE_CREATED, KEY, false);
            Test.stopTest();

            // Then
            Assert.isTrue(outcome.success, 'The create succeeds: ' + outcome.message);
            Assert.areEqual('created', outcome.status, 'The status is returned');
        }
    }

    @IsTest
    static void shouldRefreshAndFinish_WhenListHasOnePage() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock()
                .answer(200, RetiFloApiMock.whoAmIJson('assigned'))
                .answer(200, '{"apiVersion":"1","clients":[' + RetiFloApiMock.clientJson(EXTERNAL_ID, 'active') + '],"nextCursor":null}')
                .install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome page = RetiFloSyncController.refreshPage(null, null);
            RetiFloSyncService.Outcome finished = RetiFloSyncController.finishRefresh(page.refreshStartedAt);
            Test.stopTest();

            // Then
            Assert.areEqual(1, page.count, 'One client is stored');
            Assert.areEqual(0, finished.count, 'Nothing is marked Gone');
        }
    }

    @IsTest
    static void shouldReturnStatus_WhenRefreshingOneClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'created')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = RetiFloSyncController.refreshOne(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('created', outcome.status, 'The refreshed status is returned');
            Assert.areEqual(0, RetiFloSyncController.getDifferences(EXTERNAL_ID).size(), 'The two sides agree');
        }
    }

    @IsTest
    static void shouldReturnStatus_WhenSendingInvitation() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = RetiFloSyncController.sendInvitation(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('invited', outcome.status, 'The invited status is returned');
        }
    }

    @IsTest
    static void shouldPassFieldsThrough_WhenApplyingChoices() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloFakeClientSource source = salesforceWithCouple();
            storeCopy(EXTERNAL_ID, 'invited');
            source.profiles.get(EXTERNAL_ID).primary.firstName = 'Kit';
            List<String> fields = new List<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME };

            // When
            RetiFloSyncService.Outcome pulled = RetiFloSyncController.pullToSalesforce(EXTERNAL_ID, fields);
            RetiFloSyncService.Outcome nothing = RetiFloSyncController.pushToRetiFlo(EXTERNAL_ID, null);

            // Then
            Assert.isTrue(pulled.success, 'The pull succeeds: ' + pulled.message);
            Assert.areEqual('Chris', source.profiles.get(EXTERNAL_ID).primary.firstName, 'RetiFlo\'s value is written to Salesforce');
            Assert.areEqual(RetiFloSyncService.CODE_NOTHING_TO_DO, nothing.code, 'A push with no fields sends nothing');
        }
    }

    @IsTest
    static void shouldReturnRefusal_WhenWithdrawIsRefused() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock().answer(409, RetiFloApiMock.problemJson('engagement_active', 'End it in the app.')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = RetiFloSyncController.withdraw(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('engagement_active', outcome.code, 'The withdrawal refusal is returned');
            Assert.areEqual(1, [SELECT COUNT() FROM RetiFlo_Api_Log__c], 'The refused call is logged');
        }
    }

    @IsTest
    static void shouldReturnRefusal_WhenLinkIsRefused() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            salesforceWithCouple();
            new RetiFloApiMock().answer(409, RetiFloApiMock.problemJson('external_id_already_set', 'It already has an id.')).install();

            // When
            Test.startTest();
            RetiFloSyncService.Outcome outcome = RetiFloSyncController.link(CLIENT_ID, EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('external_id_already_set', outcome.code, 'The link refusal is returned');
        }
    }
}

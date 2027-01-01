/**
 * Tests the refresh that runs without the screen. RetiFlo is mocked. A test
 * cannot chain queued jobs, so each test runs one page and checks what the
 * job would have queued next.
 */
@IsTest
private class RetiFloScheduledRefreshTest {
    private static final String EXTERNAL_ID = 'EXT-1';
    private static final String OLD_CLIENT = 'Old client';

    @TestSetup
    static void grantAccess() {
        RetiFloTestAccess.grantCore();
    }

    private static void insertOldCopy() {
        insert new RetiFlo_Client__c(
            Name = OLD_CLIENT,
            Client_Id__c = '99999999-2222-4333-8444-555555555555',
            Status__c = 'created',
            Sync_State__c = RetiFloSnapshotStore.STATE_RETIFLO_ONLY,
            Last_Fetched__c = System.now().addDays(-1)
        );
    }

    private static String pageJson(String nextCursor) {
        return '{"apiVersion":"1","clients":[' +
            RetiFloApiMock.clientJson(EXTERNAL_ID, 'active') +
            '],"nextCursor":' +
            (nextCursor == null ? 'null' : '"' + nextCursor + '"') +
            '}';
    }

    private static String oldCopyState() {
        return [SELECT Sync_State__c FROM RetiFlo_Client__c WHERE Name = :OLD_CLIENT].Sync_State__c;
    }

    @IsTest
    static void shouldQueueNextPage_WhenMorePagesRemain() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloFakeClientSource().use().addCouple(EXTERNAL_ID);
            insertOldCopy();
            new RetiFloApiMock().answer(200, RetiFloApiMock.whoAmIJson('all')).answer(200, pageJson('next==')).install();

            // When
            Test.startTest();
            new RetiFloRefreshJob().execute(null);
            Test.stopTest();

            // Then
            Assert.areEqual(1, [SELECT COUNT() FROM RetiFlo_Client__c WHERE External_Id__c = :EXTERNAL_ID], 'The page is stored');
            Assert.isNotNull(RetiFloRefreshJob.nextJob, 'The next page is queued');
            Assert.areEqual('next==', RetiFloRefreshJob.nextJob.cursor, 'The next job carries the cursor');
            Assert.isNotNull(RetiFloRefreshJob.nextJob.refreshStartedAt, 'The next job carries the start time');
            Assert.areEqual(RetiFloSnapshotStore.STATE_RETIFLO_ONLY, oldCopyState(), 'Nothing is marked Gone before the last page');
        }
    }

    @IsTest
    static void shouldMarkUnreturnedCopiesGone_WhenLastPageSucceeds() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given: the last page of a refresh that began a moment ago
            new RetiFloFakeClientSource().use().addCouple(EXTERNAL_ID);
            insertOldCopy();
            RetiFloApiMock mock = new RetiFloApiMock().answer(200, RetiFloApiMock.whoAmIJson('all')).answer(200, pageJson(null)).install();

            // When
            Test.startTest();
            new RetiFloRefreshJob('cursor==', System.now().addMinutes(-1)).execute(null);
            Test.stopTest();

            // Then
            Assert.isTrue(mock.lastRequest().getEndpoint().contains('cursor'), 'The page after the cursor is asked for');
            Assert.isNull(RetiFloRefreshJob.nextJob, 'No further page is queued');
            Assert.areEqual(RetiFloSnapshotStore.STATE_GONE, oldCopyState(), 'The copy RetiFlo no longer lists is Gone');
        }
    }

    @IsTest
    static void shouldStopAndMarkNothing_WhenPageFails() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            insertOldCopy();
            new RetiFloApiMock().answer(429, '{"apiVersion":"1","code":"rate_limited","message":"Slow down.","retryAfterSeconds":12}').install();

            // When
            Test.startTest();
            new RetiFloRefreshJob().execute(null);
            Test.stopTest();

            // Then
            Assert.isNull(RetiFloRefreshJob.nextJob, 'A failed run queues nothing');
            Assert.areEqual(RetiFloSnapshotStore.STATE_RETIFLO_ONLY, oldCopyState(), 'A failed run marks nothing Gone');
            Assert.areEqual(1, [SELECT COUNT() FROM RetiFlo_Api_Log__c], 'The refused call is in the API log');
        }
    }

    @IsTest
    static void shouldQueueFirstPage_WhenScheduleFires() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(200, RetiFloApiMock.whoAmIJson('all')).answer(200, pageJson(null)).install();

            // When: the queued job runs at stopTest
            Test.startTest();
            new RetiFloScheduledRefresh().execute(null);
            Test.stopTest();

            // Then
            Assert.areEqual(1, [SELECT COUNT() FROM RetiFlo_Client__c], 'The scheduled run stored the page');
        }
    }
}

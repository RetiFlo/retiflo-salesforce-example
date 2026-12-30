/**
 * Tests the buffering and writing of the RetiFlo API call trail.
 */
@IsTest
private class RetiFloApiLoggerTest {
    @TestSetup
    static void grantAccess() {
        RetiFloTestAccess.grantCore();
    }

    @IsTest
    static void shouldWriteNothing_WhenBufferIsEmpty() {
        System.runAs(RetiFloTestAccess.me()) {
            // When
            Test.startTest();
            RetiFloApiLogger.flush();
            Test.stopTest();

            // Then
            Assert.areEqual(0, [SELECT COUNT() FROM RetiFlo_Api_Log__c], 'An empty buffer writes nothing');
        }
    }

    @IsTest
    static void shouldWriteAndClearBuffer_WhenFlushed() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiLogger.record('GET', '/whoami', 200, null, null, 42L, null);
            RetiFloApiLogger.record('POST', '/clients', 422, 'field_required', 'primary is required', 57L, '001000000000001AAA');
            Assert.areEqual(2, RetiFloApiLogger.pendingCount(), 'Both entries should be waiting');

            // When
            Test.startTest();
            RetiFloApiLogger.flush();
            Test.stopTest();

            // Then
            Assert.areEqual(0, RetiFloApiLogger.pendingCount(), 'The buffer should be empty after a flush');
            RetiFlo_Api_Log__c refusal = [
                SELECT Method__c, Http_Status__c, Duration_Ms__c, Message__c, Called_At__c
                FROM RetiFlo_Api_Log__c
                WHERE Problem_Code__c = 'field_required'
            ];
            Assert.areEqual('POST', refusal.Method__c, 'The method should be written');
            Assert.areEqual(57, refusal.Duration_Ms__c, 'The duration should be written');
            Assert.isNotNull(refusal.Called_At__c, 'The time of the call should be written');
        }
    }

    @IsTest
    static void shouldTruncateLongText_WhenPathAndMessageExceedFieldLength() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            String longText = 'x'.repeat(400);
            RetiFloApiLogger.record('GET', longText, 500, 'http_error', longText, 1L, null);

            // When
            Test.startTest();
            RetiFloApiLogger.flush();
            Test.stopTest();

            // Then
            RetiFlo_Api_Log__c log = [SELECT Path__c, Message__c FROM RetiFlo_Api_Log__c];
            Assert.areEqual(255, log.Path__c.length(), 'The path should be cut to the field length');
            Assert.areEqual(255, log.Message__c.length(), 'The message should be cut to the field length');
        }
    }
}

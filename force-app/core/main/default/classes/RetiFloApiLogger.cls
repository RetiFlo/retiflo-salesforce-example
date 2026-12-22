/**
 * Keeps a trail of the calls made to the RetiFlo CRM API in RetiFlo_Api_Log__c.
 * Entries are buffered and written by flush(), because a callout is not allowed
 * after uncommitted DML: callers make every callout of the transaction first and
 * flush once at the end. No request or response body is ever logged.
 */
public with sharing class RetiFloApiLogger {
    private static final Integer MAX_TEXT = 255;
    private static List<RetiFlo_Api_Log__c> buffer = new List<RetiFlo_Api_Log__c>();

    /**
     * Buffers one log entry.
     * @param method HTTP method of the call
     * @param path Path of the call, below the API's base address
     * @param httpStatus HTTP status answered; 0 when there was no answer
     * @param problemCode RetiFlo's refusal code, or null when the call succeeded
     * @param message Short text for a person reading the log
     * @param durationMs Milliseconds the call took
     * @param externalId The CRM id the call was about, when there is one
     */
    @SuppressWarnings('PMD.ExcessiveParameterList')
    public static void record(
        String method,
        String path,
        Integer httpStatus,
        String problemCode,
        String message,
        Long durationMs,
        String externalId
    ) {
        buffer.add(
            new RetiFlo_Api_Log__c(
                Method__c = method,
                Path__c = path?.left(MAX_TEXT),
                Http_Status__c = httpStatus,
                Problem_Code__c = problemCode?.left(80),
                Message__c = message?.left(MAX_TEXT),
                Duration_Ms__c = durationMs,
                External_Id__c = externalId?.left(128),
                Called_At__c = System.now()
            )
        );
    }

    /**
     * @return the number of entries waiting to be written
     */
    public static Integer pendingCount() {
        return buffer.size();
    }

    /**
     * Writes the buffered entries. A failure to write the trail never fails the
     * caller's work: entries that cannot be saved are dropped.
     */
    public static void flush() {
        if (buffer.isEmpty()) {
            return;
        }
        List<RetiFlo_Api_Log__c> pending = buffer;
        buffer = new List<RetiFlo_Api_Log__c>();
        Database.insert(pending, false, AccessLevel.USER_MODE);
    }
}

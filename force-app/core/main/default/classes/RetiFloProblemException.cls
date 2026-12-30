/**
 * Thrown when a call to the RetiFlo CRM API does not succeed: RetiFlo refused it
 * (the Problem body's stable code is in {@code code}), answered with something
 * that is not a Problem, or could not be reached at all.
 *
 * @example
 * try {
 *     new RetiFloApi().getClient(externalId);
 * } catch (RetiFloProblemException problem) {
 *     if (problem.code == 'client_not_found') {
 *         // not created in RetiFlo yet
 *     }
 * }
 */
public with sharing class RetiFloProblemException extends Exception {
    /** RetiFlo answered with an error status but no readable Problem body. */
    public static final String CODE_HTTP_ERROR = 'http_error';
    /** The request never got an answer (timeout, DNS, TLS, endpoint not allowed). */
    public static final String CODE_TRANSPORT = 'transport_error';
    /** RetiFlo answered success with a body this client could not read. */
    public static final String CODE_UNREADABLE = 'response_unreadable';

    /** HTTP status of the answer; 0 when there was none. */
    public Integer httpStatus = 0;
    /** RetiFlo's stable machine key for the refusal, or one of the CODE_ constants above. */
    public String code;
    /** The request field the refusal is about, as a JSON pointer, when RetiFlo names one. */
    public String field;
    /** Seconds to wait before trying again, when RetiFlo says (429). */
    public Integer retryAfterSeconds;

    /**
     * @return true when the same call may succeed later without being changed
     */
    public Boolean isRetryable() {
        return this.httpStatus == 429 || this.httpStatus >= 500 || this.code == CODE_TRANSPORT;
    }
}

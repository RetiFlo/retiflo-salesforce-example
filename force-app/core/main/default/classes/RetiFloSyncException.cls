/**
 * Thrown when a sync operation cannot go ahead for a reason found in
 * Salesforce, before or without a call to RetiFlo: the client's record cannot
 * be found, its details are incomplete, or a client source is misconfigured.
 */
public with sharing class RetiFloSyncException extends Exception {
    /** The record the CRM id names is not a client of any active client source. */
    public static final String CODE_NOT_A_CLIENT = 'salesforce_client_not_found';
    /** The client's details fail the checks made before calling RetiFlo. */
    public static final String CODE_INCOMPLETE = 'salesforce_client_incomplete';
    /** There is no stored copy of the RetiFlo client to work from. */
    public static final String CODE_NO_COPY = 'retiflo_copy_not_found';
    /** A client source is registered wrongly or failed. */
    public static final String CODE_SOURCE = 'client_source_error';

    /** A stable machine key, one of the CODE_ constants. */
    public String code;

    /**
     * @param code One of the CODE_ constants
     * @param message Text for a person
     * @return the exception, ready to throw
     */
    public static RetiFloSyncException of(String code, String message) {
        RetiFloSyncException problem = new RetiFloSyncException(message);
        problem.code = code;
        return problem;
    }
}

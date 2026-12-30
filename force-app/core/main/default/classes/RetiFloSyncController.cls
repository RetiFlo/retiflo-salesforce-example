/**
 * Entry points of the RetiFlo Sync screen. Each method hands straight to the
 * sync service or the row builder. Operations that call RetiFlo return an
 * outcome and do not throw, so a refusal is shown as a result and the trail of
 * API calls is kept.
 */
public with sharing class RetiFloSyncController {
    /** One choice of the screen's client-model filter. */
    public class SourceOption {
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String label;
    }

    /**
     * @return the active client sources, in their configured order
     */
    @AuraEnabled(cacheable=true)
    public static List<SourceOption> getSources() {
        try {
            List<SourceOption> options = new List<SourceOption>();
            for (String name : RetiFloClientSources.active().keySet()) {
                SourceOption option = new SourceOption();
                option.name = name;
                option.label = RetiFloClientSources.labelOf(name);
                options.add(option);
            }
            return options;
        } catch (RetiFloSyncException e) {
            throw handled(e);
        }
    }

    /**
     * @param sourceName Developer name of one client source, or "All"
     * @return the list's rows
     */
    @AuraEnabled
    public static List<RetiFloClientRows.Row> getRows(String sourceName) {
        try {
            return RetiFloClientRows.build(sourceName);
        } catch (RetiFloSyncException e) {
            throw handled(e);
        }
    }

    /**
     * @return the firm, scopes and limits behind the stored key, or the refusal
     */
    @AuraEnabled
    public static RetiFloSyncService.Connection testConnection() {
        return new RetiFloSyncService().testConnection();
    }

    /**
     * @param externalId The CRM id of the client to create
     * @param mode created (held), hands_off or invite
     * @param idempotencyKey A key made once for this create and reused on a retry
     * @param skipChecks true to send the client even when it looks incomplete here
     * @return the outcome
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome createClient(String externalId, String mode, String idempotencyKey, Boolean skipChecks) {
        return new RetiFloSyncService().create(externalId, mode, idempotencyKey, skipChecks);
    }

    /**
     * @param cursor The previous page's nextCursor, or null for the first page
     * @param refreshStartedAt The value the first page returned, or null on the first page
     * @return the outcome, with nextCursor, count and refreshStartedAt
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome refreshPage(String cursor, Datetime refreshStartedAt) {
        return new RetiFloSyncService().refreshPage(cursor, refreshStartedAt);
    }

    /**
     * @param refreshStartedAt The value the first page returned
     * @return the outcome, with count as the number of copies marked Gone
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome finishRefresh(Datetime refreshStartedAt) {
        return new RetiFloSyncService().finishRefresh(refreshStartedAt);
    }

    /**
     * @param externalId The CRM id of the client
     * @return the outcome of reading that one client from RetiFlo
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome refreshOne(String externalId) {
        return new RetiFloSyncService().refreshOne(externalId);
    }

    /**
     * @param externalId The CRM id of the client
     * @return the fields on which Salesforce and the stored copy disagree
     */
    @AuraEnabled
    public static List<RetiFloClientDifference> getDifferences(String externalId) {
        try {
            return new RetiFloSyncService().differences(externalId);
        } catch (RetiFloSyncException e) {
            throw handled(e);
        }
    }

    /**
     * @param externalId The CRM id of the client
     * @param fields The fields whose Salesforce values to send to RetiFlo
     * @return the outcome
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome pushToRetiFlo(String externalId, List<String> fields) {
        return new RetiFloSyncService().pushToRetiFlo(externalId, new Set<String>(fields ?? new List<String>()));
    }

    /**
     * @param externalId The CRM id of the client
     * @param fields The fields whose RetiFlo values to write to Salesforce
     * @return the outcome
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome pullToSalesforce(String externalId, List<String> fields) {
        return new RetiFloSyncService().pullToSalesforce(externalId, new Set<String>(fields ?? new List<String>()));
    }

    /**
     * @param externalId The CRM id of the client
     * @return the outcome
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome sendInvitation(String externalId) {
        return new RetiFloSyncService().sendInvitation(externalId);
    }

    /**
     * @param externalId The CRM id of the client
     * @return the outcome
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome withdraw(String externalId) {
        return new RetiFloSyncService().withdraw(externalId);
    }

    /**
     * @param clientId RetiFlo's id of a client the firm added in the RetiFlo app
     * @param externalId The CRM id of the Salesforce client to link it to
     * @return the outcome
     */
    @AuraEnabled
    public static RetiFloSyncService.Outcome link(String clientId, String externalId) {
        return new RetiFloSyncService().link(clientId, externalId);
    }

    private static AuraHandledException handled(RetiFloSyncException e) {
        AuraHandledException shown = new AuraHandledException(e.getMessage());
        shown.setMessage(e.getMessage());
        return shown;
    }
}

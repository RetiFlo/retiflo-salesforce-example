/**
 * Builds the rows of the sync screen's list: each Salesforce client with the
 * state of its copy in RetiFlo, followed by the RetiFlo clients that have no
 * Salesforce side yet.
 */
public with sharing class RetiFloClientRows {
    /** The value of the source filter that means every active source. */
    public static final String ALL_SOURCES = 'All';
    private static final Integer MAX_ROWS = 2000;

    /** One row of the list. */
    public class Row {
        /** Unique in the list: the CRM id, or "rf:" plus RetiFlo's id for a RetiFlo-only client. */
        @AuraEnabled
        public String key;
        @AuraEnabled
        public String externalId;
        @AuraEnabled
        public String clientId;
        @AuraEnabled
        public String sourceName;
        @AuraEnabled
        public String sourceLabel;
        @AuraEnabled
        public String name;
        /** Address of the Salesforce record, when there is one. */
        @AuraEnabled
        public String recordUrl;
        @AuraEnabled
        public String email;
        @AuraEnabled
        public String state;
        @AuraEnabled
        public Date dateOfBirth;
        @AuraEnabled
        public String partnerName;
        @AuraEnabled
        public String filingStatus;
        /** The advisor email a create would send: the recorded one, else the record owner's. */
        @AuraEnabled
        public String advisorEmail;
        /** True when no advisor is recorded, so advisorEmail is the record owner's. */
        @AuraEnabled
        public Boolean advisorFromOwner = false;
        /** What this side's checks found wrong, as one text; blank when nothing. */
        @AuraEnabled
        public String issues;
        /** True when RetiFlo holds this client and still lists it. */
        @AuraEnabled
        public Boolean inRetiFlo = false;
        @AuraEnabled
        public String retifloStatus;
        @AuraEnabled
        public String syncState;
        @AuraEnabled
        public Integer differenceCount;
        @AuraEnabled
        public Datetime lastFetched;
        /** True while RetiFlo still lets the CRM change the client's identity. */
        @AuraEnabled
        public Boolean identityEditable = false;
        /** When RetiFlo last sent this client an invitation; null when it never has. */
        @AuraEnabled
        public Datetime invitationSentAt;
    }

    /**
     * @param sourceName Developer name of one client source, or ALL_SOURCES
     * @return the rows: Salesforce clients by name, then RetiFlo-only clients
     */
    public static List<Row> build(String sourceName) {
        List<RetiFloClientProfile> profiles = new List<RetiFloClientProfile>();
        Set<String> sourceNames = String.isBlank(sourceName) || sourceName == ALL_SOURCES
            ? RetiFloClientSources.active().keySet()
            : new Set<String>{ sourceName };
        for (String name : sourceNames) {
            Integer room = MAX_ROWS - profiles.size();
            if (room > 0) {
                profiles.addAll(RetiFloClientSources.listProfiles(name, room));
            }
        }

        Set<String> externalIds = new Set<String>();
        for (RetiFloClientProfile profile : profiles) {
            externalIds.add(profile.externalId);
        }
        Map<String, RetiFlo_Client__c> copiesByExternalId = currentCopies(externalIds);

        List<Row> rows = new List<Row>();
        for (RetiFloClientProfile profile : profiles) {
            rows.add(toRow(profile, copiesByExternalId.get(profile.externalId)));
        }
        for (RetiFlo_Client__c copy : [
            SELECT Client_Id__c, Name, Status__c, Sync_State__c, Primary_Email__c, Primary_State__c, Advisor_Email__c, Last_Fetched__c
            FROM RetiFlo_Client__c
            WHERE Sync_State__c = :RetiFloSnapshotStore.STATE_RETIFLO_ONLY
            WITH USER_MODE
            ORDER BY Name
            LIMIT :MAX_ROWS
        ]) {
            rows.add(toRetiFloOnlyRow(copy));
        }
        return rows;
    }

    private static Map<String, RetiFlo_Client__c> currentCopies(Set<String> externalIds) {
        Map<String, RetiFlo_Client__c> copies = new Map<String, RetiFlo_Client__c>();
        // Newest first, so the first copy met for an id is its current one.
        for (RetiFlo_Client__c copy : [
            SELECT Client_Id__c, External_Id__c, Status__c, Sync_State__c, Difference_Count__c, Last_Fetched__c, Invitation_Sent_At__c
            FROM RetiFlo_Client__c
            WHERE External_Id__c IN :externalIds AND Sync_State__c != :RetiFloSnapshotStore.STATE_GONE
            WITH USER_MODE
            ORDER BY Last_Fetched__c DESC NULLS LAST
        ]) {
            if (!copies.containsKey(copy.External_Id__c)) {
                copies.put(copy.External_Id__c, copy);
            }
        }
        return copies;
    }

    private static Row toRow(RetiFloClientProfile profile, RetiFlo_Client__c copy) {
        Row row = new Row();
        row.key = profile.externalId;
        row.externalId = profile.externalId;
        row.sourceName = profile.sourceName;
        row.sourceLabel = RetiFloClientSources.labelOf(profile.sourceName);
        row.name = profile.displayName;
        row.recordUrl = profile.externalId instanceof Id ? '/' + profile.externalId : null;
        row.email = profile.primary?.email;
        row.state = profile.primary?.state;
        row.dateOfBirth = profile.primary?.dateOfBirth;
        row.partnerName = RetiFloClientProfile.nameOf(profile.partner);
        row.filingStatus = profile.filingStatus;
        row.advisorEmail = profile.effectiveAdvisorEmail();
        row.advisorFromOwner = row.advisorEmail != null && String.isBlank(profile.advisorEmail);
        row.issues = String.join(profile.validate(), ' ');
        if (copy != null) {
            row.inRetiFlo = true;
            row.clientId = copy.Client_Id__c;
            row.retifloStatus = copy.Status__c;
            row.syncState = copy.Sync_State__c;
            row.differenceCount = copy.Difference_Count__c?.intValue();
            row.lastFetched = copy.Last_Fetched__c;
            row.identityEditable = RetiFloModels.STATUSES_IDENTITY_EDITABLE.contains(copy.Status__c);
            row.invitationSentAt = copy.Invitation_Sent_At__c;
        }
        return row;
    }

    private static Row toRetiFloOnlyRow(RetiFlo_Client__c copy) {
        Row row = new Row();
        row.key = 'rf:' + copy.Client_Id__c;
        row.clientId = copy.Client_Id__c;
        row.name = copy.Name;
        row.email = copy.Primary_Email__c;
        row.state = copy.Primary_State__c;
        row.advisorEmail = copy.Advisor_Email__c;
        row.inRetiFlo = true;
        row.retifloStatus = copy.Status__c;
        row.syncState = copy.Sync_State__c;
        row.lastFetched = copy.Last_Fetched__c;
        return row;
    }
}

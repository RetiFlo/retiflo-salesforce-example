/**
 * Keeps the copy of RetiFlo's clients (RetiFlo_Client__c): writes what the API
 * returned, links each copy to the Salesforce record its CRM id names, and
 * records how the two sides compare.
 */
public with sharing class RetiFloSnapshotStore {
    public static final String STATE_IN_SYNC = 'In sync';
    public static final String STATE_DIFFERENCES = 'Differences';
    public static final String STATE_RETIFLO_ONLY = 'RetiFlo only';
    public static final String STATE_NOT_COMPARABLE = 'Not comparable';
    public static final String STATE_GONE = 'Gone';
    private static final String STATUS_WITHDRAWN = 'withdrawn';

    /**
     * Writes clients as RetiFlo returned them, creating or updating their copies
     * by RetiFlo's client id, and assesses each against Salesforce.
     * @param clients Clients from the API
     * @param fetchedAt When they were read
     * @return the copies as written
     */
    public static List<RetiFlo_Client__c> store(List<RetiFloModels.Client> clients, Datetime fetchedAt) {
        return store(clients, fetchedAt, null);
    }

    /**
     * Writes clients as RetiFlo returned them, with the firm's advisor access
     * mode at the time. In "all" mode every advisor of the firm can open every
     * client, so the advisor a copy names is the assignment on record, not the
     * only advisor with access.
     * @param clients Clients from the API
     * @param fetchedAt When they were read
     * @param advisorAccess The firm's mode from whoami (assigned or all); null leaves each copy's stored mode as it is
     * @return the copies as written
     */
    public static List<RetiFlo_Client__c> store(List<RetiFloModels.Client> clients, Datetime fetchedAt, String advisorAccess) {
        List<RetiFlo_Client__c> snapshots = new List<RetiFlo_Client__c>();
        for (RetiFloModels.Client client : clients ?? new List<RetiFloModels.Client>()) {
            RetiFlo_Client__c snapshot = toSnapshot(client, fetchedAt);
            if (advisorAccess != null) {
                snapshot.Advisor_Access__c = advisorAccess;
            }
            snapshots.add(snapshot);
        }
        if (snapshots.isEmpty()) {
            return snapshots;
        }
        assess(snapshots);
        Database.upsert(snapshots, RetiFlo_Client__c.Client_Id__c, true, AccessLevel.USER_MODE);
        return snapshots;
    }

    /**
     * Compares stored copies with Salesforce again, after a Salesforce record
     * changed. Copies already marked Gone are left alone.
     * @param externalIds The CRM ids whose copies to assess
     * @return the copies as updated
     */
    public static List<RetiFlo_Client__c> reassess(Set<String> externalIds) {
        List<RetiFlo_Client__c> snapshots = [
            SELECT
                Id,
                Client_Id__c,
                External_Id__c,
                Status__c,
                Sync_State__c,
                Advisor_Email__c,
                Identity_Readable__c,
                Primary_First_Name__c,
                Primary_Last_Name__c,
                Primary_Email__c,
                Primary_Date_of_Birth__c,
                Primary_State__c,
                Has_Partner__c,
                Partner_First_Name__c,
                Partner_Last_Name__c,
                Partner_Date_of_Birth__c,
                Filing_Status__c
            FROM RetiFlo_Client__c
            WHERE External_Id__c IN :externalIds AND Sync_State__c != :STATE_GONE
            WITH USER_MODE
        ];
        if (!snapshots.isEmpty()) {
            assess(snapshots);
            Database.update(snapshots, true, AccessLevel.USER_MODE);
        }
        return snapshots;
    }

    /**
     * Marks as Gone every copy a complete refresh did not return: RetiFlo no
     * longer lists a withdrawn client, so a copy not seen is a client that is gone.
     * @param refreshStartedAt When the refresh began; copies fetched before it were not returned by it
     * @return how many copies were marked
     */
    public static Integer markGone(Datetime refreshStartedAt) {
        List<RetiFlo_Client__c> stale = [
            SELECT Id
            FROM RetiFlo_Client__c
            WHERE Last_Fetched__c < :refreshStartedAt AND Sync_State__c != :STATE_GONE
            WITH USER_MODE
        ];
        for (RetiFlo_Client__c snapshot : stale) {
            snapshot.Sync_State__c = STATE_GONE;
            snapshot.Difference_Count__c = null;
        }
        if (!stale.isEmpty()) {
            Database.update(stale, true, AccessLevel.USER_MODE);
        }
        return stale.size();
    }

    /**
     * Finds the current copy for a CRM id. An id can outlive a client (a new
     * client may reuse it after a withdrawal), so the copy still listed by
     * RetiFlo wins over one marked Gone, and the most recently fetched wins.
     * @param externalId The CRM id
     * @return the copy, or null when there is none
     */
    public static RetiFlo_Client__c findByExternalId(String externalId) {
        if (String.isBlank(externalId)) {
            return null;
        }
        List<RetiFlo_Client__c> candidates = [
            SELECT
                Id,
                Name,
                Client_Id__c,
                External_Id__c,
                Status__c,
                Mode__c,
                Sync_State__c,
                Difference_Count__c,
                Advisor_Email__c,
                Identity_Readable__c,
                Primary_First_Name__c,
                Primary_Last_Name__c,
                Primary_Email__c,
                Primary_Date_of_Birth__c,
                Primary_State__c,
                Has_Partner__c,
                Partner_First_Name__c,
                Partner_Last_Name__c,
                Partner_Date_of_Birth__c,
                Filing_Status__c
            FROM RetiFlo_Client__c
            WHERE External_Id__c = :externalId
            WITH USER_MODE
            ORDER BY Last_Fetched__c DESC NULLS LAST
            LIMIT 20
        ];
        for (RetiFlo_Client__c candidate : candidates) {
            if (candidate.Sync_State__c != STATE_GONE) {
                return candidate;
            }
        }
        return candidates.isEmpty() ? null : candidates[0];
    }

    /**
     * @param snapshot A stored copy, with its identity fields queried
     * @return RetiFlo's side of the client as a profile; primary is null when no identity is held
     */
    public static RetiFloClientProfile toProfile(RetiFlo_Client__c snapshot) {
        RetiFloClientProfile profile = new RetiFloClientProfile();
        profile.externalId = snapshot.External_Id__c;
        profile.advisorEmail = snapshot.Advisor_Email__c;
        profile.filingStatus = snapshot.Filing_Status__c;
        if (snapshot.Identity_Readable__c != true) {
            return profile;
        }
        profile.primary = new RetiFloModels.Person();
        profile.primary.firstName = snapshot.Primary_First_Name__c;
        profile.primary.lastName = snapshot.Primary_Last_Name__c;
        profile.primary.email = snapshot.Primary_Email__c;
        profile.primary.dateOfBirth = snapshot.Primary_Date_of_Birth__c;
        profile.primary.state = snapshot.Primary_State__c;
        if (snapshot.Has_Partner__c == true) {
            profile.partner = new RetiFloModels.Person();
            profile.partner.firstName = snapshot.Partner_First_Name__c;
            profile.partner.lastName = snapshot.Partner_Last_Name__c;
            profile.partner.dateOfBirth = snapshot.Partner_Date_of_Birth__c;
        }
        profile.displayName = RetiFloClientProfile.nameOf(profile.primary);
        return profile;
    }

    private static void assess(List<RetiFlo_Client__c> snapshots) {
        Set<String> externalIds = new Set<String>();
        for (RetiFlo_Client__c snapshot : snapshots) {
            if (String.isNotBlank(snapshot.External_Id__c)) {
                externalIds.add(snapshot.External_Id__c);
            }
        }
        Map<String, RetiFloClientProfile> salesforceSides = RetiFloClientSources.findProfiles(externalIds);
        for (RetiFlo_Client__c snapshot : snapshots) {
            RetiFloClientProfile salesforceSide = salesforceSides.get(snapshot.External_Id__c);
            snapshot.Account__c = salesforceSide?.accountId;
            snapshot.Contact__c = salesforceSide?.contactId;
            snapshot.Source_Model__c = salesforceSide?.sourceName;
            snapshot.Difference_Count__c = null;
            if (snapshot.Status__c == STATUS_WITHDRAWN) {
                snapshot.Sync_State__c = STATE_GONE;
            } else if (salesforceSide == null) {
                snapshot.Sync_State__c = STATE_RETIFLO_ONLY;
            } else if (snapshot.Identity_Readable__c != true) {
                snapshot.Sync_State__c = STATE_NOT_COMPARABLE;
            } else {
                Integer count = RetiFloClientDifference.compare(salesforceSide, toProfile(snapshot)).size();
                snapshot.Difference_Count__c = count;
                snapshot.Sync_State__c = count == 0 ? STATE_IN_SYNC : STATE_DIFFERENCES;
            }
        }
    }

    private static RetiFlo_Client__c toSnapshot(RetiFloModels.Client client, Datetime fetchedAt) {
        Boolean readable = client.isIdentityReadable();
        Boolean hasPartner = readable && client.hasPartner == true && client.partner != null;
        String name = RetiFloClientProfile.nameOf(client.primary);
        // Every field is assigned, nulls included, so that an identity RetiFlo no
        // longer returns is removed from the copy too.
        return new RetiFlo_Client__c(
            Client_Id__c = client.clientId,
            Name = String.isBlank(name) ? 'RetiFlo client ' + client.clientId?.left(8) : name.left(80),
            External_Id__c = client.externalId,
            Status__c = client.status,
            Mode__c = client.mode,
            Advisor_Email__c = client.advisorEmail,
            Identity_Readable__c = readable,
            Primary_First_Name__c = client.primary?.firstName,
            Primary_Last_Name__c = client.primary?.lastName,
            Primary_Email__c = client.primary?.email,
            Primary_Date_of_Birth__c = client.primary?.dateOfBirth,
            Primary_State__c = client.primary?.state,
            Has_Partner__c = hasPartner,
            Partner_First_Name__c = hasPartner ? client.partner.firstName : null,
            Partner_Last_Name__c = hasPartner ? client.partner.lastName : null,
            Partner_Date_of_Birth__c = hasPartner ? client.partner.dateOfBirth : null,
            Filing_Status__c = client.filingStatus,
            Created_At__c = client.createdAt,
            Invitation_Sent_At__c = client.invitationSentAt,
            Invitation_Expires_At__c = client.invitationExpiresAt,
            Accepted_At__c = client.acceptedAt,
            Ended_At__c = client.endedAt,
            Last_Fetched__c = fetchedAt,
            Last_Error_Code__c = null,
            Last_Error_Message__c = null
        );
    }
}

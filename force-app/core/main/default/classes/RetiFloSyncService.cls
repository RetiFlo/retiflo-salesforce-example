/**
 * The operations of the RetiFlo sync: create a Salesforce client in RetiFlo,
 * refresh the copy of RetiFlo's clients, compare the two sides, and apply a
 * chosen value to whichever side is out of date.
 *
 * Every operation returns an Outcome and never throws: a refusal is a result
 * to show, and returning it (rather than throwing) lets the transaction commit,
 * so the trail of API calls is kept even when RetiFlo said no. Each operation
 * makes its callout before any DML and flushes the call log last.
 *
 * Two rules keep a failure from leaving things half done. What RetiFlo has done
 * stands: if its answer cannot be copied here afterwards, the operation still
 * succeeded and says so with a warning. What Salesforce was asked to write is
 * all or nothing: if any part of it fails, every part is undone.
 */
@SuppressWarnings('PMD.AvoidCatchingGenericException, PMD.CyclomaticComplexity')
public with sharing class RetiFloSyncService {
    /** Something failed that neither RetiFlo nor the sync's own checks explain. */
    public static final String CODE_UNEXPECTED = 'unexpected_error';
    /** Nothing was chosen to send. */
    public static final String CODE_NOTHING_TO_DO = 'nothing_chosen';
    /** A warning: RetiFlo did what was asked, but the copy of its answer could not be saved here. */
    public static final String CODE_COPY_NOT_SAVED = 'copy_not_saved';
    private static final Integer PAGE_SIZE = 200;

    /** What an operation did, in a shape the sync screen can show. */
    public class Outcome {
        @AuraEnabled
        public Boolean success = true;
        /** RetiFlo's refusal code, or one of this project's own codes; null on success. */
        @AuraEnabled
        public String code;
        @AuraEnabled
        public String message;
        /** The request field a refusal is about, when RetiFlo names one. */
        @AuraEnabled
        public String field;
        @AuraEnabled
        public Integer httpStatus;
        @AuraEnabled
        public Integer retryAfterSeconds;
        @AuraEnabled
        public String externalId;
        @AuraEnabled
        public String clientId;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public String syncState;
        @AuraEnabled
        public Integer differenceCount;
        /** created or reopened, on a create. */
        @AuraEnabled
        public String result;
        /** True when a create repeated an earlier one and made nothing. */
        @AuraEnabled
        public Boolean replay = false;
        @AuraEnabled
        public List<String> warnings = new List<String>();
        /** On a refresh page: the cursor of the next page, null on the last. */
        @AuraEnabled
        public String nextCursor;
        /** On a refresh: how many copies were written or marked. */
        @AuraEnabled
        public Integer count;
        /** On a refresh: when it began; pass it back with each later page and to finishRefresh. */
        @AuraEnabled
        public Datetime refreshStartedAt;
    }

    /** The answer to a connection test, in a shape the sync screen can show. */
    public class Connection {
        @AuraEnabled
        public Boolean success = true;
        @AuraEnabled
        public String code;
        @AuraEnabled
        public String message;
        @AuraEnabled
        public String firmName;
        @AuraEnabled
        public String credentialName;
        @AuraEnabled
        public List<String> scopes = new List<String>();
        @AuraEnabled
        public Integer requestsPerMinute;
        @AuraEnabled
        public Integer createsPerDay;
        @AuraEnabled
        public Integer rotationGraceHours;
        /** Who can open a client: assigned or all; null when RetiFlo does not say. */
        @AuraEnabled
        public String advisorAccess;
        /** When a rotated key stops working; null when the key is not being rotated. */
        @AuraEnabled
        public Datetime rotatesAt;
    }

    private final RetiFloApi api = new RetiFloApi();

    /**
     * Tests the connection to RetiFlo with the firm's key.
     * @return the firm, the key's scopes and the limits in force, or the refusal
     */
    public Connection testConnection() {
        Connection connection = new Connection();
        try {
            RetiFloModels.WhoAmI me = this.api.whoAmI();
            connection.firmName = me.firm?.name;
            connection.advisorAccess = me.firm?.advisorAccess;
            connection.credentialName = me.credential?.name;
            connection.scopes = me.credential?.scopes ?? new List<String>();
            connection.rotatesAt = me.credential?.rotatesAt;
            connection.requestsPerMinute = me.limits?.requestsPerMinute;
            connection.createsPerDay = me.limits?.createsPerDay;
            connection.rotationGraceHours = me.limits?.rotationGraceHours;
        } catch (Exception e) {
            connection.success = false;
            connection.message = e.getMessage();
            connection.code = e instanceof RetiFloProblemException ? ((RetiFloProblemException) e).code : CODE_UNEXPECTED;
        } finally {
            RetiFloApiLogger.flush();
        }
        return connection;
    }

    /**
     * Creates a Salesforce client in RetiFlo.
     * @param externalId The CRM id of the client
     * @param mode created (held), hands_off or invite
     * @param idempotencyKey A key made once for this create and reused on a retry
     * @return the outcome
     */
    public Outcome create(String externalId, String mode, String idempotencyKey) {
        return create(externalId, mode, idempotencyKey, false);
    }

    /**
     * Creates a Salesforce client in RetiFlo, optionally without this side's own
     * checks, so that RetiFlo's validation can be exercised with incomplete data.
     * @param externalId The CRM id of the client
     * @param mode created (held), hands_off or invite
     * @param idempotencyKey A key made once for this create and reused on a retry
     * @param skipChecks true to send the client even when it looks incomplete here
     * @return the outcome
     */
    public Outcome create(String externalId, String mode, String idempotencyKey, Boolean skipChecks) {
        Outcome outcome = begin(externalId);
        try {
            RetiFloClientProfile profile = RetiFloClientSources.requireProfile(externalId);
            List<String> problems = skipChecks == true ? new List<String>() : profile.validate();
            if (!problems.isEmpty()) {
                throw RetiFloSyncException.of(RetiFloSyncException.CODE_INCOMPLETE, String.join(problems, ' '));
            }
            succeed(outcome, this.api.createClient(buildCreateRequest(profile, mode), idempotencyKey));
        } catch (Exception e) {
            fail(outcome, e);
        } finally {
            RetiFloApiLogger.flush();
        }
        return outcome;
    }

    /**
     * Reads one page of RetiFlo's clients into the stored copy, with the firm's
     * advisor access mode at the time, which a whoami call made first supplies.
     * @param cursor The previous page's nextCursor, or null for the first page
     * @param refreshStartedAt The value the first page returned, or null on the first page
     * @return the outcome, with nextCursor, count and refreshStartedAt
     */
    public Outcome refreshPage(String cursor, Datetime refreshStartedAt) {
        Outcome outcome = begin(null);
        outcome.refreshStartedAt = refreshStartedAt ?? System.now();
        try {
            String advisorAccess = this.api.whoAmI().firm?.advisorAccess;
            RetiFloModels.ClientPage page = this.api.listClients(cursor, PAGE_SIZE, null);
            outcome.count = RetiFloSnapshotStore.store(page.clients, System.now(), advisorAccess).size();
            outcome.nextCursor = page.nextCursor;
        } catch (Exception e) {
            fail(outcome, e);
        } finally {
            RetiFloApiLogger.flush();
        }
        return outcome;
    }

    /**
     * Ends a complete refresh: copies its pages did not return are marked Gone.
     * Call it only after the last page succeeded.
     * @param refreshStartedAt The value the first page returned
     * @return the outcome, with count as the number marked Gone
     */
    public Outcome finishRefresh(Datetime refreshStartedAt) {
        Outcome outcome = begin(null);
        try {
            if (refreshStartedAt == null) {
                throw RetiFloSyncException.of(CODE_NOTHING_TO_DO, 'The refresh has no start time.');
            }
            outcome.refreshStartedAt = refreshStartedAt;
            outcome.count = RetiFloSnapshotStore.markGone(refreshStartedAt);
        } catch (Exception e) {
            fail(outcome, e);
        }
        return outcome;
    }

    /**
     * Reads one client from RetiFlo into the stored copy.
     * @param externalId The CRM id of the client
     * @return the outcome
     */
    public Outcome refreshOne(String externalId) {
        Outcome outcome = begin(externalId);
        try {
            succeed(outcome, this.api.getClient(externalId));
        } catch (Exception e) {
            fail(outcome, e);
        } finally {
            RetiFloApiLogger.flush();
        }
        return outcome;
    }

    /**
     * Lists the fields on which Salesforce and the stored copy of RetiFlo disagree.
     * @param externalId The CRM id of the client
     * @return the differences; empty when there is no copy, no Salesforce client, or nothing differs
     */
    public List<RetiFloClientDifference> differences(String externalId) {
        RetiFlo_Client__c snapshot = RetiFloSnapshotStore.findByExternalId(externalId);
        RetiFloClientProfile salesforceSide = RetiFloClientSources.findProfiles(new Set<String>{ externalId }).get(externalId);
        if (snapshot == null || salesforceSide == null) {
            return new List<RetiFloClientDifference>();
        }
        return RetiFloClientDifference.compare(salesforceSide, RetiFloSnapshotStore.toProfile(snapshot));
    }

    /**
     * Sends Salesforce's values to RetiFlo for the chosen fields. RetiFlo takes
     * the primary person whole and the partner whole, so choosing one field of
     * either sends all of that person as Salesforce holds them.
     * @param externalId The CRM id of the client
     * @param fields The fields to send, from RetiFloClientProfile.FIELDS
     * @return the outcome
     */
    public Outcome pushToRetiFlo(String externalId, Set<String> fields) {
        Outcome outcome = begin(externalId);
        try {
            RetiFloClientProfile profile = RetiFloClientSources.requireProfile(externalId);
            RetiFloModels.ClientRequest request = buildUpdateRequest(profile, fields);
            if (request == null) {
                throw RetiFloSyncException.of(CODE_NOTHING_TO_DO, 'No field was chosen to send to RetiFlo.');
            }
            succeed(outcome, this.api.updateClient(externalId, request));
        } catch (Exception e) {
            fail(outcome, e);
        } finally {
            RetiFloApiLogger.flush();
        }
        return outcome;
    }

    /**
     * Writes RetiFlo's values, from the stored copy, into Salesforce for the
     * chosen fields. Makes no call to RetiFlo.
     * @param externalId The CRM id of the client
     * @param fields The fields to write, from RetiFloClientProfile.FIELDS
     * @return the outcome
     */
    public Outcome pullToSalesforce(String externalId, Set<String> fields) {
        Outcome outcome = begin(externalId);
        Savepoint beforeWriting = null;
        try {
            if (fields == null || fields.isEmpty()) {
                throw RetiFloSyncException.of(CODE_NOTHING_TO_DO, 'No field was chosen to write to Salesforce.');
            }
            RetiFloClientProfile salesforceSide = RetiFloClientSources.requireProfile(externalId);
            RetiFlo_Client__c snapshot = RetiFloSnapshotStore.findByExternalId(externalId);
            RetiFloClientProfile desired = snapshot == null ? null : RetiFloSnapshotStore.toProfile(snapshot);
            if (desired == null || !desired.isIdentityReadable()) {
                throw RetiFloSyncException.of(
                    RetiFloSyncException.CODE_NO_COPY,
                    'There is no copy of this client\'s RetiFlo details to take values from. Refresh from RetiFlo first.'
                );
            }
            desired.externalId = externalId;
            // A source may write several records (a person, a partner, a household); a failure part-way undoes them all.
            beforeWriting = Database.setSavepoint();
            RetiFloClientSources.named(salesforceSide.sourceName).save(desired, fields);
            List<RetiFlo_Client__c> updated = RetiFloSnapshotStore.reassess(new Set<String>{ externalId });
            describe(outcome, updated.isEmpty() ? snapshot : updated[0]);
        } catch (Exception e) {
            if (beforeWriting != null) {
                Database.rollback(beforeWriting);
            }
            fail(outcome, e);
        }
        return outcome;
    }

    /**
     * Sends the client's invitation, or sends it again.
     * @param externalId The CRM id of the client
     * @return the outcome
     */
    public Outcome sendInvitation(String externalId) {
        Outcome outcome = begin(externalId);
        try {
            succeed(outcome, this.api.sendInvitation(externalId));
        } catch (Exception e) {
            fail(outcome, e);
        } finally {
            RetiFloApiLogger.flush();
        }
        return outcome;
    }

    /**
     * Withdraws a client who has not yet accepted.
     * @param externalId The CRM id of the client
     * @return the outcome
     */
    public Outcome withdraw(String externalId) {
        Outcome outcome = begin(externalId);
        try {
            succeed(outcome, this.api.withdrawClient(externalId));
        } catch (Exception e) {
            fail(outcome, e);
        } finally {
            RetiFloApiLogger.flush();
        }
        return outcome;
    }

    /**
     * Gives a Salesforce client's id to a client the firm added in the RetiFlo app.
     * @param clientId RetiFlo's id of the client
     * @param externalId The CRM id of the Salesforce client to link it to
     * @return the outcome
     */
    public Outcome link(String clientId, String externalId) {
        Outcome outcome = begin(externalId);
        outcome.clientId = clientId;
        try {
            RetiFloClientSources.requireProfile(externalId);
            succeed(outcome, this.api.attachExternalId(clientId, externalId));
        } catch (Exception e) {
            fail(outcome, e);
        } finally {
            RetiFloApiLogger.flush();
        }
        return outcome;
    }

    /**
     * @param profile The Salesforce side of the client
     * @param mode created, hands_off or invite
     * @return the create request; the advisor is the recorded one, else the record owner
     */
    public static RetiFloModels.ClientRequest buildCreateRequest(RetiFloClientProfile profile, String mode) {
        RetiFloModels.ClientRequest request = new RetiFloModels.ClientRequest();
        request.externalId = profile.externalId;
        request.mode = mode;
        request.primary = profile.primary;
        request.filingStatus = profile.filingStatus;
        request.hasPartner = profile.partner != null;
        request.partner = partnerForRequest(profile.partner);
        request.advisorEmail = profile.effectiveAdvisorEmail();
        return request;
    }

    /**
     * @param profile The Salesforce side of the client
     * @param fields The fields chosen to send
     * @return the change request, or null when the chosen fields send nothing
     */
    public static RetiFloModels.ClientRequest buildUpdateRequest(RetiFloClientProfile profile, Set<String> fields) {
        Set<String> chosen = fields ?? new Set<String>();
        RetiFloModels.ClientRequest request = new RetiFloModels.ClientRequest();
        Boolean sendsSomething = false;
        if (intersects(chosen, RetiFloClientProfile.PRIMARY_FIELDS)) {
            request.primary = profile.primary;
            sendsSomething = true;
        }
        if (chosen.contains(RetiFloClientProfile.HAS_PARTNER) || intersects(chosen, RetiFloClientProfile.PARTNER_FIELDS)) {
            request.hasPartner = profile.partner != null;
            request.partner = partnerForRequest(profile.partner);
            sendsSomething = true;
        }
        if (chosen.contains(RetiFloClientProfile.FILING_STATUS)) {
            request.filingStatus = profile.filingStatus;
            sendsSomething = true;
        }
        if (chosen.contains(RetiFloClientProfile.ADVISOR_EMAIL) && profile.effectiveAdvisorEmail() != null) {
            request.advisorEmail = profile.effectiveAdvisorEmail();
            sendsSomething = true;
        }
        return sendsSomething ? request : null;
    }

    private static RetiFloModels.Person partnerForRequest(RetiFloModels.Person partner) {
        if (partner == null) {
            return null;
        }
        // A partner carries a name and a date of birth only; RetiFlo refuses an email or a state here.
        RetiFloModels.Person sent = new RetiFloModels.Person();
        sent.firstName = partner.firstName;
        sent.lastName = partner.lastName;
        sent.dateOfBirth = partner.dateOfBirth;
        return sent;
    }

    private static Boolean intersects(Set<String> chosen, Set<String> fieldGroup) {
        for (String field : fieldGroup) {
            if (chosen.contains(field)) {
                return true;
            }
        }
        return false;
    }

    private static Outcome begin(String externalId) {
        Outcome outcome = new Outcome();
        outcome.externalId = externalId;
        return outcome;
    }

    private static void succeed(Outcome outcome, RetiFloModels.Client client) {
        // RetiFlo has done what was asked, and that stands whatever happens to the copy kept here.
        outcome.clientId = client.clientId;
        outcome.status = client.status;
        outcome.result = client.outcome;
        outcome.replay = client.idempotentReplay == true;
        for (RetiFloModels.Warning warning : client.warnings ?? new List<RetiFloModels.Warning>()) {
            outcome.warnings.add(warning.code + ': ' + warning.message);
        }
        Savepoint beforeCopying = Database.setSavepoint();
        try {
            describe(outcome, RetiFloSnapshotStore.store(new List<RetiFloModels.Client>{ client }, System.now())[0]);
        } catch (Exception e) {
            Database.rollback(beforeCopying);
            outcome.warnings.add(
                CODE_COPY_NOT_SAVED +
                    ': RetiFlo did this, but its answer could not be copied to Salesforce (' +
                    e.getMessage() +
                    '). Use Refresh from RetiFlo to read it again.'
            );
        }
    }

    private static void describe(Outcome outcome, RetiFlo_Client__c snapshot) {
        outcome.clientId = snapshot.Client_Id__c;
        outcome.status = snapshot.Status__c;
        outcome.syncState = snapshot.Sync_State__c;
        outcome.differenceCount = snapshot.Difference_Count__c?.intValue();
    }

    private static void fail(Outcome outcome, Exception e) {
        outcome.success = false;
        outcome.message = e.getMessage();
        if (e instanceof RetiFloProblemException) {
            RetiFloProblemException problem = (RetiFloProblemException) e;
            outcome.code = problem.code;
            outcome.field = problem.field;
            outcome.httpStatus = problem.httpStatus;
            outcome.retryAfterSeconds = problem.retryAfterSeconds;
        } else if (e instanceof RetiFloSyncException) {
            outcome.code = ((RetiFloSyncException) e).code;
        } else {
            outcome.code = CODE_UNEXPECTED;
        }
    }
}

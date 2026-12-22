/**
 * Client for the RetiFlo CRM API, version 1: one method per endpoint.
 *
 * The host and the firm's key live in the Named Credential "RetiFlo"; nothing
 * secret is in code. Every call is noted with RetiFloApiLogger; the caller
 * flushes the log once its callouts are done. A call that does not succeed
 * throws RetiFloProblemException carrying RetiFlo's stable code.
 *
 * @example
 * RetiFloApi api = new RetiFloApi();
 * RetiFloModels.WhoAmI me = api.whoAmI();
 * RetiFloApiLogger.flush();
 */
public with sharing class RetiFloApi {
    @TestVisible
    private static final String BASE_ADDRESS = 'callout:RetiFlo/api/crm/v1';
    private static final Integer TIMEOUT_MS = 30000;
    private static final Integer MIN_KEY_LENGTH = 8;
    private static final Integer MAX_KEY_LENGTH = 128;

    /**
     * Tests the connection.
     * @return the credential's firm, scopes and the limits in force
     * @throws RetiFloProblemException when the call does not succeed
     */
    public RetiFloModels.WhoAmI whoAmI() {
        HttpResponse response = send('GET', '/whoami', null, null, null);
        return (RetiFloModels.WhoAmI) parse(response, RetiFloModels.WhoAmI.class);
    }

    /**
     * Reads one page of the firm's clients, newest first.
     * @param cursor The previous page's nextCursor, or null for the first page
     * @param pageSize Clients per page, 1 to 200, or null for RetiFlo's default
     * @param status Only clients in this status, or null for all
     * @return the page; its nextCursor is null on the last page
     * @throws RetiFloProblemException when the call does not succeed
     */
    public RetiFloModels.ClientPage listClients(String cursor, Integer pageSize, String status) {
        List<String> query = new List<String>();
        if (String.isNotBlank(cursor)) {
            query.add('cursor=' + EncodingUtil.urlEncode(cursor, 'UTF-8'));
        }
        if (pageSize != null) {
            query.add('limit=' + pageSize);
        }
        if (String.isNotBlank(status)) {
            query.add('status=' + EncodingUtil.urlEncode(status, 'UTF-8'));
        }
        String path = '/clients' + (query.isEmpty() ? '' : '?' + String.join(query, '&'));
        HttpResponse response = send('GET', path, null, null, null);
        RetiFloModels.ClientPage page = (RetiFloModels.ClientPage) parse(response, RetiFloModels.ClientPage.class);
        page.clients = page.clients ?? new List<RetiFloModels.Client>();
        return page;
    }

    /**
     * Reads one client by the CRM's id.
     * @param externalId The CRM's id for the client
     * @return the client as RetiFlo holds it
     * @throws RetiFloProblemException when the call does not succeed (client_not_found when RetiFlo has none)
     */
    public RetiFloModels.Client getClient(String externalId) {
        HttpResponse response = send('GET', clientPath(externalId), null, null, externalId);
        return (RetiFloModels.Client) parse(response, RetiFloModels.Client.class);
    }

    /**
     * Creates a client. Sending the same key and the same request again returns the
     * first result (idempotentReplay is true) and makes nothing.
     * @param request The client to create; externalId, mode, primary, filingStatus and hasPartner are required
     * @param idempotencyKey A key made once per intended create and reused on every retry of it, 8 to 128 characters
     * @return the client; outcome is created or reopened
     * @throws RetiFloProblemException when the call does not succeed
     */
    public RetiFloModels.Client createClient(RetiFloModels.ClientRequest request, String idempotencyKey) {
        if (request == null) {
            throw new IllegalArgumentException('A create needs a request.');
        }
        Integer keyLength = idempotencyKey?.length() ?? 0;
        if (keyLength < MIN_KEY_LENGTH || keyLength > MAX_KEY_LENGTH) {
            throw new IllegalArgumentException('A create needs an idempotency key of 8 to 128 characters.');
        }
        HttpResponse response = send('POST', '/clients', toJson(request), idempotencyKey, request.externalId);
        return (RetiFloModels.Client) parse(response, RetiFloModels.Client.class);
    }

    /**
     * Changes a client's identity or advisor. RetiFlo takes primary and partner whole,
     * and refuses identity changes once the person has accepted or claimed.
     * @param externalId The CRM's id for the client
     * @param request The fields to change; fields left null are not sent
     * @return the client after the change
     * @throws RetiFloProblemException when the call does not succeed
     */
    public RetiFloModels.Client updateClient(String externalId, RetiFloModels.ClientRequest request) {
        if (request == null) {
            throw new IllegalArgumentException('A change needs a request.');
        }
        // The id is in the address; the change body does not name it.
        request.externalId = null;
        request.mode = null;
        HttpResponse response = send('PATCH', clientPath(externalId), toJson(request), null, externalId);
        return (RetiFloModels.Client) parse(response, RetiFloModels.Client.class);
    }

    /**
     * Withdraws a client who has not yet accepted.
     * @param externalId The CRM's id for the client
     * @return the withdrawn client; its identity reads null
     * @throws RetiFloProblemException when the call does not succeed
     */
    public RetiFloModels.Client withdrawClient(String externalId) {
        HttpResponse response = send('DELETE', clientPath(externalId), null, null, externalId);
        return (RetiFloModels.Client) parse(response, RetiFloModels.Client.class);
    }

    /**
     * Sends a client's invitation, or sends it again.
     * @param externalId The CRM's id for the client
     * @return the client after the invitation was sent
     * @throws RetiFloProblemException when the call does not succeed
     */
    public RetiFloModels.Client sendInvitation(String externalId) {
        String body = JSON.serialize(new Map<String, Object>{ 'apiVersion' => RetiFloModels.API_VERSION });
        HttpResponse response = send('POST', clientPath(externalId) + '/invitation', body, null, externalId);
        return (RetiFloModels.Client) parse(response, RetiFloModels.Client.class);
    }

    /**
     * Gives the CRM's id to a client the firm added in the RetiFlo app.
     * @param clientId RetiFlo's id for the client, as the list returns it
     * @param externalId The CRM's id to attach
     * @return the client, now named by the CRM's id
     * @throws RetiFloProblemException when the call does not succeed
     */
    public RetiFloModels.Client attachExternalId(String clientId, String externalId) {
        if (String.isBlank(clientId) || String.isBlank(externalId)) {
            throw new IllegalArgumentException('Attaching needs both RetiFlo\'s client id and the CRM\'s id.');
        }
        String body = JSON.serialize(
            new Map<String, Object>{ 'apiVersion' => RetiFloModels.API_VERSION, 'externalId' => externalId }
        );
        String path = '/clients/by-id/' + EncodingUtil.urlEncode(clientId, 'UTF-8') + '/external-id';
        HttpResponse response = send('PUT', path, body, null, externalId);
        return (RetiFloModels.Client) parse(response, RetiFloModels.Client.class);
    }

    private static String clientPath(String externalId) {
        if (String.isBlank(externalId)) {
            throw new IllegalArgumentException('The call needs the CRM\'s id for the client.');
        }
        return '/clients/' + EncodingUtil.urlEncode(externalId, 'UTF-8');
    }

    private static String toJson(Object request) {
        // Nulls are suppressed: RetiFlo refuses fields it does not expect.
        return JSON.serialize(request, true);
    }

    @SuppressWarnings('PMD.ExcessiveParameterList')
    private HttpResponse send(String method, String path, String body, String idempotencyKey, String externalId) {
        HttpRequest request = new HttpRequest();
        request.setEndpoint(BASE_ADDRESS + path);
        request.setMethod(method);
        request.setTimeout(TIMEOUT_MS);
        request.setHeader('Accept', 'application/json');
        if (body != null) {
            request.setHeader('Content-Type', 'application/json');
            request.setBody(body);
        }
        if (idempotencyKey != null) {
            request.setHeader('Idempotency-Key', idempotencyKey);
        }

        Long startedAt = System.currentTimeMillis();
        HttpResponse response;
        try {
            response = new Http().send(request);
        } catch (CalloutException e) {
            RetiFloProblemException unreachable = new RetiFloProblemException(
                'RetiFlo could not be reached: ' + e.getMessage(),
                e
            );
            unreachable.code = RetiFloProblemException.CODE_TRANSPORT;
            note(method, path, unreachable, startedAt, externalId);
            throw unreachable;
        }

        Integer status = response.getStatusCode();
        if (status >= 200 && status < 300) {
            RetiFloApiLogger.record(method, path, status, null, null, System.currentTimeMillis() - startedAt, externalId);
            return response;
        }
        RetiFloProblemException refusal = toProblem(response);
        note(method, path, refusal, startedAt, externalId);
        throw refusal;
    }

    private static void note(String method, String path, RetiFloProblemException problem, Long startedAt, String externalId) {
        RetiFloApiLogger.record(
            method,
            path,
            problem.httpStatus,
            problem.code,
            problem.getMessage(),
            System.currentTimeMillis() - startedAt,
            externalId
        );
    }

    private static RetiFloProblemException toProblem(HttpResponse response) {
        Integer status = response.getStatusCode();
        RetiFloModels.Problem body;
        try {
            body = (RetiFloModels.Problem) JSON.deserialize(response.getBody(), RetiFloModels.Problem.class);
        } catch (Exception e) {
            // Not a Problem body (a proxy's error page, an empty answer): reported by status below.
            body = null;
        }
        Boolean isProblem = body != null && String.isNotBlank(body.code);
        RetiFloProblemException problem = new RetiFloProblemException(
            isProblem ? (body.message ?? body.code) : 'RetiFlo answered HTTP ' + status + ' without a readable reason.'
        );
        problem.httpStatus = status;
        problem.code = isProblem ? body.code : RetiFloProblemException.CODE_HTTP_ERROR;
        problem.field = isProblem ? body.field : null;
        problem.retryAfterSeconds = isProblem ? body.retryAfterSeconds : null;
        String retryAfter = response.getHeader('Retry-After');
        if (problem.retryAfterSeconds == null && String.isNotBlank(retryAfter) && retryAfter.trim().isNumeric()) {
            problem.retryAfterSeconds = Integer.valueOf(retryAfter.trim());
        }
        return problem;
    }

    private static Object parse(HttpResponse response, Type shape) {
        try {
            Object parsed = JSON.deserialize(response.getBody(), shape);
            if (parsed == null) {
                throw new JSONException('The body was empty.');
            }
            return parsed;
        } catch (Exception e) {
            RetiFloProblemException unreadable = new RetiFloProblemException(
                'RetiFlo answered HTTP ' + response.getStatusCode() + ' with a body that could not be read.',
                e
            );
            unreadable.httpStatus = response.getStatusCode();
            unreadable.code = RetiFloProblemException.CODE_UNREADABLE;
            throw unreadable;
        }
    }
}

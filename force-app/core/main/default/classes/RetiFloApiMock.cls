/**
 * Stands in for RetiFlo in tests: answers each callout with the next queued
 * response and keeps the requests it was sent, so a test can check both sides.
 */
@IsTest
public class RetiFloApiMock implements HttpCalloutMock {
    /** The requests received, in order. */
    public List<HttpRequest> requests = new List<HttpRequest>();
    private List<HttpResponse> answers = new List<HttpResponse>();
    private Boolean unreachable = false;

    /**
     * Queues an answer.
     * @param status HTTP status to answer with
     * @param body Body to answer with
     * @return this mock, for chaining
     */
    public RetiFloApiMock answer(Integer status, String body) {
        HttpResponse response = new HttpResponse();
        response.setStatusCode(status);
        response.setHeader('Content-Type', 'application/json');
        response.setBody(body);
        this.answers.add(response);
        return this;
    }

    /**
     * Queues an answer carrying one extra header.
     * @param status HTTP status to answer with
     * @param body Body to answer with
     * @param headerName Name of the header
     * @param headerValue Value of the header
     * @return this mock, for chaining
     */
    public RetiFloApiMock answer(Integer status, String body, String headerName, String headerValue) {
        answer(status, body);
        this.answers[this.answers.size() - 1].setHeader(headerName, headerValue);
        return this;
    }

    /**
     * Makes every callout fail as if RetiFlo could not be reached.
     * @return this mock, for chaining
     */
    public RetiFloApiMock failToConnect() {
        this.unreachable = true;
        return this;
    }

    /**
     * Registers this mock for the test's callouts.
     * @return this mock
     */
    public RetiFloApiMock install() {
        Test.setMock(HttpCalloutMock.class, this);
        return this;
    }

    /**
     * @return the last request received
     */
    public HttpRequest lastRequest() {
        return this.requests[this.requests.size() - 1];
    }

    /**
     * @param request The callout
     * @return the next queued answer
     */
    public HttpResponse respond(HttpRequest request) {
        this.requests.add(request);
        if (this.unreachable) {
            CalloutException failure = new CalloutException();
            failure.setMessage('Read timed out');
            throw failure;
        }
        Assert.isFalse(this.answers.isEmpty(), 'The mock was asked for more answers than the test queued.');
        return this.answers.remove(0);
    }

    /**
     * @param externalId The CRM's id of the client
     * @param status The client's status
     * @return one client's JSON, a couple with its identity included
     */
    public static String clientJson(String externalId, String status) {
        return '{"apiVersion":"1","externalId":"' +
            externalId +
            '","clientId":"0b0f6a0e-1111-4222-8333-444455556666","status":"' +
            status +
            '","mode":"invite","advisorEmail":"jay@smithassoc.example",' +
            '"primary":{"firstName":"Chris","lastName":"Andrews","email":"chris@example.com","dateOfBirth":"1968-04-12","state":"IA"},' +
            '"filingStatus":"married_filing_jointly","hasPartner":true,' +
            '"partner":{"firstName":"Layne","lastName":"Andrews","dateOfBirth":"1970-09-30"},' +
            '"createdAt":"2026-12-01T15:04:05.000Z","invitationSentAt":"2026-12-01T15:04:06.000Z",' +
            '"invitationExpiresAt":"2026-12-15T15:04:06.000Z","acceptedAt":null,"endedAt":null}';
    }

    /**
     * @param advisorAccess The firm's advisor access mode (assigned or all), or null to leave it out
     * @return a whoami answer's JSON
     */
    public static String whoAmIJson(String advisorAccess) {
        return '{"apiVersion":"1","limits":{"requestsPerMinute":60,"createsPerDay":500,"rotationGraceHours":24},' +
            '"firm":{"name":"Smith Associates"' +
            (advisorAccess == null ? '' : ',"advisorAccess":"' + advisorAccess + '"') +
            '},"credential":{"name":"Salesforce","scopes":["clients:read","clients:write"],"issuedAt":"2026-12-01T15:04:05.000Z"}}';
    }

    /**
     * @param code RetiFlo's refusal code
     * @param message Text for a person
     * @return a Problem body's JSON
     */
    public static String problemJson(String code, String message) {
        return '{"apiVersion":"1","code":"' + code + '","message":"' + message + '"}';
    }
}

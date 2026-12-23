/**
 * Tests RetiFloApi against a mocked RetiFlo: what each call sends, how each
 * answer is read, and how refusals and failures surface.
 */
@IsTest
private class RetiFloApiTest {
    @TestSetup
    static void grantAccess() {
        RetiFloTestAccess.grantCore();
    }

    private static final String EXTERNAL_ID = '001000000000001AAA';
    private static final String CLIENT_ID = '0b0f6a0e-1111-4222-8333-444455556666';
    private static final String IDEMPOTENCY_KEY = 'create-001000000000001AAA-1';

    private static RetiFloModels.ClientRequest coupleRequest() {
        RetiFloModels.ClientRequest request = new RetiFloModels.ClientRequest();
        request.externalId = EXTERNAL_ID;
        request.mode = RetiFloModels.MODE_INVITE;
        request.filingStatus = 'married_filing_jointly';
        request.hasPartner = true;
        request.primary = new RetiFloModels.Person();
        request.primary.firstName = 'Chris';
        request.primary.lastName = 'Andrews';
        request.primary.email = 'chris@example.com';
        request.primary.dateOfBirth = Date.newInstance(1968, 4, 12);
        request.primary.state = 'IA';
        request.partner = new RetiFloModels.Person();
        request.partner.firstName = 'Layne';
        request.partner.dateOfBirth = Date.newInstance(1970, 9, 30);
        return request;
    }

    private static RetiFloProblemException expectProblem(String method) {
        RetiFloApi api = new RetiFloApi();
        try {
            switch on method {
                when 'get' {
                    api.getClient(EXTERNAL_ID);
                }
                when 'create' {
                    api.createClient(coupleRequest(), IDEMPOTENCY_KEY);
                }
                when else {
                    api.whoAmI();
                }
            }
            Assert.fail('Expected RetiFloProblemException to be thrown');
        } catch (RetiFloProblemException problem) {
            return problem;
        }
        return null;
    }

    @IsTest
    static void shouldReadFirmAndLimits_WhenWhoAmISucceeds() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock()
                .answer(
                    200,
                    '{"apiVersion":"1","limits":{"requestsPerMinute":60,"createsPerDay":500,"rotationGraceHours":24},' +
                        '"firm":{"name":"Smith Associates"},' +
                        '"credential":{"name":"Salesforce","scopes":["clients:read","clients:write"],"issuedAt":"2026-12-01T15:04:05.000Z"}}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloModels.WhoAmI me = new RetiFloApi().whoAmI();
            Test.stopTest();

            // Then
            Assert.areEqual('Smith Associates', me.firm.name, 'The firm name should be read');
            Assert.areEqual(60, me.limits.requestsPerMinute, 'The per-minute limit should be read');
            Assert.areEqual(2, me.credential.scopes.size(), 'Both scopes should be read');
            Assert.areEqual('GET', mock.lastRequest().getMethod(), 'whoami is a GET');
            Assert.areEqual(RetiFloApi.BASE_ADDRESS + '/whoami', mock.lastRequest().getEndpoint(), 'whoami address');
        }
    }

    @IsTest
    static void shouldSendCursorLimitAndStatus_WhenListingClients() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock()
                .answer(
                    200,
                    '{"apiVersion":"1","clients":[' + RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited') + '],"nextCursor":"abc=="}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloModels.ClientPage page = new RetiFloApi().listClients('p 1', 200, 'invited');
            Test.stopTest();

            // Then
            Assert.areEqual(1, page.clients.size(), 'One client should be read');
            Assert.areEqual('abc==', page.nextCursor, 'The next cursor should be read');
            Assert.areEqual(
                RetiFloApi.BASE_ADDRESS + '/clients?cursor=p+1&limit=200&status=invited',
                mock.lastRequest().getEndpoint(),
                'The query should carry the encoded cursor, the limit and the status'
            );
        }
    }

    @IsTest
    static void shouldReturnEmptyList_WhenPageHasNoClients() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().answer(200, '{"apiVersion":"1","nextCursor":null}').install();

            // When
            Test.startTest();
            RetiFloModels.ClientPage page = new RetiFloApi().listClients(null, null, null);
            Test.stopTest();

            // Then
            Assert.areEqual(0, page.clients.size(), 'A missing list should read as empty, not null');
            Assert.isNull(page.nextCursor, 'The last page has no cursor');
            Assert.areEqual(RetiFloApi.BASE_ADDRESS + '/clients', mock.lastRequest().getEndpoint(), 'No query when nothing is asked');
        }
    }

    @IsTest
    static void shouldReadIdentityAndDates_WhenGettingClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited')).install();

            // When
            Test.startTest();
            RetiFloModels.Client client = new RetiFloApi().getClient(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual(CLIENT_ID, client.clientId, 'RetiFlo\'s id should be read');
            Assert.areEqual('invited', client.status, 'The status should be read');
            Assert.areEqual(Date.newInstance(1968, 4, 12), client.primary.dateOfBirth, 'The date of birth should be read as a date');
            Assert.areEqual('Layne', client.partner.firstName, 'The partner should be read');
            Assert.areEqual(
                Datetime.newInstanceGmt(2026, 12, 1, 15, 4, 5),
                client.createdAt,
                'The creation time should be read as a UTC date-time'
            );
            Assert.isNull(client.acceptedAt, 'A null date-time stays null');
            Assert.isTrue(client.isIdentityReadable(), 'An open client\'s identity is readable');
        }
    }

    @IsTest
    static void shouldReportIdentityUnreadable_WhenEngagementEnded() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock()
                .answer(
                    200,
                    '{"apiVersion":"1","externalId":"' +
                        EXTERNAL_ID +
                        '","clientId":"' +
                        CLIENT_ID +
                        '","status":"ended","mode":"invite","advisorEmail":null,"primary":null,"filingStatus":null,' +
                        '"partner":null,"hasPartner":null,"createdAt":"2026-12-01T15:04:05.000Z","endedAt":"2026-12-20T10:00:00.000Z"}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloModels.Client client = new RetiFloApi().getClient(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.isFalse(client.isIdentityReadable(), 'An ended client has no identity to compare');
            Assert.isNull(client.hasPartner, 'hasPartner reads null once ended');
        }
    }

    @IsTest
    static void shouldSendKeyAndOmitNulls_WhenCreatingClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock()
                .answer(201, RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited').removeEnd('}') + ',"outcome":"created"}')
                .install();

            // When
            Test.startTest();
            RetiFloModels.Client client = new RetiFloApi().createClient(coupleRequest(), IDEMPOTENCY_KEY);
            Test.stopTest();

            // Then
            HttpRequest sent = mock.lastRequest();
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(sent.getBody());
            Map<String, Object> partner = (Map<String, Object>) body.get('partner');
            Map<String, Object> primary = (Map<String, Object>) body.get('primary');
            Assert.areEqual('created', client.outcome, 'The outcome should be read');
            Assert.areEqual('POST', sent.getMethod(), 'A create is a POST');
            Assert.areEqual(IDEMPOTENCY_KEY, sent.getHeader('Idempotency-Key'), 'The idempotency key should be sent');
            Assert.areEqual('1', body.get('apiVersion'), 'The body repeats the API version');
            Assert.areEqual('1968-04-12', primary.get('dateOfBirth'), 'Dates are sent as YYYY-MM-DD');
            Assert.isFalse(body.containsKey('advisorEmail'), 'A null advisor email is not sent');
            Assert.isFalse(partner.containsKey('email'), 'A partner carries no email');
            Assert.isFalse(partner.containsKey('lastName'), 'A null last name is not sent');
        }
    }

    @IsTest
    static void shouldRejectBeforeCalling_WhenIdempotencyKeyTooShort() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When/Then
            Test.startTest();
            try {
                new RetiFloApi().createClient(coupleRequest(), 'short');
                Assert.fail('Expected IllegalArgumentException to be thrown');
            } catch (IllegalArgumentException e) {
                Assert.isTrue(e.getMessage().contains('idempotency key'), 'The message should name the key');
            }
            Test.stopTest();
            Assert.areEqual(0, mock.requests.size(), 'Nothing should be sent');
        }
    }

    @IsTest
    static void shouldRejectBeforeCalling_WhenCreateRequestIsNull() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When/Then
            Test.startTest();
            try {
                new RetiFloApi().createClient(null, IDEMPOTENCY_KEY);
                Assert.fail('Expected IllegalArgumentException to be thrown');
            } catch (IllegalArgumentException e) {
                Assert.isTrue(e.getMessage().contains('request'), 'The message should name the request');
            }
            Test.stopTest();
            Assert.areEqual(0, mock.requests.size(), 'Nothing should be sent');
        }
    }

    @IsTest
    static void shouldPatchWithoutIdOrMode_WhenUpdatingClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'created')).install();

            // When
            Test.startTest();
            RetiFloModels.Client client = new RetiFloApi().updateClient(EXTERNAL_ID, coupleRequest());
            Test.stopTest();

            // Then
            HttpRequest sent = mock.lastRequest();
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(sent.getBody());
            Assert.areEqual('created', client.status, 'The answer should be read');
            Assert.areEqual('PATCH', sent.getMethod(), 'A change is a PATCH');
            Assert.areEqual(RetiFloApi.BASE_ADDRESS + '/clients/' + EXTERNAL_ID, sent.getEndpoint(), 'The id is in the address');
            Assert.isFalse(body.containsKey('externalId'), 'A change does not send the id in its body');
            Assert.isFalse(body.containsKey('mode'), 'A change does not send a mode');
            Assert.isNull(sent.getHeader('Idempotency-Key'), 'A change sends no idempotency key');
        }
    }

    @IsTest
    static void shouldRejectBeforeCalling_WhenUpdateRequestIsNull() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When/Then
            Test.startTest();
            try {
                new RetiFloApi().updateClient(EXTERNAL_ID, null);
                Assert.fail('Expected IllegalArgumentException to be thrown');
            } catch (IllegalArgumentException e) {
                Assert.isTrue(e.getMessage().contains('request'), 'The message should name the request');
            }
            Test.stopTest();
            Assert.areEqual(0, mock.requests.size(), 'Nothing should be sent');
        }
    }

    @IsTest
    static void shouldDelete_WhenWithdrawingClient() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock()
                .answer(
                    200,
                    '{"apiVersion":"1","externalId":null,"clientId":"' +
                        CLIENT_ID +
                        '","status":"withdrawn","mode":"invite","advisorEmail":null,"createdAt":"2026-12-01T15:04:05.000Z"}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloModels.Client client = new RetiFloApi().withdrawClient(EXTERNAL_ID);
            Test.stopTest();

            // Then
            Assert.areEqual('withdrawn', client.status, 'The withdrawal\'s own answer reads withdrawn');
            Assert.areEqual('DELETE', mock.lastRequest().getMethod(), 'A withdrawal is a DELETE');
        }
    }

    @IsTest
    static void shouldPostVersionOnly_WhenSendingInvitation() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited')).install();

            // When
            Test.startTest();
            new RetiFloApi().sendInvitation(EXTERNAL_ID);
            Test.stopTest();

            // Then
            HttpRequest sent = mock.lastRequest();
            Assert.areEqual('POST', sent.getMethod(), 'An invitation is a POST');
            Assert.areEqual(
                RetiFloApi.BASE_ADDRESS + '/clients/' + EXTERNAL_ID + '/invitation',
                sent.getEndpoint(),
                'The invitation address'
            );
            Assert.areEqual('{"apiVersion":"1"}', sent.getBody(), 'The body carries the version and nothing else');
        }
    }

    @IsTest
    static void shouldPutIdByClientId_WhenAttachingExternalId() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'active')).install();

            // When
            Test.startTest();
            new RetiFloApi().attachExternalId(CLIENT_ID, EXTERNAL_ID);
            Test.stopTest();

            // Then
            HttpRequest sent = mock.lastRequest();
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(sent.getBody());
            Assert.areEqual('PUT', sent.getMethod(), 'An attach is a PUT');
            Assert.areEqual(
                RetiFloApi.BASE_ADDRESS + '/clients/by-id/' + CLIENT_ID + '/external-id',
                sent.getEndpoint(),
                'The attach address names RetiFlo\'s id'
            );
            Assert.areEqual(EXTERNAL_ID, body.get('externalId'), 'The CRM id is in the body');
        }
    }

    @IsTest
    static void shouldRejectBeforeCalling_WhenAttachingWithoutClientId() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When/Then
            Test.startTest();
            try {
                new RetiFloApi().attachExternalId(null, EXTERNAL_ID);
                Assert.fail('Expected IllegalArgumentException to be thrown');
            } catch (IllegalArgumentException e) {
                Assert.isTrue(e.getMessage().contains('client id'), 'The message should name the client id');
            }
            Test.stopTest();
            Assert.areEqual(0, mock.requests.size(), 'Nothing should be sent');
        }
    }

    @IsTest
    static void shouldRejectBeforeCalling_WhenExternalIdIsBlank() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloApiMock mock = new RetiFloApiMock().install();

            // When/Then
            Test.startTest();
            try {
                new RetiFloApi().getClient(' ');
                Assert.fail('Expected IllegalArgumentException to be thrown');
            } catch (IllegalArgumentException e) {
                Assert.isTrue(e.getMessage().contains('CRM\'s id'), 'The message should name the missing id');
            }
            Test.stopTest();
            Assert.areEqual(0, mock.requests.size(), 'Nothing should be sent');
        }
    }

    @IsTest
    static void shouldCarryCodeAndField_WhenRetiFloRefuses() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock()
                .answer(
                    422,
                    '{"apiVersion":"1","code":"partner_required","message":"hasPartner is true, so partner is required.","field":"/partner"}'
                )
                .install();

            // When
            Test.startTest();
            RetiFloProblemException problem = expectProblem('create');
            Test.stopTest();

            // Then
            Assert.areEqual(422, problem.httpStatus, 'The status should be carried');
            Assert.areEqual('partner_required', problem.code, 'The stable code should be carried');
            Assert.areEqual('/partner', problem.field, 'The field should be carried');
            Assert.isFalse(problem.isRetryable(), 'A validation refusal is not worth retrying unchanged');
        }
    }

    @IsTest
    static void shouldCarryNotFound_WhenClientIsUnknown() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(404, RetiFloApiMock.problemJson('client_not_found', 'No such client.')).install();

            // When
            Test.startTest();
            RetiFloProblemException problem = expectProblem('get');
            Test.stopTest();

            // Then
            Assert.areEqual('client_not_found', problem.code, 'The code should be carried');
            Assert.areEqual('No such client.', problem.getMessage(), 'RetiFlo\'s message should be the exception message');
        }
    }

    @IsTest
    static void shouldReadRetryAfterFromBody_WhenRateLimited() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock()
                .answer(429, '{"apiVersion":"1","code":"rate_limited","message":"Slow down.","retryAfterSeconds":17}')
                .install();

            // When
            Test.startTest();
            RetiFloProblemException problem = expectProblem('whoami');
            Test.stopTest();

            // Then
            Assert.areEqual(17, problem.retryAfterSeconds, 'The wait should come from the body');
            Assert.isTrue(problem.isRetryable(), 'A rate limit is worth retrying');
        }
    }

    @IsTest
    static void shouldReadRetryAfterFromHeader_WhenBodyHasNone() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock()
                .answer(429, RetiFloApiMock.problemJson('daily_create_limit_reached', 'Tomorrow.'), 'Retry-After', '3600')
                .install();

            // When
            Test.startTest();
            RetiFloProblemException problem = expectProblem('create');
            Test.stopTest();

            // Then
            Assert.areEqual(3600, problem.retryAfterSeconds, 'The wait should fall back to the header');
            Assert.areEqual('daily_create_limit_reached', problem.code, 'The code should be carried');
        }
    }

    @IsTest
    static void shouldReportHttpError_WhenErrorBodyIsNotAProblem() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(502, '<html><body>Bad gateway</body></html>').install();

            // When
            Test.startTest();
            RetiFloProblemException problem = expectProblem('whoami');
            Test.stopTest();

            // Then
            Assert.areEqual(RetiFloProblemException.CODE_HTTP_ERROR, problem.code, 'A non-Problem error has the generic code');
            Assert.areEqual(502, problem.httpStatus, 'The status should be carried');
            Assert.isTrue(problem.isRetryable(), 'A gateway error is worth retrying');
        }
    }

    @IsTest
    static void shouldReportUnreadable_WhenSuccessBodyIsNotJson() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().answer(200, 'not json').install();

            // When
            Test.startTest();
            RetiFloProblemException problem = expectProblem('whoami');
            Test.stopTest();

            // Then
            Assert.areEqual(RetiFloProblemException.CODE_UNREADABLE, problem.code, 'An unreadable success has its own code');
            Assert.areEqual(200, problem.httpStatus, 'The status should be carried');
        }
    }

    @IsTest
    static void shouldReportTransportError_WhenRetiFloCannotBeReached() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock().failToConnect().install();

            // When
            Test.startTest();
            RetiFloProblemException problem = expectProblem('whoami');
            Test.stopTest();

            // Then
            Assert.areEqual(RetiFloProblemException.CODE_TRANSPORT, problem.code, 'No answer is a transport error');
            Assert.areEqual(0, problem.httpStatus, 'There is no status without an answer');
            Assert.isTrue(problem.isRetryable(), 'A transport error is worth retrying');
            Assert.isNotNull(problem.getCause(), 'The original failure should be kept as the cause');
        }
    }

    @IsTest
    static void shouldLogSuccessAndRefusal_WhenCallsAreMade() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloApiMock()
                .answer(200, RetiFloApiMock.clientJson(EXTERNAL_ID, 'invited'))
                .answer(404, RetiFloApiMock.problemJson('client_not_found', 'No such client.'))
                .install();

            // When
            Test.startTest();
            new RetiFloApi().getClient(EXTERNAL_ID);
            expectProblem('get');
            RetiFloApiLogger.flush();
            Test.stopTest();

            // Then
            List<RetiFlo_Api_Log__c> logs = [
                SELECT Method__c, Path__c, Http_Status__c, Problem_Code__c, External_Id__c
                FROM RetiFlo_Api_Log__c
                ORDER BY Http_Status__c
            ];
            Assert.areEqual(2, logs.size(), 'Each call should leave one log entry');
            Assert.areEqual(200, logs[0].Http_Status__c, 'The success is logged with its status');
            Assert.isNull(logs[0].Problem_Code__c, 'A success has no problem code');
            Assert.areEqual('client_not_found', logs[1].Problem_Code__c, 'The refusal is logged with its code');
            Assert.areEqual('/clients/' + EXTERNAL_ID, logs[1].Path__c, 'The path is logged');
            Assert.areEqual(EXTERNAL_ID, logs[1].External_Id__c, 'The CRM id is logged');
        }
    }
}

/**
 * OutboundIntegrationAdapterTest
 *
 * Unit tests for OutboundIntegrationAdapter.
 * Uses an inline StubAdapter subclass and StubHttpMock to avoid live callouts.
 * Tests: success path, transient retry, permanent error, max-retry guard.
 * No SeeAllData.
 *
 * BRD ref: F-04 Integration Infrastructure
 */
@isTest
private class OutboundIntegrationAdapterTest {

    // ─── Stub HttpCalloutMock ─────────────────────────────────────────────────

    /**
     * StubHttpMock
     * Returns a fixed HTTP status code and body for every callout.
     */
    private class StubHttpMock implements HttpCalloutMock {
        private final Integer statusCode;
        private final String  body;

        StubHttpMock(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body       = body;
        }

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(statusCode);
            res.setBody(body);
            return res;
        }
    }

    // ─── Concrete stub adapter ────────────────────────────────────────────────

    /**
     * StubAdapter
     * Minimal concrete subclass of OutboundIntegrationAdapter used only in tests.
     * buildRequest returns a plain HTTP GET; parseResponse maps 2xx to success.
     */
    private class StubAdapter extends OutboundIntegrationAdapter {

        StubAdapter(IntegrationDTO.IntegrationRequest request) {
            this.queueableRequest = request;
        }

        protected override HttpRequest buildRequest(IntegrationDTO.IntegrationRequest request) {
            HttpRequest req = new HttpRequest();
            req.setEndpoint('https://stub.example.com/api');
            req.setMethod('GET');
            return req;
        }

        protected override IntegrationDTO.IntegrationResponse parseResponse(HttpResponse response) {
            IntegrationDTO.IntegrationResponse res = new IntegrationDTO.IntegrationResponse();
            res.statusCode = response.getStatusCode();
            res.body       = response.getBody();
            res.isSuccess  = (response.getStatusCode() >= 200 && response.getStatusCode() < 300);
            if (!res.isSuccess) {
                res.errorMessage = 'HTTP error: ' + response.getStatusCode();
            }
            return res;
        }
    }

    // ─── Helper: build a minimal request ─────────────────────────────────────

    private static IntegrationDTO.IntegrationRequest buildRequest() {
        IntegrationDTO.IntegrationRequest req = new IntegrationDTO.IntegrationRequest();
        req.system_x        = 'SAP';
        req.namedCredential = 'NC_SAP_UAT';
        req.endpoint        = '/test';
        req.method          = 'GET';
        req.correlationId   = 'TEST-CORR-ID-0000000000000000000';
        return req;
    }

    // ─── Test: success path ───────────────────────────────────────────────────

    /**
     * testSuccessPath
     * Given a 200 response, execute() returns IntegrationResponse.isSuccess=true
     * and writes a log record with Status='Success'.
     */
    @isTest
    static void testSuccessPath() {
        Test.setMock(HttpCalloutMock.class, new StubHttpMock(200, '{"status":"ok"}'));
        IntegrationDTO.IntegrationRequest req = buildRequest();

        Test.startTest();
        StubAdapter adapter = new StubAdapter(req);
        IntegrationDTO.IntegrationResponse response = adapter.execute(req);
        Test.stopTest();

        System.assertEquals(true, response.isSuccess,
                'Response must be success for HTTP 200');
        System.assertEquals(200, response.statusCode,
                'StatusCode must be 200');

        Integration_Log__c log = [
            SELECT Status__c FROM Integration_Log__c
            WHERE  CorrelationId__c = :req.correlationId
            LIMIT 1
        ];
        System.assertEquals('Success', log.Status__c,
                'Log Status must be Success for HTTP 200');
    }

    // ─── Test: transient retry path ───────────────────────────────────────────

    /**
     * testTransientRetryPath
     * Given a 503 response (transient), execute() throws TransientException
     * and writes a log record with Status='Retrying'.
     */
    @isTest
    static void testTransientRetryPath() {
        Test.setMock(HttpCalloutMock.class, new StubHttpMock(503, 'Service Unavailable'));
        IntegrationDTO.IntegrationRequest req = buildRequest();
        req.correlationId = 'TEST-TRANSIENT-000000000000000000';

        IntegrationException.TransientException caughtEx;

        Test.startTest();
        StubAdapter adapter = new StubAdapter(req);
        try {
            adapter.execute(req);
        } catch (IntegrationException.TransientException te) {
            caughtEx = te;
        }
        Test.stopTest();

        System.assertNotEquals(null, caughtEx,
                'A TransientException must be thrown for HTTP 503');

        Integration_Log__c log = [
            SELECT Status__c FROM Integration_Log__c
            WHERE  CorrelationId__c = :req.correlationId
            LIMIT 1
        ];
        System.assertEquals('Retrying', log.Status__c,
                'Log Status must be Retrying for a transient HTTP error');
    }

    // ─── Test: permanent error path ───────────────────────────────────────────

    /**
     * testPermanentErrorPath
     * Given a 400 response (permanent), execute() throws PermanentException
     * and writes a log record with Status='Error'.
     */
    @isTest
    static void testPermanentErrorPath() {
        Test.setMock(HttpCalloutMock.class, new StubHttpMock(400, 'Bad Request'));
        IntegrationDTO.IntegrationRequest req = buildRequest();
        req.correlationId = 'TEST-PERMANENT-00000000000000000';

        IntegrationException.PermanentException caughtEx;

        Test.startTest();
        StubAdapter adapter = new StubAdapter(req);
        try {
            adapter.execute(req);
        } catch (IntegrationException.PermanentException pe) {
            caughtEx = pe;
        }
        Test.stopTest();

        System.assertNotEquals(null, caughtEx,
                'A PermanentException must be thrown for HTTP 400');

        Integration_Log__c log = [
            SELECT Status__c FROM Integration_Log__c
            WHERE  CorrelationId__c = :req.correlationId
            LIMIT 1
        ];
        System.assertEquals('Error', log.Status__c,
                'Log Status must be Error for a permanent HTTP error');
    }

    // ─── Test: max retry guard ────────────────────────────────────────────────

    /**
     * testMaxRetryNotReenqueued
     * When attemptNumber equals MAX_ATTEMPTS (3), scheduleRetry must not
     * enqueue another job.  We verify by inspecting AsyncApexJob count before
     * and after — no additional job should appear.
     */
    @isTest
    static void testMaxRetryNotReenqueued() {
        IntegrationDTO.IntegrationRequest req = buildRequest();
        req.correlationId  = 'TEST-MAX-RETRY-000000000000000000';
        req.attemptNumber  = 3; // already at max

        // Insert a dummy log record so updateLogToRetrying has something to query
        IntegrationLogService.IntegrationLogEntry seedEntry =
                new IntegrationLogService.IntegrationLogEntry();
        seedEntry.direction     = 'Outbound';
        seedEntry.system_x      = 'SAP';
        seedEntry.correlationId = req.correlationId;
        seedEntry.status        = 'Retrying';
        IntegrationLogService.writeLog(seedEntry);

        Integer jobsBefore = [SELECT COUNT() FROM AsyncApexJob WHERE JobType = 'Queueable'];

        Test.startTest();
        StubAdapter adapter = new StubAdapter(req);
        // Call scheduleRetry directly via the public Queueable execute path
        // passing attempt = 3 so the guard kicks in
        adapter.scheduleRetry(req, 3);
        Test.stopTest();

        Integer jobsAfter = [SELECT COUNT() FROM AsyncApexJob WHERE JobType = 'Queueable'];
        System.assertEquals(jobsBefore, jobsAfter,
                'No additional Queueable job must be enqueued when attemptNumber = MAX_ATTEMPTS');
    }
}
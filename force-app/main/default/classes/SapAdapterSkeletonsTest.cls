/**
 * SapAdapterSkeletonsTest
 * -----------------------------------------------------------------
 * SKELETON ONLY — combined unit test class covering the five SAP adapter
 * skeletons (Customer, Product, Order, Invoice, Sample) against the
 * F-04 OutboundIntegrationAdapter contract.
 *
 * Scope:
 *   - One happy-path test per adapter, asserting that the F-04 lifecycle
 *     (buildRequest → HTTP send → parseResponse → success log) wires
 *     through cleanly when a 200 response is mocked.
 *   - One transient-path test (503) on SapCustomerAdapter to confirm the
 *     F-04 classifyError → TransientException branch is exercised by the
 *     skeleton without modification.
 *
 * Pattern: mirrors OutboundIntegrationAdapterTest. Uses the reusable
 * SapHttpMock rather than an inline mock so future per-adapter test
 * classes can share the same mock.
 *
 * Split rationale: per OQ-S0-ITI-02-007 a combined test class is the
 * pragmatic skeleton-level choice; each adapter will be re-split into
 * its own dedicated test class once real per-domain logic arrives.
 */
@isTest
private class SapAdapterSkeletonsTest {

    // ─── Helpers ──────────────────────────────────────────────────────────────

    private static IntegrationDTO.IntegrationRequest buildRequest(String correlationId) {
        IntegrationDTO.IntegrationRequest req = new IntegrationDTO.IntegrationRequest();
        req.system_x        = 'SAP';
        req.namedCredential = 'NC_SAP_Dev';
        req.endpoint        = '/skeleton/probe';
        req.method          = 'GET';
        req.correlationId   = correlationId;
        return req;
    }

    // ─── Success path: SapCustomerAdapter ─────────────────────────────────────

    @isTest
    static void testSapCustomerAdapterSuccess() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(200, '{}'));
        IntegrationDTO.IntegrationRequest req = buildRequest('test-customer-skeleton-001');

        Test.startTest();
        SapCustomerAdapter adapter = new SapCustomerAdapter();
        IntegrationDTO.IntegrationResponse response = adapter.execute(req);
        Test.stopTest();

        System.assertEquals(true, response.isSuccess,
                'SapCustomerAdapter must report isSuccess=true for HTTP 200');
        System.assertEquals(200, response.statusCode,
                'SapCustomerAdapter must surface HTTP 200 in IntegrationResponse.statusCode');
        System.assertEquals(null, response.errorMessage,
                'SapCustomerAdapter must not populate errorMessage on success');
    }

    // ─── Success path: SapProductAdapter ──────────────────────────────────────

    @isTest
    static void testSapProductAdapterSuccess() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(200, '{}'));
        IntegrationDTO.IntegrationRequest req = buildRequest('test-product-skeleton-001');

        Test.startTest();
        SapProductAdapter adapter = new SapProductAdapter();
        IntegrationDTO.IntegrationResponse response = adapter.execute(req);
        Test.stopTest();

        System.assertEquals(true, response.isSuccess,
                'SapProductAdapter must report isSuccess=true for HTTP 200');
        System.assertEquals(200, response.statusCode,
                'SapProductAdapter must surface HTTP 200 in IntegrationResponse.statusCode');
        System.assertEquals(null, response.errorMessage,
                'SapProductAdapter must not populate errorMessage on success');
    }

    // ─── Success path: SapOrderAdapter ────────────────────────────────────────

    @isTest
    static void testSapOrderAdapterSuccess() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(200, '{}'));
        IntegrationDTO.IntegrationRequest req = buildRequest('test-order-skeleton-001');

        Test.startTest();
        SapOrderAdapter adapter = new SapOrderAdapter();
        IntegrationDTO.IntegrationResponse response = adapter.execute(req);
        Test.stopTest();

        System.assertEquals(true, response.isSuccess,
                'SapOrderAdapter must report isSuccess=true for HTTP 200');
        System.assertEquals(200, response.statusCode,
                'SapOrderAdapter must surface HTTP 200 in IntegrationResponse.statusCode');
        System.assertEquals(null, response.errorMessage,
                'SapOrderAdapter must not populate errorMessage on success');
    }

    // ─── Success path: SapInvoiceAdapter ──────────────────────────────────────

    @isTest
    static void testSapInvoiceAdapterSuccess() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(200, '{}'));
        IntegrationDTO.IntegrationRequest req = buildRequest('test-invoice-skeleton-001');

        Test.startTest();
        SapInvoiceAdapter adapter = new SapInvoiceAdapter();
        IntegrationDTO.IntegrationResponse response = adapter.execute(req);
        Test.stopTest();

        System.assertEquals(true, response.isSuccess,
                'SapInvoiceAdapter must report isSuccess=true for HTTP 200');
        System.assertEquals(200, response.statusCode,
                'SapInvoiceAdapter must surface HTTP 200 in IntegrationResponse.statusCode');
        System.assertEquals(null, response.errorMessage,
                'SapInvoiceAdapter must not populate errorMessage on success');
    }

    // ─── Success path: SapSampleAdapter ───────────────────────────────────────

    @isTest
    static void testSapSampleAdapterSuccess() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(200, '{}'));
        IntegrationDTO.IntegrationRequest req = buildRequest('test-sample-skeleton-001');

        Test.startTest();
        SapSampleAdapter adapter = new SapSampleAdapter();
        IntegrationDTO.IntegrationResponse response = adapter.execute(req);
        Test.stopTest();

        System.assertEquals(true, response.isSuccess,
                'SapSampleAdapter must report isSuccess=true for HTTP 200');
        System.assertEquals(200, response.statusCode,
                'SapSampleAdapter must surface HTTP 200 in IntegrationResponse.statusCode');
        System.assertEquals(null, response.errorMessage,
                'SapSampleAdapter must not populate errorMessage on success');
    }

    // ─── Transient path: SapCustomerAdapter 503 ───────────────────────────────

    @isTest
    static void testSapCustomerAdapterTransientPath() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(503, 'Service Unavailable'));
        IntegrationDTO.IntegrationRequest req = buildRequest('test-customer-transient-001');

        IntegrationException.TransientException caughtEx;

        Test.startTest();
        SapCustomerAdapter adapter = new SapCustomerAdapter();
        try {
            adapter.execute(req);
            System.assert(false,
                    'Expected TransientException to be thrown for HTTP 503 but execute() returned normally');
        } catch (IntegrationException.TransientException te) {
            caughtEx = te;
        }
        Test.stopTest();

        System.assertNotEquals(null, caughtEx,
                'SapCustomerAdapter must propagate a TransientException for HTTP 503');
    }
}
/**
 * SapProductAdapter
 * -----------------------------------------------------------------
 * SKELETON ONLY — extends F-04 OutboundIntegrationAdapter for the
 * SAP Product master integration domain.
 *
 * What this skeleton does:
 *   - Conforms to the F-04 OutboundIntegrationAdapter contract so the
 *     base-class lifecycle (correlation ID, log, retry, classify) wires
 *     up cleanly without modification.
 *   - buildRequest() returns a syntactically valid HttpRequest using
 *     the IntegrationRequest.namedCredential supplied by the caller.
 *     No SAP entity path is hard-coded here.
 *   - parseResponse() is a pass-through that copies statusCode and body
 *     from HttpResponse into IntegrationResponse and sets isSuccess
 *     based on the 2xx status range. No SAP field deserialization.
 *
 * What this skeleton deliberately does NOT do (deferred — see OQ-S0-ITI-02-002):
 *   - Resolve the SAP Product master OData service path.
 *   - Build a typed SapProductDTO from the response body.
 *   - Apply field-level mapping to a Salesforce Product2 / PricebookEntry.
 *   - Choose between create / update / upsert semantics.
 *   - Implement idempotency beyond the base correlation ID.
 *
 * Test coverage: SapAdapterSkeletonsTest exercises the success path
 * via SapHttpMock to confirm the skeleton wires through F-04 cleanly.
 */
public inherited sharing class SapProductAdapter extends OutboundIntegrationAdapter {

    public SapProductAdapter() {
        // Default no-arg constructor; base class has no explicit constructor
        // so no super() call is required.
    }

    protected override HttpRequest buildRequest(IntegrationDTO.IntegrationRequest request) {
        HttpRequest req = new HttpRequest();
        // Caller supplies namedCredential and endpoint; skeleton invents nothing.
        String endpointPath = String.isBlank(request.endpoint) ? '/' : request.endpoint;
        req.setEndpoint('callout:' + request.namedCredential + endpointPath);
        req.setMethod(String.isBlank(request.method) ? 'GET' : request.method);
        if (String.isNotBlank(request.body)) {
            req.setBody(request.body);
        }
        if (request.headers != null) {
            for (String headerName : request.headers.keySet()) {
                req.setHeader(headerName, request.headers.get(headerName));
            }
        }
        return req;
    }

    protected override IntegrationDTO.IntegrationResponse parseResponse(HttpResponse response) {
        IntegrationDTO.IntegrationResponse res = new IntegrationDTO.IntegrationResponse();
        res.statusCode = response.getStatusCode();
        res.body = response.getBody();
        res.isSuccess = (response.getStatusCode() >= 200 && response.getStatusCode() < 300);
        if (!res.isSuccess) {
            res.errorMessage = 'HTTP ' + response.getStatusCode();
        }
        return res;
    }
}
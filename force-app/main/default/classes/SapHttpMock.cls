/**
 * SapHttpMock
 * -----------------------------------------------------------------
 * SKELETON ONLY — reusable HttpCalloutMock for the SAP adapter skeleton
 * test suite. Mirrors the F-04 OutboundIntegrationAdapterTest.StubHttpMock
 * pattern but is `@isTest` and `public` so it can be shared across all
 * SAP test classes (current and future).
 */
@isTest
public class SapHttpMock implements HttpCalloutMock {
    private final Integer statusCode;
    private final String body;

    public SapHttpMock(Integer statusCode, String body) {
        this.statusCode = statusCode;
        this.body = body;
    }

    public HttpResponse respond(HttpRequest req) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(statusCode);
        res.setBody(body);
        return res;
    }
}
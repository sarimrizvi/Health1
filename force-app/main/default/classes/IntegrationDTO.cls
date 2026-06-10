/**
 * IntegrationDTO
 *
 * Top-level holder for the integration request and response data transfer objects.
 * Kept in a separate class because Apex interfaces cannot contain inner classes;
 * having them here allows both the IntegrationAdapter interface and concrete adapter
 * classes to reference the same types without duplication.
 *
 * BRD ref: F-04 Integration Infrastructure
 */
public with sharing class IntegrationDTO {

    /**
     * IntegrationRequest
     *
     * Describes a single outbound (or inbound) integration call.
     * Populated by the caller before passing to an IntegrationAdapter.
     */
    public class IntegrationRequest {
        /** UUID v4 used to correlate log records and trace across systems. */
        public String correlationId { get; set; }

        /**
         * Logical system name (e.g. SAP, SuccessFactor, NHS).
         * Named system_x to avoid collision with the Apex reserved word 'system'.
         */
        public String system_x { get; set; }

        /** Developer name of the Named Credential to use for authentication. */
        public String namedCredential { get; set; }

        /** Relative or absolute endpoint path appended to the Named Credential base URL. */
        public String endpoint { get; set; }

        /** HTTP method: GET, POST, PUT, PATCH, DELETE. */
        public String method { get; set; }

        /** Raw request body (JSON, XML, etc.). Nullable for GET requests. */
        public String body { get; set; }

        /** Additional HTTP headers to include in the request. */
        public Map<String, String> headers { get; set; }

        /** Current attempt number, starting at 1. Incremented on each retry. */
        public Integer attemptNumber { get; set; }

        /** No-arg constructor so callers can use object initialiser syntax. */
        public IntegrationRequest() {
            this.headers = new Map<String, String>();
            this.attemptNumber = 1;
        }
    }

    /**
     * IntegrationResponse
     *
     * Encapsulates the result of an integration call returned by an IntegrationAdapter.
     */
    public class IntegrationResponse {
        /** HTTP status code returned by the remote system. */
        public Integer statusCode { get; set; }

        /** Raw response body as a String. */
        public String body { get; set; }

        /** True when the call completed without error; false otherwise. */
        public Boolean isSuccess { get; set; }

        /** Human-readable error description populated on failure; null on success. */
        public String errorMessage { get; set; }

        /** No-arg constructor. */
        public IntegrationResponse() {
            this.isSuccess = false;
        }
    }
}
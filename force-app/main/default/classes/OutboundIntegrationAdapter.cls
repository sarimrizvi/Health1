/**
 * OutboundIntegrationAdapter
 *
 * Abstract base class for all outbound HTTP integration adapters.
 * Orchestrates the full call lifecycle:
 *   1. Generate / inherit correlation ID
 *   2. Build the HttpRequest via the abstract buildRequest hook
 *   3. Execute the HTTP callout
 *   4. Write an Integration_Log__c via IntegrationLogService
 *   5. Parse the response via the abstract parseResponse hook
 *   6. Classify errors and throw the appropriate IntegrationException subtype
 *
 * Retry strategy (Queueable):
 *   - Transient failures are re-enqueued (max 3 total attempts).
 *   - Each re-enqueue increments attemptNumber and sets log Status__c = 'Retrying'.
 *   - Permanent failures throw PermanentException immediately with no re-enqueue.
 *
 * Concrete subclasses must implement:
 *   - buildRequest(IntegrationDTO.IntegrationRequest) : HttpRequest
 *   - parseResponse(HttpResponse)                     : IntegrationDTO.IntegrationResponse
 *
 * BRD ref: F-04 Integration Infrastructure
 */
public abstract inherited sharing class OutboundIntegrationAdapter
        implements IntegrationAdapter, Queueable, Database.AllowsCallouts {

    /** Maximum number of total attempts (initial + retries). */
    @TestVisible
    private static final Integer MAX_ATTEMPTS = 3;

    /**
     * The request that will be processed when this instance runs as a Queueable.
     * Set by the concrete subclass or by scheduleRetry before enqueue.
     */
    protected IntegrationDTO.IntegrationRequest queueableRequest;

    // ─── Abstract hooks ───────────────────────────────────────────────────────

    /**
     * Construct the platform HttpRequest from the integration request DTO.
     * Implementations must set the endpoint, method, headers, and body.
     *
     * @param request  The integration request DTO.
     * @return         A configured HttpRequest ready to send.
     */
    protected abstract HttpRequest buildRequest(IntegrationDTO.IntegrationRequest request);

    /**
     * Parse the raw HttpResponse into an IntegrationResponse DTO.
     * Called only when no exception was thrown during the HTTP send.
     *
     * @param response  The platform HttpResponse.
     * @return          Populated IntegrationDTO.IntegrationResponse.
     */
    protected abstract IntegrationDTO.IntegrationResponse parseResponse(HttpResponse response);

    // ─── IntegrationAdapter implementation ────────────────────────────────────

    /**
     * Execute a single outbound call synchronously.
     * Orchestrates correlation ID generation, HTTP send, logging, parsing,
     * and exception classification.
     *
     * @param request  Fully-populated IntegrationDTO.IntegrationRequest.
     * @return         IntegrationDTO.IntegrationResponse on success.
     * @throws IntegrationException.TransientException  for retryable failures.
     * @throws IntegrationException.PermanentException  for definitive failures.
     */
    public IntegrationDTO.IntegrationResponse execute(IntegrationDTO.IntegrationRequest request) {

        // 1. Ensure a correlation ID exists
        if (String.isBlank(request.correlationId)) {
            request.correlationId = generateCorrelationId();
        }

        IntegrationDTO.IntegrationResponse integrationResponse;
        Integer httpStatusCode = null;
        String  responseBody   = null;
        String  logStatus      = 'Pending';
        String  errorDetail    = null;

        try {
            // 2. Build the platform HttpRequest
            HttpRequest httpRequest = buildRequest(request);

            // 3. Execute the callout
            Http http = new Http();
            HttpResponse httpResponse = http.send(httpRequest);

            httpStatusCode = httpResponse.getStatusCode();
            responseBody   = httpResponse.getBody();

            // 4. Parse into integration response DTO
            integrationResponse = parseResponse(httpResponse);

            if (integrationResponse.isSuccess) {
                logStatus = 'Success';
            } else {
                // Non-2xx but parseResponse did not throw — treat as error
                IntegrationException ex = classifyError(httpStatusCode, responseBody);
                logStatus   = (ex instanceof IntegrationException.TransientException) ? 'Retrying' : 'Error';
                errorDetail = ex.getMessage();
                writeLogEntry(request, responseBody, logStatus, errorDetail);
                throw ex;
            }

        } catch (IntegrationException ie) {
            // Already logged above; rethrow
            throw ie;
        } catch (Exception e) {
            // Network / callout exception — treat as transient
            logStatus   = 'Retrying';
            errorDetail = e.getMessage();
            writeLogEntry(request, responseBody, logStatus, errorDetail);
            throw new IntegrationException.TransientException(
                'Network error during callout: ' + e.getMessage(), e
            );
        }

        // 5. Write success log
        writeLogEntry(request, responseBody, logStatus, errorDetail);
        return integrationResponse;
    }

    // ─── Queueable implementation ─────────────────────────────────────────────

    /**
     * Queueable entry point. Delegates to execute(request) using the stored
     * queueableRequest. Handles retry logic for TransientException.
     *
     * @param ctx  The QueueableContext supplied by the platform.
     */
    public void execute(QueueableContext ctx) {
        if (queueableRequest == null) {
            return; // defensive: nothing to process
        }

        try {
            execute(queueableRequest);
        } catch (IntegrationException.TransientException te) {
            scheduleRetry(queueableRequest, queueableRequest.attemptNumber);
        }
        // PermanentException propagates uncaught — the platform will surface it.
    }

    // ─── Retry helper ─────────────────────────────────────────────────────────

    /**
     * Re-enqueue this adapter with an incremented attempt number.
     * Does nothing if MAX_ATTEMPTS has been reached.
     * Updates the most recent Pending/Retrying log record to Status='Retrying'
     * before enqueuing so the audit trail reflects the retry decision.
     *
     * @param request  The original request (will have attemptNumber incremented).
     * @param attempt  The attempt number that just failed.
     */
    @TestVisible
    protected void scheduleRetry(IntegrationDTO.IntegrationRequest request, Integer attempt) {
        if (attempt >= MAX_ATTEMPTS) {
            // Max attempts exhausted — do not re-enqueue
            return;
        }

        // Increment attempt counter on the stored request
        request.attemptNumber = attempt + 1;
        queueableRequest = request;

        // Update the most recent log record for this correlation ID to 'Retrying'
        updateLogToRetrying(request.correlationId);

        // Re-enqueue self
        System.enqueueJob(this);
    }

    // ─── Private helpers ──────────────────────────────────────────────────────

    /**
     * Classify an HTTP status code into a transient or permanent exception.
     * Transient: 5xx, 408, 429, or 0 (network/connection failure).
     * Permanent: all other 4xx.
     *
     * @param statusCode  HTTP status code.
     * @param body        Raw response body for inclusion in the message.
     * @return            The appropriate IntegrationException subtype instance.
     */
    private IntegrationException classifyError(Integer statusCode, String body) {
        String msg = 'HTTP ' + statusCode + ': ' + body;
        if (statusCode == null
                || statusCode == 0
                || statusCode == 408
                || statusCode == 429
                || statusCode >= 500) {
            return new IntegrationException.TransientException(msg);
        }
        return new IntegrationException.PermanentException(msg);
    }

    /**
     * Write a single integration log entry via IntegrationLogService.
     *
     * @param request       The current integration request.
     * @param responseBody  The raw HTTP response body (may be null).
     * @param status        Log status value: Pending / Success / Error / Retrying.
     * @param errorMessage  Error detail (may be null).
     */
    private void writeLogEntry(
            IntegrationDTO.IntegrationRequest request,
            String responseBody,
            String status,
            String errorMessage) {

        IntegrationLogService.IntegrationLogEntry entry =
                new IntegrationLogService.IntegrationLogEntry();
        entry.direction       = 'Outbound';
        entry.system_x        = request.system_x;
        entry.correlationId   = request.correlationId;
        entry.requestPayload  = request.body;
        entry.responsePayload = responseBody;
        entry.status          = status;
        entry.errorMessage    = errorMessage;

        IntegrationLogService.writeLog(entry);
    }

    /**
     * Update any Pending or Retrying log records for the given correlationId
     * to Status__c = 'Retrying'.  Uses a safe query limited to 1 record.
     *
     * @param correlationId  The correlation ID to match.
     */
    private void updateLogToRetrying(String correlationId) {
        List<Integration_Log__c> logs = [
            SELECT Id, Status__c
            FROM   Integration_Log__c
            WHERE  CorrelationId__c = :correlationId
            AND    Status__c IN ('Pending', 'Retrying')
            ORDER BY Timestamp__c DESC
            LIMIT 1
        ];
        if (!logs.isEmpty()) {
            logs[0].Status__c = 'Retrying';
            update logs;
        }
    }

    /**
     * Generate a UUID v4 correlation ID using Crypto.getRandomInteger.
     * Format: xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx
     *
     * @return  A 36-character UUID string.
     */
    private String generateCorrelationId() {
        Blob randomBytes = Crypto.generateAesKey(128);
        String hex = EncodingUtil.convertToHex(randomBytes);
        // Force version 4 and variant bits
        String uuid = hex.substring(0, 8) + '-'
                    + hex.substring(8, 12) + '-'
                    + '4' + hex.substring(13, 16) + '-'
                    + hex.substring(16, 20) + '-'
                    + hex.substring(20, 32);
        return uuid;
    }
}
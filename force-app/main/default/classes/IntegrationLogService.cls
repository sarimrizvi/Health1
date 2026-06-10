/**
 * IntegrationLogService
 *
 * Service layer for writing Integration_Log__c records.
 * This is the ONLY class permitted to insert Integration_Log__c records;
 * all other classes must call this service.
 *
 * Design decisions:
 *   - with sharing: log records are admin-visible; field-level security
 *     is enforced by the sharing model (Private on the object).
 *   - FLS not checked via Security.stripInaccessible: Integration_Log__c
 *     is Private (record-level access enforced) and admin/integration audit-only.
 *     Callers MUST be Org admin or the integration service account; this is a
 *     conscious design decision recorded in the F-04 review.
 *   - writeLogs performs a single bulk DML for the entire list.
 *   - Timestamp__c is always set at the service layer, never by callers.
 *   - Status__c defaults to 'Pending' when not supplied by the caller.
 *
 * BRD ref: F-04 Integration Infrastructure
 */
public with sharing class IntegrationLogService {

    // ─── Inner DTO ────────────────────────────────────────────────────────────

    /**
     * IntegrationLogEntry
     *
     * Lightweight value object passed to writeLog / writeLogs.
     * Uses public properties with no-arg constructor so callers
     * can use object-initialiser style.
     */
    public class IntegrationLogEntry {
        /** 'Inbound' or 'Outbound'. */
        public String direction { get; set; }
        /** Logical system name (SAP, SuccessFactor, NHS, etc.). */
        public String system_x { get; set; }
        /** UUID v4 correlation identifier (max 36 chars). */
        public String correlationId { get; set; }
        /** Salesforce record Id related to the event (optional, 18 chars). */
        public String recordId { get; set; }
        /** Raw request payload (optional). */
        public String requestPayload { get; set; }
        /** Raw response payload (optional). */
        public String responsePayload { get; set; }
        /** Pending / Success / Error / Retrying. Defaults to 'Pending' if null. */
        public String status { get; set; }
        /** Human-readable error detail (optional). */
        public String errorMessage { get; set; }
    }

    // ─── Public API ───────────────────────────────────────────────────────────

    /**
     * Write a single log entry.
     *
     * @param entry  Populated IntegrationLogEntry.
     * @return       The inserted Integration_Log__c SObject with Id populated.
     */
    public static Integration_Log__c writeLog(IntegrationLogEntry entry) {
        List<Integration_Log__c> results = writeLogs(new List<IntegrationLogEntry>{ entry });
        return results.isEmpty() ? null : results[0];
    }

    /**
     * Write multiple log entries in a single DML statement.
     * Null-safe: returns an empty list when entries is null or empty.
     *
     * @param entries  List of IntegrationLogEntry to persist.
     * @return         List of inserted Integration_Log__c SObjects with Ids.
     */
    public static List<Integration_Log__c> writeLogs(List<IntegrationLogEntry> entries) {
        if (entries == null || entries.isEmpty()) {
            return new List<Integration_Log__c>();
        }

        List<Integration_Log__c> records = new List<Integration_Log__c>();
        DateTime now = System.now();

        for (IntegrationLogEntry entry : entries) {
            Integration_Log__c log = new Integration_Log__c();
            log.Direction__c       = entry.direction;
            log.System__c          = entry.system_x;
            log.CorrelationId__c   = entry.correlationId;
            log.RecordId__c        = entry.recordId;
            log.RequestPayload__c  = entry.requestPayload;
            log.ResponsePayload__c = entry.responsePayload;
            log.Status__c          = String.isBlank(entry.status) ? 'Pending' : entry.status;
            log.ErrorMessage__c    = entry.errorMessage;
            log.Timestamp__c       = now;
            records.add(log);
        }

        insert records; // single DML for entire list — bulkified
        return records;
    }
}
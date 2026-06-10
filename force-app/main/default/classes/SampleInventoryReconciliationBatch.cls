/**
 * SampleInventoryReconciliationBatch
 *
 * Scheduled health-check over `Rep_Sample_Inventory__c`. Logs any row with a
 * negative `Balance__c` to `Integration_Log__c` so the sampling team can
 * investigate. Introduced by slice S2-SRA-02.
 *
 * Admin handover: schedule weekly via anonymous Apex:
 *   System.schedule('Sample Inventory Reconciliation — Weekly',
 *                   '0 0 3 ? * MON', new SampleInventoryReconciliationBatch());
 *
 * A full SAP ↔ SFDC balance reconciliation callout is deferred to S2-SRA-04
 * once the SAP contract lands (BR-S1-T2). This batch is the Phase 1
 * integrity-check placeholder.
 */
public with sharing class SampleInventoryReconciliationBatch
    implements Database.Batchable<SObject>, Schedulable {

    private static final String SYSTEM_LABEL = 'SampleInventoryService';

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Rep__c, Product__c, Balance__c
            FROM Rep_Sample_Inventory__c
            WHERE Balance__c < 0
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Rep_Sample_Inventory__c> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        List<Integration_Log__c> logs = new List<Integration_Log__c>();
        for (Rep_Sample_Inventory__c r : scope) {
            logs.add(new Integration_Log__c(
                System__c       = SYSTEM_LABEL,
                // Direction__c is restricted to Inbound/Outbound. Recon is an
                // internal audit, so we tag it Outbound (we are writing TO the
                // log, conceptually an outbound event from the service).
                Direction__c    = 'Outbound',
                // Status__c picklist is Pending/Success/Error/Retrying — no
                // "Warning" value. A negative-balance row is an integrity
                // anomaly that needs sampling-team action, so "Error" fits.
                Status__c       = 'Error',
                RecordId__c     = r.Id,
                CorrelationId__c = 'negative-balance-' + r.Id,
                ErrorMessage__c = 'Rep_Sample_Inventory__c ' + r.Id
                                + ' has negative Balance__c=' + r.Balance__c
                                + ' (rep=' + r.Rep__c + ', product=' + r.Product__c + ')',
                Timestamp__c    = System.now()
            ));
        }
        if (!logs.isEmpty()) {
            insert logs;
        }
    }

    public void finish(Database.BatchableContext bc) {
        // No finalisation work in Phase 1. S2-SRA-04 will add a SAP
        // reconciliation step here once the integration gate clears.
    }

    /**
     * Schedulable entry point. Enqueues the batch with a conservative
     * scope size; the expected nightly volume is low (only negative
     * rows are scanned).
     */
    public void execute(SchedulableContext sc) {
        Database.executeBatch(new SampleInventoryReconciliationBatch(), 200);
    }
}
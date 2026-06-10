/**
 * SampleRequestTriggerHandler
 *
 * Trigger handler for Sample_Request__c. Wires inventory ledger movement
 * via SampleInventoryService on the Pending-for-Dispatch -> In-Transit
 * status transition. This is the slice the original S2-SRA-01 skeleton
 * left as a TODO; QA review 2026-04-29 flagged the runtime as dead.
 *
 * Scope:
 *   - Recursion guard via {@link TriggerContext} keyed `Sample_Request__c.<phase>`.
 *   - AFTER_UPDATE: when Status__c moves Pending-for-Dispatch -> In-Transit,
 *     query Sample_Item__c children and credit each (rep, product, qty) tuple
 *     into Rep_Sample_Inventory__c via SampleInventoryService.creditOnDispatch.
 *
 * Sharing: `with sharing` so caller's record visibility is honoured.
 */
public with sharing class SampleRequestTriggerHandler {

    private static final String STATUS_PENDING_DISPATCH = 'Pending for Dispatch';
    private static final String STATUS_IN_TRANSIT       = 'In Transit';

    public void run() {
        String key = 'Sample_Request__c.' + String.valueOf(Trigger.operationType);
        if (TriggerContext.hasExecuted(key)) {
            return;
        }
        TriggerContext.setExecuted(key);

        switch on Trigger.operationType {
            when AFTER_UPDATE {
                handleAfterUpdate(
                    (List<Sample_Request__c>) Trigger.new,
                    (Map<Id, Sample_Request__c>) Trigger.oldMap
                );
            }
            when else {
                // Other phases not subscribed by SampleRequestTrigger.
            }
        }
    }

    /**
     * Detects the Pending-for-Dispatch -> In-Transit transition and emits
     * inventory deltas for the Sample_Request's line items. Bulk-safe.
     */
    private void handleAfterUpdate(List<Sample_Request__c> newList, Map<Id, Sample_Request__c> oldMap) {
        if (newList == null || oldMap == null) {
            return;
        }
        Set<Id> dispatchedIds = new Set<Id>();
        for (Sample_Request__c sr : newList) {
            Sample_Request__c prior = oldMap.get(sr.Id);
            if (prior == null) {
                continue;
            }
            if (prior.Status__c == STATUS_PENDING_DISPATCH && sr.Status__c == STATUS_IN_TRANSIT) {
                dispatchedIds.add(sr.Id);
            }
        }
        if (dispatchedIds.isEmpty()) {
            return;
        }

        // The rep credited is the User who raised the request — Request_Raised_By__c.
        // If the field is null, fall back to OwnerId (record owner is typically the rep).
        Map<Id, Sample_Request__c> requestById = new Map<Id, Sample_Request__c>(
            [SELECT Id, OwnerId, Request_Raised_By__c FROM Sample_Request__c WHERE Id IN :dispatchedIds]
        );

        List<SampleInventoryService.InventoryDelta> deltas =
            new List<SampleInventoryService.InventoryDelta>();
        for (Sample_Item__c item : [
            SELECT Id, Sample_Request__c, Product__c, Requested_Quantity__c
            FROM Sample_Item__c
            WHERE Sample_Request__c IN :dispatchedIds
              AND Product__c != null
              AND Requested_Quantity__c != null
              AND Requested_Quantity__c > 0
        ]) {
            Sample_Request__c parent = requestById.get(item.Sample_Request__c);
            if (parent == null) {
                continue;
            }
            Id repId = parent.Request_Raised_By__c != null ? parent.Request_Raised_By__c : parent.OwnerId;
            if (repId == null) {
                continue;
            }
            deltas.add(new SampleInventoryService.InventoryDelta(
                repId,
                item.Product__c,
                Integer.valueOf(item.Requested_Quantity__c)
            ));
        }
        if (!deltas.isEmpty()) {
            SampleInventoryService.creditOnDispatch(deltas);
        }
    }
}
/**
 * OrderSubmitBatch
 *
 * Scheduled bulk push of Approved Orders to SAP. Introduced by slice
 * S2-POM-03b. `Database.AllowsCallouts` so each execute chunk can call
 * out to SAP via {@link OrderService.submitToSap}.
 *
 * Policy:
 *   - scope = Orders where Order_Status__c = 'Approved' AND
 *     SAP_Order_Reference__c = null (hasn't been pushed yet).
 *   - BATCH_SIZE is deliberately small (25) because each row = one
 *     synchronous HTTP callout; governor limits cap at 100 callouts
 *     per transaction.
 *   - All DML is deferred to a single post-loop `update` so no callout
 *     ever follows uncommitted DML (Apex forbids it).
 *   - Rows that fail the callout retain `Order_Status__c = Approved` so
 *     the next scheduled run picks them up. Error detail goes to the
 *     Integration_Log__c via the adapter's existing logging.
 *
 * Activation: deployed INACTIVE — no cron schedule is registered. Admin
 * registers the schedule post BR-S1-T2 gate via anonymous Apex:
 *
 *   System.schedule('Order Submit to SAP',
 *                   '0 0 * * * ?',  // hourly
 *                   new OrderSubmitBatch());
 *
 * S2-POM-03b.
 */
public with sharing class OrderSubmitBatch
    implements Database.Batchable<SObject>, Database.AllowsCallouts, Schedulable {

    @TestVisible
    private static final Integer BATCH_SIZE = 25;

    public void execute(SchedulableContext sc) {
        Database.executeBatch(this, BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, OrderNumber, AccountId, EffectiveDate, Status,
                   Customer_PO_Number__c, Bill_To_Account__c,
                   Bill_For_Account__c, Discount_Tier__c,
                   Order_Status__c, SAP_Order_Reference__c, TotalAmount
            FROM Order
            WHERE Order_Status__c = 'Approved'
              AND SAP_Order_Reference__c = null
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Order> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        // Phase 1 — all callouts, no DML on Order yet.
        List<Order> toUpdate = new List<Order>();
        for (Order o : scope) {
            OrderService.SubmitResult r = OrderService.submitToSap(o);
            if (r.success && String.isNotBlank(r.sapReference)) {
                toUpdate.add(new Order(
                    Id                    = o.Id,
                    SAP_Order_Reference__c = r.sapReference,
                    Order_Status__c       = 'Pushed to SAP'
                ));
            }
            // Failed rows are logged by the adapter and remain Approved +
            // null-ref so the next run retries. No DML here.
        }
        // Phase 2 — single bulk DML, after all callouts have returned.
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    public void finish(Database.BatchableContext bc) {
        // Future: email Finance a summary of pushed / failed orders.
    }
}
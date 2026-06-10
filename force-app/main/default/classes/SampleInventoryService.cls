/**
 * SampleInventoryService
 *
 * Manages per-rep sample stock on `Rep_Sample_Inventory__c`. Introduced by
 * slice S2-SRA-02 per BRD §10.1 stages 3-4:
 *   - Stage 3 (Dispatch)  → credit the rep's balance.
 *   - Stage 4 (Delivery)  → debit the rep's balance when sample is handed to
 *                           a doctor (via a Visit sample delivery).
 *
 * The service upserts inventory rows on demand (one row per Rep × Product
 * pair; uniqueness enforced by this service, not by a DB constraint because
 * Salesforce doesn't support declarative multi-column unique keys).
 *
 * Policy — BRD §10.1:
 *   - Dispatch credits never fail (an external SAP callback may push stock
 *     faster than the schema can keep up; we never reject the credit).
 *   - Delivery debits MUST NOT push a balance below zero. A single bad delta
 *     rejects the whole batch — partial debits would corrupt the ledger.
 *
 * Sharing: `with sharing`. OWD on `Rep_Sample_Inventory__c` is Private, so a
 * rep running this service only sees their own rows — a side-effect we rely
 * on in the bulk debit path to prevent "debit someone else's balance" mistakes.
 */
public with sharing class SampleInventoryService {

    /**
     * Rep + Product + Qty delta. The caller constructs a list of these and
     * calls `creditOnDispatch` or `debitOnDelivery`.
     */
    public class InventoryDelta {
        public Id repId;
        public Id productId;
        public Integer quantity;

        public InventoryDelta(Id repId, Id productId, Integer quantity) {
            this.repId = repId;
            this.productId = productId;
            this.quantity = quantity;
        }
    }

    /**
     * Credits every delta into the rep's balance. Creates the inventory row
     * if missing; increments Balance__c otherwise. Zero / null qty is a no-op
     * for that delta. Null/empty input is a no-op overall.
     */
    public static void creditOnDispatch(List<InventoryDelta> deltas) {
        applyDeltas(deltas, /* isCredit */ true);
    }

    /**
     * Debits every delta from the rep's balance. Throws `SampleInventoryException`
     * with a readable message if any single delta would drop the balance below
     * zero — the DML is NOT partially applied. All-or-nothing to protect the
     * ledger integrity.
     */
    public static void debitOnDelivery(List<InventoryDelta> deltas) {
        applyDeltas(deltas, /* isCredit */ false);
    }

    /** Raised when a debit would push a rep's balance below zero. */
    public class SampleInventoryException extends Exception {}

    // -------------------------------------------------------------------
    // Internals
    // -------------------------------------------------------------------

    private static void applyDeltas(List<InventoryDelta> deltas, Boolean isCredit) {
        if (deltas == null || deltas.isEmpty()) {
            return;
        }

        // Collect the unique (rep, product) pairs so one SOQL fetches every
        // existing row, and sum the signed delta per pair so the caller can
        // send multiple deltas for the same pair in a single call.
        Map<String, Integer> deltaByKey = new Map<String, Integer>();
        for (InventoryDelta d : deltas) {
            if (d == null || d.repId == null || d.productId == null || d.quantity == null || d.quantity == 0) {
                continue;
            }
            String k = pairKey(d.repId, d.productId);
            Integer current = deltaByKey.containsKey(k) ? deltaByKey.get(k) : 0;
            deltaByKey.put(k, current + d.quantity);
        }
        if (deltaByKey.isEmpty()) {
            return;
        }

        Set<Id> repIds = new Set<Id>();
        Set<Id> productIds = new Set<Id>();
        for (InventoryDelta d : deltas) {
            if (d != null && d.repId != null && d.productId != null) {
                repIds.add(d.repId);
                productIds.add(d.productId);
            }
        }

        Map<String, Rep_Sample_Inventory__c> existingByKey = new Map<String, Rep_Sample_Inventory__c>();
        for (Rep_Sample_Inventory__c r : [
            SELECT Id, Rep__c, Product__c, Balance__c
            FROM Rep_Sample_Inventory__c
            WHERE Rep__c IN :repIds AND Product__c IN :productIds
        ]) {
            existingByKey.put(pairKey(r.Rep__c, r.Product__c), r);
        }

        List<Rep_Sample_Inventory__c> toUpsert = new List<Rep_Sample_Inventory__c>();
        for (String key : deltaByKey.keySet()) {
            Integer signedDelta = isCredit ? deltaByKey.get(key) : -deltaByKey.get(key);
            Rep_Sample_Inventory__c existing = existingByKey.get(key);
            if (existing == null) {
                if (!isCredit) {
                    throw new SampleInventoryException(
                        'Cannot debit: no inventory row exists for key ' + key
                    );
                }
                String[] parts = key.split(':');
                Rep_Sample_Inventory__c fresh = new Rep_Sample_Inventory__c(
                    Rep__c     = Id.valueOf(parts[0]),
                    Product__c = Id.valueOf(parts[1]),
                    Balance__c = signedDelta
                );
                toUpsert.add(fresh);
            } else {
                Decimal newBalance = (existing.Balance__c == null ? 0 : existing.Balance__c) + signedDelta;
                if (newBalance < 0) {
                    throw new SampleInventoryException(
                        'Delivery would push balance below zero for key '
                        + key + ' (current=' + existing.Balance__c + ', delta=' + signedDelta + ')'
                    );
                }
                existing.Balance__c = newBalance;
                toUpsert.add(existing);
            }
        }

        upsert toUpsert;
    }

    private static String pairKey(Id repId, Id productId) {
        return String.valueOf(repId) + ':' + String.valueOf(productId);
    }
}
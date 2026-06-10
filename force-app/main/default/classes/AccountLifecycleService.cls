/**
 * AccountLifecycleService
 *
 * Pure business logic for the Account dormancy lifecycle (S1-AML-03, SAP-agnostic skeleton).
 *
 * Ruleset
 * -------
 * Evaluates each input Account against Last_Invoice_Date__c and the dormancy threshold:
 *   - Active   + invoice > 90 days ago    -> Dormant
 *   - Dormant  + invoice <= 90 days ago   -> Active
 *   - Active   + null invoice             -> no change
 *   - Active   + invoice in the future    -> no change (data anomaly)
 *   - Dormant  + null invoice             -> no change
 *   - Dormant  + invoice in the future    -> no change
 *   - Inactive (any)                      -> no change (terminal state)
 *   - null status (any)                   -> no change
 *
 * The boundary is strict (>90 days) — day 90 stays Active.
 *
 * SAP-agnostic mode
 * -----------------
 * This class makes no assumptions about how Last_Invoice_Date__c is populated.
 * In production, SAP integration will set it; in this skeleton, it may be set
 * manually or via test fixtures. The ruleset is the same.
 *
 * Threshold configurability
 * -------------------------
 * DORMANCY_THRESHOLD_DAYS is currently a private constant. Architect §B4
 * specifies a future Lifecycle_Rule__mdt CMT lookup; migrate when that CMT
 * is introduced in a follow-up slice.
 *
 * Sharing
 * -------
 * Declared `with sharing`. The service is consumed by AccountLifecycleBatch,
 * which runs in the scheduling user's context.
 */
public with sharing class AccountLifecycleService {

    @TestVisible
    private static final Integer DORMANCY_THRESHOLD_DAYS = 90;

    @TestVisible
    private static final String STATUS_ACTIVE   = 'Active';
    @TestVisible
    private static final String STATUS_DORMANT  = 'Dormant';
    @TestVisible
    private static final String STATUS_INACTIVE = 'Inactive';

    /**
     * Evaluates the supplied Accounts against the dormancy ruleset and returns
     * only the records whose Lifecycle_Status__c must change, with the new
     * status already applied to the in-memory record. The caller is responsible
     * for the DML update of the returned list.
     *
     * Bulk-safe: O(n) over the input collection, no SOQL, no DML.
     *
     * @param accountsIn   Accounts to evaluate. May be null or empty.
     * @return List of accounts requiring an update; never null.
     */
    public static List<Account> evaluate(List<Account> accountsIn) {
        List<Account> toUpdate = new List<Account>();
        if (accountsIn == null || accountsIn.isEmpty()) {
            return toUpdate;
        }

        Date today = Date.today();

        for (Account a : accountsIn) {
            String currentStatus = a.Lifecycle_Status__c;

            if (currentStatus == null || currentStatus == STATUS_INACTIVE) {
                continue;
            }
            if (a.Last_Invoice_Date__c == null) {
                continue;
            }
            Integer daysSinceInvoice = a.Last_Invoice_Date__c.daysBetween(today);
            if (daysSinceInvoice < 0) {
                continue;
            }

            if (currentStatus == STATUS_ACTIVE && daysSinceInvoice > DORMANCY_THRESHOLD_DAYS) {
                a.Lifecycle_Status__c = STATUS_DORMANT;
                toUpdate.add(a);
            } else if (currentStatus == STATUS_DORMANT && daysSinceInvoice <= DORMANCY_THRESHOLD_DAYS) {
                a.Lifecycle_Status__c = STATUS_ACTIVE;
                toUpdate.add(a);
            }
        }

        return toUpdate;
    }
}
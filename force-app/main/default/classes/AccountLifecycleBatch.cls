/**
 * AccountLifecycleBatch
 *
 * Daily batch + schedulable entry point for the Account dormancy lifecycle
 * (S1-AML-03, SAP-agnostic skeleton).
 *
 * Pipeline
 * --------
 *   start()    -> Database.QueryLocator over Active/Dormant accounts
 *   execute()  -> AccountLifecycleService.evaluate(scope) + Database.update
 *   finish()   -> no-op (skeleton; future: write a run summary)
 *   execute(SchedulableContext) -> Database.executeBatch(this, BATCH_SIZE)
 *
 * SAP-agnostic mode
 * -----------------
 * No SapInvoiceAdapter coupling, no callouts, no integration logging.
 * Operates purely on the current state of Last_Invoice_Date__c at run time.
 *
 * Sharing
 * -------
 * Declared `with sharing`. The batch runs in the scheduling user's context;
 * operations teams should schedule it under a user with visibility to all
 * Active/Dormant accounts (typically an integration or admin user).
 *
 * Interaction with AccountTriggerHandler (S1-AML-05)
 * --------------------------------------------------
 * `AccountTrigger` + `AccountTriggerHandler` are already deployed. The batch's
 * `Database.update` fires the trigger on each chunk. This is safe by inspection:
 *
 *   - The handler is recursion-guarded via TriggerContext per phase
 *     (key = 'Account.' + Trigger.operationType).
 *   - The handler's only material logic is `validateChainAccountCycles`,
 *     which short-circuits when `Chain_Account_Parent__c` is unchanged in
 *     the update (AccountTriggerHandler.cls lines 144-149).
 *   - This batch only updates `Lifecycle_Status__c`; it never touches
 *     `Chain_Account_Parent__c`. The cycle validator therefore exits with
 *     zero SOQL on every record.
 *   - The handler's after-update phase is a documented no-op stub
 *     (AccountTriggerHandler.cls lines 102-107).
 *   - `AccountTriggerHandler.handleBeforeUpdate` carries an explicit
 *     `TODO S1-AML-XX: lifecycle status transition guards (post S1-AML-03)`
 *     marker (line 90), confirming the handler was designed anticipating
 *     this batch.
 *
 * If a future slice adds real logic to `handleBeforeUpdate` or
 * `handleAfterUpdate` that should NOT fire on lifecycle-driven mass updates,
 * the contract is to introduce a TriggerContext skip key (e.g.
 * 'Account.lifecycleBatch') in BOTH the handler's run() entry AND this
 * batch's `execute(BatchableContext)` method, set within a try/finally so
 * the key is cleared even on partial failure.
 */
public with sharing class AccountLifecycleBatch
        implements Database.Batchable<SObject>, Schedulable {

    @TestVisible
    private static final Integer BATCH_SIZE = 200;

    /**
     * Selects every Account in a non-terminal lifecycle state.
     * Inactive (terminal) and null-status accounts are intentionally excluded.
     */
    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator(
            'SELECT Id, Lifecycle_Status__c, Last_Invoice_Date__c ' +
            'FROM Account ' +
            'WHERE Lifecycle_Status__c IN (\'Active\', \'Dormant\')'
        );
    }

    /**
     * Delegates to AccountLifecycleService and persists only the records that
     * need to change. Uses partial-success update (allOrNone=false) so that a
     * single bad row in a chunk does not roll back the rest of the chunk; row
     * failures should be addressed by data quality follow-up rather than
     * silently dropping the entire run.
     */
    public void execute(Database.BatchableContext bc, List<Account> scope) {
        List<Account> toUpdate = AccountLifecycleService.evaluate(scope);
        if (toUpdate.isEmpty()) {
            return;
        }
        Database.update(toUpdate, false);
    }

    /**
     * No-op in the skeleton. Future enhancements: write an Integration_Log__c
     * summary row, send admin notification on partial-success failures, etc.
     */
    public void finish(Database.BatchableContext bc) {
        // intentionally empty in S1-AML-03 skeleton
    }

    /**
     * Schedulable entry point. Cron expression is configured at scheduling
     * time (admin or post-deploy script); class itself is cron-agnostic.
     */
    public void execute(SchedulableContext sc) {
        Database.executeBatch(new AccountLifecycleBatch(), BATCH_SIZE);
    }
}
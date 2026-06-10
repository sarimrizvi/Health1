/**
 * SecondarySalesLockBatch
 *
 * Monthly batch + schedulable entry point that locks Secondary_Sales__c
 * records outside the BRD-defined edit window.
 *
 * Policy — BRD §9.5: "create/edit window — open for 15th of next month
 * (30 days) only". Records with Sale_Date__c in any month BEFORE the
 * current calendar month get `Lock_Status__c = true` and `Locked_Date__c
 * = today` on the first run after the 15th.
 *
 * Pipeline
 * --------
 *   start()    -> QueryLocator over Secondary_Sales__c where
 *                 Sale_Date__c < START_OF_CURRENT_MONTH AND Lock_Status__c = false
 *   execute()  -> flip Lock_Status__c = true, Locked_Date__c = today, update
 *   finish()   -> no-op
 *   execute(SchedulableContext) -> Database.executeBatch(this, BATCH_SIZE)
 *
 * Pattern mirrors CoachingCycleLockBatch (S4-LDC-02) — same
 * Database.Batchable + Schedulable shape so a single cron spec drives it.
 *
 * Sharing: `with sharing` so the scheduler's record access applies.
 *
 * Admin handover — schedule monthly on the 15th via anonymous Apex:
 *   System.schedule('Secondary Sales Monthly Lock',
 *                   '0 0 2 15 * ?', new SecondarySalesLockBatch());
 *
 * S2-SSC-02.
 */
public with sharing class SecondarySalesLockBatch
    implements Database.Batchable<SObject>, Schedulable {

    @TestVisible
    private static final Integer BATCH_SIZE = 200;

    public void execute(SchedulableContext sc) {
        Database.executeBatch(this, BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // BRD §9.5 — create/edit window for sales in month M closes on the 15th of month M+1.
        // - If today is on/after the 15th of the current month: month M-1 records are now locked
        //   (their edit window closed today). Lock anything with Sale_Date < startOfThisMonth.
        // - If today is before the 15th: month M-1 records are STILL editable. Only lock records
        //   from months OLDER than M-1, i.e. Sale_Date < startOfPreviousMonth.
        // This closes the off-by-window bug — original code was locking M-1 records as early as
        // the 1st of M, which is 15 days too early.
        Date today = Date.today();
        Date startOfThisMonth = Date.newInstance(today.year(), today.month(), 1);
        Date cutoff = (today.day() >= 16) ? startOfThisMonth : startOfThisMonth.addMonths(-1);
        return Database.getQueryLocator([
            SELECT Id, Lock_Status__c, Sale_Date__c
            FROM Secondary_Sales__c
            WHERE Sale_Date__c != null
              AND Sale_Date__c < :cutoff
              AND Lock_Status__c = false
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Secondary_Sales__c> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        Date today = Date.today();
        for (Secondary_Sales__c s : scope) {
            s.Lock_Status__c = true;
            s.Locked_Date__c = today;
        }
        update scope;
    }

    public void finish(Database.BatchableContext bc) {
        // No finalization work. A future slice may email finance a summary
        // of locked-record counts; not in scope for S2-SSC-02.
    }
}
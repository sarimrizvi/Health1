/**
 * PrimarySharingLockBatch
 *
 * Monthly Batchable + Schedulable that locks Approved Primary_Sharing__c
 * records whose Period_End_Date__c falls before the current calendar
 * month. Mirrors SecondarySalesLockBatch (S2-SSC-02) / CoachingCycleLockBatch
 * (S4-LDC-02) — same pipeline shape so a single cron spec can run it.
 *
 * Policy — BRD §15.2 + §16: once Finance approves a share and the period
 * closes, the allocation is read-only for incentive calculation. Only
 * Approved rows lock (Draft / Pending Approval / Rejected are untouched
 * so Finance can still fix in-flight work).
 *
 * Admin handover — schedule monthly on the 15th via anonymous Apex:
 *   System.schedule('Primary Sharing Monthly Lock',
 *                   '0 0 2 15 * ?', new PrimarySharingLockBatch());
 *
 * Sharing: `with sharing` so the scheduling user's record visibility
 * applies. The scheduler must be Finance admin or a System Administrator
 * for the batch to see every Primary_Sharing__c row.
 *
 * S4-PSI-02.
 */
public with sharing class PrimarySharingLockBatch
    implements Database.Batchable<SObject>, Schedulable {

    @TestVisible
    private static final Integer BATCH_SIZE = 200;

    public void execute(SchedulableContext sc) {
        Database.executeBatch(this, BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Date startOfThisMonth = Date.newInstance(
            Date.today().year(), Date.today().month(), 1
        );
        return Database.getQueryLocator([
            SELECT Id, Lock_Status__c, Period_End_Date__c, Status__c
            FROM Primary_Sharing__c
            WHERE Period_End_Date__c != null
              AND Period_End_Date__c < :startOfThisMonth
              AND Lock_Status__c = false
              AND Status__c = 'Approved'
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Primary_Sharing__c> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        Date today = Date.today();
        for (Primary_Sharing__c p : scope) {
            p.Lock_Status__c = true;
            p.Locked_Date__c = today;
        }
        update scope;
    }

    public void finish(Database.BatchableContext bc) {
        // No finalization work. Future enhancement: email Finance a
        // locked-count summary. Not in scope for S4-PSI-02.
    }
}
/**
 * CoachingCycleLockBatch
 *
 * Monthly batch + schedulable entry point that locks coaching cycles whose
 * window has passed. Implements both Database.Batchable<SObject> and
 * Schedulable so the same class can be scheduled monthly and manually re-run
 * via Database.executeBatch(new CoachingCycleLockBatch()).
 *
 * Pipeline:
 *   start()   -> QueryLocator over Coaching_Cycle__c where Cycle_End_Date__c
 *                is past AND Status__c != 'Locked'
 *   execute() -> flip Status__c to 'Locked' and update
 *   finish()  -> no-op (future: write a lock-summary record)
 *   execute(SchedulableContext) -> Database.executeBatch(this, BATCH_SIZE)
 *
 * Runs `with sharing` so it respects the invoking user's access. The
 * scheduler user (admin / integration user) must have access to all
 * Coaching_Cycle__c records across the org.
 */
public with sharing class CoachingCycleLockBatch
    implements Database.Batchable<SObject>, Schedulable {

    @TestVisible
    private static final Integer BATCH_SIZE = 200;

    public void execute(SchedulableContext sc) {
        Database.executeBatch(this, BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Status__c, Cycle_End_Date__c
            FROM Coaching_Cycle__c
            WHERE Cycle_End_Date__c < :Date.today()
              AND Status__c != 'Locked'
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Coaching_Cycle__c> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        for (Coaching_Cycle__c cc : scope) {
            cc.Status__c = 'Locked';
        }
        Database.update(scope, /* allOrNone */ false);
    }

    public void finish(Database.BatchableContext bc) {
        // No-op for now. A future slice can write a CoachingLockRun__c
        // summary record here with totals + duration for audit.
    }
}
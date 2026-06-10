/**
 * PrimarySharingLockBatchTest
 *
 * Verifies status-gated prior-period lock, current-period/pending
 * leave-alone behaviour, and bulk safety.
 *
 * Introduced by slice S4-PSI-02.
 */
@IsTest
private class PrimarySharingLockBatchTest {

    private static Date inPriorMonth() {
        return Date.today().toStartOfMonth().addDays(-5);
    }

    private static Date inCurrentMonth() {
        return Date.newInstance(Date.today().year(), Date.today().month(), 2);
    }

    private static Primary_Sharing__c newShare(
        User rep, Date periodEnd, String status, Boolean locked
    ) {
        return new Primary_Sharing__c(
            Rep__c              = rep.Id,
            Period__c           = '2026-M' + String.valueOf(periodEnd.month()),
            Period_End_Date__c  = periodEnd,
            Category__c         = 'Core',
            Division__c         = 'AS Core',
            BU__c               = 'AS',
            Target_Value__c     = 1000,
            Status__c           = status,
            Lock_Status__c      = locked
        );
    }

    @IsTest
    static void locks_approvedPriorMonthRecords() {
        User rep = TestDataFactory.createUser();
        Primary_Sharing__c p = newShare(rep, inPriorMonth(), 'Approved', false);
        insert p;

        Test.startTest();
        Database.executeBatch(new PrimarySharingLockBatch(), 200);
        Test.stopTest();

        Primary_Sharing__c reloaded = [
            SELECT Lock_Status__c, Locked_Date__c
            FROM Primary_Sharing__c WHERE Id = :p.Id
        ];
        System.assertEquals(true, reloaded.Lock_Status__c,
            'Approved prior-month row must lock');
        System.assertEquals(Date.today(), reloaded.Locked_Date__c);
    }

    @IsTest
    static void leavesAlone_currentMonthRecords() {
        User rep = TestDataFactory.createUser();
        Primary_Sharing__c p = newShare(rep, inCurrentMonth(), 'Approved', false);
        insert p;

        Test.startTest();
        Database.executeBatch(new PrimarySharingLockBatch(), 200);
        Test.stopTest();

        Primary_Sharing__c reloaded = [
            SELECT Lock_Status__c FROM Primary_Sharing__c WHERE Id = :p.Id
        ];
        System.assertEquals(false, reloaded.Lock_Status__c,
            'Current-month row must NOT lock');
    }

    @IsTest
    static void leavesAlone_nonApprovedRecords() {
        // Draft / Pending Approval / Rejected — none should lock even if
        // the period is historical. Finance can still edit these.
        User rep = TestDataFactory.createUser();
        insert new List<Primary_Sharing__c>{
            newShare(rep, inPriorMonth(), 'Draft',             false),
            newShare(rep, inPriorMonth(), 'Pending Approval',  false),
            newShare(rep, inPriorMonth(), 'Rejected',          false)
        };

        Test.startTest();
        Database.executeBatch(new PrimarySharingLockBatch(), 200);
        Test.stopTest();

        Integer lockedNonApproved = [
            SELECT COUNT() FROM Primary_Sharing__c
            WHERE Status__c IN ('Draft', 'Pending Approval', 'Rejected')
              AND Lock_Status__c = true
        ];
        System.assertEquals(0, lockedNonApproved,
            'Non-Approved rows must never lock');
    }

    @IsTest
    static void skips_alreadyLockedRecords() {
        User rep = TestDataFactory.createUser();
        Primary_Sharing__c p = newShare(rep, inPriorMonth(), 'Approved', true);
        p.Locked_Date__c = Date.today().addDays(-60);
        insert p;

        Test.startTest();
        Database.executeBatch(new PrimarySharingLockBatch(), 200);
        Test.stopTest();

        Primary_Sharing__c reloaded = [
            SELECT Locked_Date__c FROM Primary_Sharing__c WHERE Id = :p.Id
        ];
        System.assertEquals(Date.today().addDays(-60), reloaded.Locked_Date__c,
            'Already-locked row must keep its original Locked_Date__c');
    }

    @IsTest
    static void bulkLock_respectsGovernorLimits() {
        User rep = TestDataFactory.createUser();
        List<Primary_Sharing__c> batch = new List<Primary_Sharing__c>();
        for (Integer i = 0; i < 200; i++) {
            batch.add(newShare(rep, inPriorMonth(), 'Approved', false));
        }
        insert batch;

        Test.startTest();
        Database.executeBatch(new PrimarySharingLockBatch(), 200);
        Test.stopTest();

        Integer locked = [
            SELECT COUNT() FROM Primary_Sharing__c
            WHERE Id IN :batch AND Lock_Status__c = true
        ];
        System.assertEquals(200, locked,
            'All 200 Approved prior-month rows must be locked');
    }

    @IsTest
    static void schedulable_enqueuesBatch() {
        Test.startTest();
        String jobId = System.schedule(
            'Test Primary Sharing Lock',
            '0 0 2 15 * ?',
            new PrimarySharingLockBatch()
        );
        Test.stopTest();
        System.assertNotEquals(null, jobId);
    }
}
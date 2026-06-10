/**
 * SecondarySalesLockBatchTest
 *
 * Verifies prior-month lock + current-month leave-alone behaviour on
 * Secondary_Sales__c, plus bulk safety and schedulable enqueue.
 *
 * Introduced by slice S2-SSC-02.
 */
@IsTest
private class SecondarySalesLockBatchTest {

    // Uses a concrete date within this month so "current month" = Date.today().month().
    private static Date inCurrentMonth() {
        return Date.newInstance(Date.today().year(), Date.today().month(), 2);
    }

    private static Date inPriorMonth() {
        Date today = Date.today();
        // Subtract enough days to land reliably in the prior month.
        return today.toStartOfMonth().addDays(-5);
    }

    private static Id rtId(String dev) {
        return Schema.SObjectType.Secondary_Sales__c
            .getRecordTypeInfosByDeveloperName()
            .get(dev)
            .getRecordTypeId();
    }

    private static Secondary_Sales__c makeSale(Date saleDate, Boolean locked) {
        return new Secondary_Sales__c(
            RecordTypeId   = rtId('Domestic_AS_Secondary_Sale'),
            Sale_Date__c   = saleDate,
            Lock_Status__c = locked
        );
    }

    @IsTest
    static void locks_priorMonthRecords() {
        Secondary_Sales__c prior = makeSale(inPriorMonth(), false);
        insert prior;

        Test.startTest();
        Database.executeBatch(new SecondarySalesLockBatch(), 200);
        Test.stopTest();

        Secondary_Sales__c reloaded = [
            SELECT Lock_Status__c, Locked_Date__c
            FROM Secondary_Sales__c WHERE Id = :prior.Id
        ];
        System.assertEquals(true, reloaded.Lock_Status__c,
            'Prior-month record must lock');
        System.assertEquals(Date.today(), reloaded.Locked_Date__c,
            'Locked_Date__c must stamp today');
    }

    @IsTest
    static void leavesAlone_currentMonthRecords() {
        Secondary_Sales__c current = makeSale(inCurrentMonth(), false);
        insert current;

        Test.startTest();
        Database.executeBatch(new SecondarySalesLockBatch(), 200);
        Test.stopTest();

        Secondary_Sales__c reloaded = [
            SELECT Lock_Status__c, Locked_Date__c
            FROM Secondary_Sales__c WHERE Id = :current.Id
        ];
        System.assertEquals(false, reloaded.Lock_Status__c,
            'Current-month record must NOT lock');
        System.assertEquals(null, reloaded.Locked_Date__c);
    }

    @IsTest
    static void skips_alreadyLockedRecords() {
        Secondary_Sales__c alreadyLocked = makeSale(inPriorMonth(), true);
        alreadyLocked.Locked_Date__c = Date.today().addDays(-30);
        insert alreadyLocked;

        Test.startTest();
        Database.executeBatch(new SecondarySalesLockBatch(), 200);
        Test.stopTest();

        Secondary_Sales__c reloaded = [
            SELECT Locked_Date__c FROM Secondary_Sales__c WHERE Id = :alreadyLocked.Id
        ];
        // Locked_Date__c must not be overwritten — the record was already locked before the batch ran.
        System.assertEquals(Date.today().addDays(-30), reloaded.Locked_Date__c,
            'Already-locked record must be left alone');
    }

    @IsTest
    static void bulkLock_respectsGovernorLimits() {
        List<Secondary_Sales__c> batch = new List<Secondary_Sales__c>();
        for (Integer i = 0; i < 200; i++) {
            batch.add(makeSale(inPriorMonth(), false));
        }
        insert batch;

        Test.startTest();
        Database.executeBatch(new SecondarySalesLockBatch(), 200);
        Test.stopTest();

        Integer locked = [
            SELECT COUNT() FROM Secondary_Sales__c
            WHERE Id IN :batch AND Lock_Status__c = true
        ];
        System.assertEquals(200, locked,
            'All 200 prior-month records must be locked');
    }

    @IsTest
    static void schedulable_enqueuesBatch() {
        Test.startTest();
        String jobId = System.schedule(
            'Test Secondary Sales Lock',
            '0 0 2 15 * ?',
            new SecondarySalesLockBatch()
        );
        Test.stopTest();
        System.assertNotEquals(null, jobId, 'Schedulable must return a CronTrigger id');
    }
}
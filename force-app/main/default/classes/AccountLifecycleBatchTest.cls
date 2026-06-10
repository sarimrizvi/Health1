/**
 * AccountLifecycleBatchTest
 *
 * Integration tests for the batch + schedulable entry point. These tests
 * exercise real DML and verify that the deployed AccountTrigger /
 * AccountTriggerHandler do not interfere with lifecycle-only updates
 * (the trigger's chain-cycle validator short-circuits because
 * Chain_Account_Parent__c is unchanged on every record this batch touches).
 */
@IsTest
private class AccountLifecycleBatchTest {

    @IsTest
    static void testBatchProcessesAccountsAndUpdates() {
        // SAP_Customer_Id__c is required to set Lifecycle_Status__c to Active per VR.
        // Supply a unique SAP id on every record so both the initial Active accounts
        // and the records the batch flips to Active satisfy the rule.
        List<Account> accounts = new List<Account>{
            new Account(Name = 'A1', Lifecycle_Status__c = 'Active',   Last_Invoice_Date__c = Date.today().addDays(-100), SAP_Customer_Id__c = 'TEST-SAP-A1'),
            new Account(Name = 'A2', Lifecycle_Status__c = 'Active',   Last_Invoice_Date__c = Date.today().addDays(-200), SAP_Customer_Id__c = 'TEST-SAP-A2'),
            new Account(Name = 'D1', Lifecycle_Status__c = 'Dormant',  Last_Invoice_Date__c = Date.today().addDays(-5),   SAP_Customer_Id__c = 'TEST-SAP-D1'),
            new Account(Name = 'D2', Lifecycle_Status__c = 'Dormant',  Last_Invoice_Date__c = Date.today().addDays(-10),  SAP_Customer_Id__c = 'TEST-SAP-D2'),
            new Account(Name = 'X1', Lifecycle_Status__c = 'Inactive', Last_Invoice_Date__c = Date.today().addDays(-1),   SAP_Customer_Id__c = 'TEST-SAP-X1')
        };
        insert accounts;
        Set<Id> insertedIds = new Map<Id, Account>(accounts).keySet();

        Test.startTest();
        Database.executeBatch(new AccountLifecycleBatch(), 200);
        Test.stopTest();

        Map<Id, Account> reloaded = new Map<Id, Account>([
            SELECT Id, Name, Lifecycle_Status__c
            FROM Account
            WHERE Id IN :insertedIds
        ]);

        System.assertEquals('Dormant', reloaded.get(accounts[0].Id).Lifecycle_Status__c, 'A1 must transition Active->Dormant');
        System.assertEquals('Dormant', reloaded.get(accounts[1].Id).Lifecycle_Status__c, 'A2 must transition Active->Dormant');
        System.assertEquals('Active',  reloaded.get(accounts[2].Id).Lifecycle_Status__c, 'D1 must transition Dormant->Active');
        System.assertEquals('Active',  reloaded.get(accounts[3].Id).Lifecycle_Status__c, 'D2 must transition Dormant->Active');
        System.assertEquals('Inactive', reloaded.get(accounts[4].Id).Lifecycle_Status__c, 'X1 must remain Inactive (terminal)');
    }

    @IsTest
    static void testScheduleExecution() {
        Test.startTest();
        String cronExp = '0 0 2 * * ?';
        String jobId = System.schedule('AccountLifecycleBatch S1-AML-03 Test', cronExp, new AccountLifecycleBatch());
        Test.stopTest();

        CronTrigger ct = [SELECT Id, CronExpression, State FROM CronTrigger WHERE Id = :jobId];
        System.assertEquals(cronExp, ct.CronExpression, 'Cron expression must match the scheduling input');
    }

    @IsTest
    static void testEmptyDataDoesNotFail() {
        Test.startTest();
        Database.executeBatch(new AccountLifecycleBatch(), 200);
        Test.stopTest();
        System.assert(true, 'Batch must complete without exception when there is no data to process');
    }
}
/**
 * SampleInventoryServiceTest
 *
 * Covers the credit / debit ledger behaviour + the reconciliation batch
 * integrity-check. Introduced by slice S2-SRA-02.
 */
@IsTest
private class SampleInventoryServiceTest {

    // -------------------------------------------------------------------
    // Fixtures
    // -------------------------------------------------------------------

    private static User buildRep(String suffix) {
        return TestDataFactory.createUser(new Map<String, Object>{
            'LastName' => 'Rep ' + suffix
        });
    }

    private static Product2 buildProduct(String name) {
        Product2 p = new Product2(Name = name, IsActive = true);
        insert p;
        return p;
    }

    // -------------------------------------------------------------------
    // creditOnDispatch
    // -------------------------------------------------------------------

    @IsTest
    static void credit_createsRowWhenMissing() {
        User rep = buildRep('A');
        Product2 prod = buildProduct('SKU-A');

        Test.startTest();
        SampleInventoryService.creditOnDispatch(new List<SampleInventoryService.InventoryDelta>{
            new SampleInventoryService.InventoryDelta(rep.Id, prod.Id, 5)
        });
        Test.stopTest();

        Rep_Sample_Inventory__c row = [
            SELECT Balance__c FROM Rep_Sample_Inventory__c
            WHERE Rep__c = :rep.Id AND Product__c = :prod.Id
        ];
        System.assertEquals(5, row.Balance__c, 'First credit must create row with the delta');
    }

    @IsTest
    static void credit_incrementsExistingRow() {
        User rep = buildRep('B');
        Product2 prod = buildProduct('SKU-B');
        insert new Rep_Sample_Inventory__c(Rep__c = rep.Id, Product__c = prod.Id, Balance__c = 3);

        Test.startTest();
        SampleInventoryService.creditOnDispatch(new List<SampleInventoryService.InventoryDelta>{
            new SampleInventoryService.InventoryDelta(rep.Id, prod.Id, 4)
        });
        Test.stopTest();

        Rep_Sample_Inventory__c row = [
            SELECT Balance__c FROM Rep_Sample_Inventory__c
            WHERE Rep__c = :rep.Id AND Product__c = :prod.Id
        ];
        System.assertEquals(7, row.Balance__c, 'Credit must add to existing balance');
    }

    @IsTest
    static void credit_collapsesMultipleDeltasForSamePair() {
        User rep = buildRep('C');
        Product2 prod = buildProduct('SKU-C');

        Test.startTest();
        SampleInventoryService.creditOnDispatch(new List<SampleInventoryService.InventoryDelta>{
            new SampleInventoryService.InventoryDelta(rep.Id, prod.Id, 2),
            new SampleInventoryService.InventoryDelta(rep.Id, prod.Id, 3),
            new SampleInventoryService.InventoryDelta(rep.Id, prod.Id, 4)
        });
        Test.stopTest();

        Rep_Sample_Inventory__c row = [
            SELECT Balance__c FROM Rep_Sample_Inventory__c
            WHERE Rep__c = :rep.Id AND Product__c = :prod.Id
        ];
        System.assertEquals(9, row.Balance__c, 'Three deltas for same pair must collapse to a single upsert');
    }

    @IsTest
    static void credit_nullAndEmptyInputs_areNoOp() {
        Test.startTest();
        SampleInventoryService.creditOnDispatch(null);
        SampleInventoryService.creditOnDispatch(new List<SampleInventoryService.InventoryDelta>());
        Test.stopTest();
        System.assertEquals(0,
            [SELECT COUNT() FROM Rep_Sample_Inventory__c],
            'Null / empty input must not insert any inventory rows');
    }

    // -------------------------------------------------------------------
    // debitOnDelivery
    // -------------------------------------------------------------------

    @IsTest
    static void debit_decrementsExistingRow() {
        User rep = buildRep('D');
        Product2 prod = buildProduct('SKU-D');
        insert new Rep_Sample_Inventory__c(Rep__c = rep.Id, Product__c = prod.Id, Balance__c = 10);

        Test.startTest();
        SampleInventoryService.debitOnDelivery(new List<SampleInventoryService.InventoryDelta>{
            new SampleInventoryService.InventoryDelta(rep.Id, prod.Id, 3)
        });
        Test.stopTest();

        Rep_Sample_Inventory__c row = [
            SELECT Balance__c FROM Rep_Sample_Inventory__c
            WHERE Rep__c = :rep.Id AND Product__c = :prod.Id
        ];
        System.assertEquals(7, row.Balance__c, 'Debit of 3 from balance of 10 = 7');
    }

    @IsTest
    static void debit_throwsWhenWouldGoNegative() {
        User rep = buildRep('E');
        Product2 prod = buildProduct('SKU-E');
        insert new Rep_Sample_Inventory__c(Rep__c = rep.Id, Product__c = prod.Id, Balance__c = 2);

        Test.startTest();
        try {
            SampleInventoryService.debitOnDelivery(new List<SampleInventoryService.InventoryDelta>{
                new SampleInventoryService.InventoryDelta(rep.Id, prod.Id, 5)
            });
            System.assert(false, 'Over-debit must throw SampleInventoryException');
        } catch (SampleInventoryService.SampleInventoryException e) {
            System.assert(e.getMessage().contains('below zero'),
                'Exception must mention the negative-balance protection; actual: ' + e.getMessage());
        }
        Test.stopTest();

        // Critical: balance must be unchanged — partial DML would corrupt the ledger.
        Rep_Sample_Inventory__c row = [
            SELECT Balance__c FROM Rep_Sample_Inventory__c
            WHERE Rep__c = :rep.Id AND Product__c = :prod.Id
        ];
        System.assertEquals(2, row.Balance__c, 'Failed debit must not mutate the row');
    }

    @IsTest
    static void debit_throwsWhenRowMissing() {
        User rep = buildRep('F');
        Product2 prod = buildProduct('SKU-F');
        // No inventory row pre-seeded.

        Test.startTest();
        try {
            SampleInventoryService.debitOnDelivery(new List<SampleInventoryService.InventoryDelta>{
                new SampleInventoryService.InventoryDelta(rep.Id, prod.Id, 1)
            });
            System.assert(false, 'Debit without an existing row must throw');
        } catch (SampleInventoryService.SampleInventoryException e) {
            System.assert(e.getMessage().contains('no inventory row'),
                'Exception must explain missing row; actual: ' + e.getMessage());
        }
        Test.stopTest();
    }

    // -------------------------------------------------------------------
    // Bulk safety
    // -------------------------------------------------------------------

    @IsTest
    static void bulkCredit_respectsGovernorLimits() {
        User rep = buildRep('G');
        List<Product2> prods = new List<Product2>();
        for (Integer i = 0; i < 50; i++) {
            prods.add(new Product2(Name = 'Bulk SKU ' + i, IsActive = true));
        }
        insert prods;

        List<SampleInventoryService.InventoryDelta> deltas = new List<SampleInventoryService.InventoryDelta>();
        for (Product2 p : prods) {
            deltas.add(new SampleInventoryService.InventoryDelta(rep.Id, p.Id, 1));
        }

        Test.startTest();
        Integer queriesBefore = Limits.getQueries();
        SampleInventoryService.creditOnDispatch(deltas);
        Integer queriesAfter = Limits.getQueries();
        Test.stopTest();

        // Service must use at most one SOQL for the existing-row lookup.
        System.assert((queriesAfter - queriesBefore) <= 1,
            'Bulk credit of 50 deltas must consume at most 1 SOQL; consumed '
            + (queriesAfter - queriesBefore));
        Integer rowCount = [SELECT COUNT() FROM Rep_Sample_Inventory__c WHERE Rep__c = :rep.Id];
        System.assertEquals(50, rowCount, 'All 50 rows must be inserted');
    }

    // -------------------------------------------------------------------
    // Reconciliation batch
    // -------------------------------------------------------------------

    @IsTest
    static void reconciliationBatch_logsNegativeBalances() {
        User rep = buildRep('H');
        Product2 prod = buildProduct('SKU-H');
        // Deliberately seed a negative-balance row (service won't let you create
        // one, but the batch's job is to detect drift from direct DML or data loads).
        insert new Rep_Sample_Inventory__c(Rep__c = rep.Id, Product__c = prod.Id, Balance__c = -2);

        Test.startTest();
        Database.executeBatch(new SampleInventoryReconciliationBatch(), 200);
        Test.stopTest();

        List<Integration_Log__c> logs = [
            SELECT Id, Status__c, ErrorMessage__c FROM Integration_Log__c
            WHERE System__c = 'SampleInventoryService'
        ];
        System.assertEquals(1, logs.size(), 'Batch must log one entry per negative row');
        System.assertEquals('Error', logs[0].Status__c);
        System.assert(logs[0].ErrorMessage__c.contains('-2'),
            'Log must capture the offending balance; actual: ' + logs[0].ErrorMessage__c);
    }

    @IsTest
    static void reconciliationBatch_ignoresPositiveBalances() {
        User rep = buildRep('I');
        Product2 prod = buildProduct('SKU-I');
        insert new Rep_Sample_Inventory__c(Rep__c = rep.Id, Product__c = prod.Id, Balance__c = 5);

        Test.startTest();
        Database.executeBatch(new SampleInventoryReconciliationBatch(), 200);
        Test.stopTest();

        Integer logCount = [
            SELECT COUNT() FROM Integration_Log__c WHERE System__c = 'SampleInventoryService'
        ];
        System.assertEquals(0, logCount, 'Positive-balance rows must not trigger a log');
    }

    @IsTest
    static void schedulable_enqueuesBatch() {
        Test.startTest();
        String cron = '0 0 3 ? * MON';
        String jobId = System.schedule(
            'Test Sample Reconciliation',
            cron,
            new SampleInventoryReconciliationBatch()
        );
        Test.stopTest();
        System.assertNotEquals(null, jobId, 'Schedulable must return a CronTrigger id');
    }
}
/**
 * IbSecondarySalesUploadControllerTest
 *
 * Covers the happy path (2 valid rows + 1 unresolvable product), malformed
 * payloads, and the empty-input short-circuit.
 *
 * Introduced by slice S2-SSC-04.
 */
@IsTest
private class IbSecondarySalesUploadControllerTest {

    @TestSetup
    static void seed() {
        insert new List<Account>{
            new Account(Name = 'Acme Hospital'),
            new Account(Name = 'Acme Distributor')
        };
        insert new Product2(Name = 'Sample SKU', ProductCode = 'SKU-TEST-1', IsActive = true);
    }

    private static String buildBody(List<Map<String, Object>> rows) {
        return JSON.serialize(rows);
    }

    @IsTest
    static void happyPath_insertsValidRowsAndReportsFailures() {
        // Row 1 valid; Row 2 has an unresolvable product code.
        List<Map<String, Object>> rows = new List<Map<String, Object>>{
            new Map<String, Object>{
                'rowIndex'       => 1,
                'accountName'    => 'Acme Hospital',
                'distributorName'=> 'Acme Distributor',
                'saleDate'       => '2026-04-01',
                'productCode'    => 'SKU-TEST-1',
                'quantity'       => '10',
                'unitPrice'      => '500',
                'sourceReference'=> 'INV-001'
            },
            new Map<String, Object>{
                'rowIndex'       => 2,
                'accountName'    => 'Acme Hospital',
                'distributorName'=> '',
                'saleDate'       => '2026-04-02',
                'productCode'    => 'SKU-DOES-NOT-EXIST',
                'quantity'       => '5',
                'unitPrice'      => '',
                'sourceReference'=> 'INV-002'
            }
        };

        Test.startTest();
        List<IbSecondarySalesUploadController.UploadResult> results =
            IbSecondarySalesUploadController.insertSecondarySales(buildBody(rows));
        Test.stopTest();

        System.assertEquals(2, results.size(), 'One result per input row');

        IbSecondarySalesUploadController.UploadResult row1 = null;
        IbSecondarySalesUploadController.UploadResult row2 = null;
        for (IbSecondarySalesUploadController.UploadResult r : results) {
            if (r.rowIndex == 1) row1 = r;
            if (r.rowIndex == 2) row2 = r;
        }
        System.assertEquals(true, row1.success, 'Valid row must succeed');
        System.assertNotEquals(null, row1.salesId, 'Salesforce Id must be returned');
        System.assertEquals(false, row2.success, 'Unknown product code must fail');
        System.assert(row2.message.contains('Product code not found'),
            'Failure message must name the failure; actual: ' + row2.message);

        Integer inserted = [SELECT COUNT() FROM Secondary_Sales__c];
        System.assertEquals(1, inserted, 'Only the valid row is inserted');
    }

    @IsTest
    static void nullOrEmptyInput_returnsEmpty() {
        Test.startTest();
        System.assertEquals(0,
            IbSecondarySalesUploadController.insertSecondarySales(null).size());
        System.assertEquals(0,
            IbSecondarySalesUploadController.insertSecondarySales('').size());
        System.assertEquals(0,
            IbSecondarySalesUploadController.insertSecondarySales('[]').size());
        Test.stopTest();
    }

    @IsTest
    static void malformedJson_throws() {
        Test.startTest();
        try {
            IbSecondarySalesUploadController.insertSecondarySales('{not-json');
            System.assert(false, 'Malformed payload must throw');
        } catch (AuraHandledException e) {
            // expected
        }
        Test.stopTest();
    }

    @IsTest
    static void invalidDateAndQuantity_reportedPerRow() {
        List<Map<String, Object>> rows = new List<Map<String, Object>>{
            new Map<String, Object>{
                'rowIndex'    => 1,
                'accountName' => 'Acme Hospital',
                'saleDate'    => 'not-a-date',
                'productCode' => 'SKU-TEST-1',
                'quantity'    => '5'
            },
            new Map<String, Object>{
                'rowIndex'    => 2,
                'accountName' => 'Acme Hospital',
                'saleDate'    => '2026-04-01',
                'productCode' => 'SKU-TEST-1',
                'quantity'    => 'not-a-number'
            }
        };

        Test.startTest();
        List<IbSecondarySalesUploadController.UploadResult> results =
            IbSecondarySalesUploadController.insertSecondarySales(buildBody(rows));
        Test.stopTest();

        System.assertEquals(2, results.size());
        for (IbSecondarySalesUploadController.UploadResult r : results) {
            System.assertEquals(false, r.success, 'Both rows should fail pre-validation');
        }
    }
}
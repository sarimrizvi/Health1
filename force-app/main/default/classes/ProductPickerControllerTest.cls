/**
 * ProductPickerControllerTest
 *
 * Tests cascading dropdown methods + the OLI add path.
 */
@IsTest
private class ProductPickerControllerTest {

    @TestSetup
    static void setupProducts() {
        // Insert 3 IB AS Core SAS products + 1 IB AS Core CV product
        // + 1 Sironix product. Tests assert filtering yields the right
        // subsets.
        // Use known-valid Product_Hierarchy__mdt combinations (deployed CMT
        // records enforce hierarchy via VR/trigger). IB / AS Core valid
        // categories include CX, ENDO, IPP. Sironix / Core / Implants is valid.
        Product2[] prods = new List<Product2>{
            new Product2(Name='IB CX Suture',   ProductCode='IBX-001',
                Vertical__c='IB',          Division__c='AS Core', Category__c='CX',   IsActive=true),
            new Product2(Name='IB CX Mesh',     ProductCode='IBX-002',
                Vertical__c='IB',          Division__c='AS Core', Category__c='CX',   IsActive=true),
            new Product2(Name='IB CX Stapler',  ProductCode='IBX-003',
                Vertical__c='IB',          Division__c='AS Core', Category__c='CX',   IsActive=true),
            new Product2(Name='IB ENDO Sleeve', ProductCode='IBE-001',
                Vertical__c='IB',          Division__c='AS Core', Category__c='ENDO', IsActive=true),
            new Product2(Name='Sir Knee',       ProductCode='SIR-001',
                Vertical__c='Sironix',     Division__c='Core', Category__c='Implants', IsActive=true)
        };
        insert prods;
    }

    @IsTest
    static void testGetDivisionsBlankInputReturnsEmpty() {
        Test.startTest();
        List<String> result = ProductPickerController.getDivisions(null);
        Test.stopTest();
        System.assertEquals(0, result.size(), 'Null vertical must return empty');
    }

    @IsTest
    static void testGetDivisionsForIB() {
        Test.startTest();
        List<String> result = ProductPickerController.getDivisions('IB');
        Test.stopTest();
        System.assertEquals(1, result.size(), 'IB has 1 division (AS Core) in fixture');
        System.assertEquals('AS Core', result[0]);
    }

    @IsTest
    static void testGetCategoriesForIBASCore() {
        Test.startTest();
        List<String> result = ProductPickerController.getCategories('IB', 'AS Core');
        Test.stopTest();
        System.assertEquals(2, result.size(), 'IB AS Core has 2 categories: CX, ENDO');
        // Sorted ascending
        System.assertEquals('CX',   result[0]);
        System.assertEquals('ENDO', result[1]);
    }

    @IsTest
    static void testGetProductsFiltersToCategory() {
        Test.startTest();
        List<ProductPickerOptionDTO> result =
            ProductPickerController.getProducts('IB', 'AS Core', 'CX');
        Test.stopTest();
        System.assertEquals(3, result.size(), 'IB AS Core CX has 3 products');
        for (ProductPickerOptionDTO d : result) {
            System.assertNotEquals(null, d.id);
            System.assertNotEquals(null, d.name);
            System.assertNotEquals(null, d.productCode);
        }
    }

    @IsTest
    static void testGetProductsBlankFilterReturnsEmpty() {
        Test.startTest();
        List<ProductPickerOptionDTO> result =
            ProductPickerController.getProducts('IB', '', 'CX');
        Test.stopTest();
        System.assertEquals(0, result.size());
    }

    @IsTest
    static void testAddProductToOpportunityCreatesOLIAndStampsSKU() {
        Account a = new Account(Name='OppPicker Acc');
        insert a;
        Opportunity opp = new Opportunity(
            Name='OppPicker Test',
            AccountId = a.Id,
            StageName = 'Customer Intro',
            CloseDate = Date.today().addDays(30)
        );
        insert opp;
        Product2 prod = [SELECT Id FROM Product2 WHERE ProductCode='IBX-001' LIMIT 1];

        Test.startTest();
        Id oliId = ProductPickerController.addProductToOpportunity(
            opp.Id, prod.Id, 5, 100.00
        );
        Test.stopTest();

        System.assertNotEquals(null, oliId, 'OLI Id must be returned');

        OpportunityLineItem reloaded = [
            SELECT Id, OpportunityId, Product2Id, Quantity, UnitPrice
            FROM OpportunityLineItem WHERE Id = :oliId
        ];
        System.assertEquals(opp.Id, reloaded.OpportunityId);
        System.assertEquals(prod.Id, reloaded.Product2Id);
        System.assertEquals(5, reloaded.Quantity);

        Opportunity stamped = [
            SELECT SKU_Code__c, SKU_Name__c FROM Opportunity WHERE Id = :opp.Id
        ];
        System.assertEquals('IBX-001', stamped.SKU_Code__c, 'SKU Code stamped from Product');
        System.assertEquals('IB CX Suture', stamped.SKU_Name__c, 'SKU Name stamped from Product');
    }

    @IsTest
    static void testAddProductRejectsZeroQuantity() {
        Account a = new Account(Name='Zero Q');
        insert a;
        Opportunity opp = new Opportunity(
            Name='Zero Q Opp',
            AccountId = a.Id,
            StageName = 'Customer Intro',
            CloseDate = Date.today().addDays(30)
        );
        insert opp;
        Product2 prod = [SELECT Id FROM Product2 WHERE ProductCode='IBX-001' LIMIT 1];

        Test.startTest();
        Boolean threw = false;
        try {
            ProductPickerController.addProductToOpportunity(opp.Id, prod.Id, 0, 100);
        } catch (AuraHandledException e) {
            threw = true;
        }
        Test.stopTest();
        System.assertEquals(true, threw, 'Zero quantity must throw');
    }
}
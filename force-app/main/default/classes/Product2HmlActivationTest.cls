/**
 * Product2HmlActivationTest
 *
 * Validates the Product2_Mirror_HML_Activation before-save flow which mirrors
 * the SAP-driven Is_Active_HML__c flag onto the standard IsActive field on
 * Product2. Traces to slice S1-PMH-01 (BRD §3.1, REQ-PMH-003).
 *
 * No production Apex is introduced in this slice; these tests exercise the
 * declarative flow behaviour and assert the resulting business outcome.
 */
@IsTest
private class Product2HmlActivationTest {

    /**
     * Builds a Product2 record with a unique SAP external id. The flow
     * should mirror the supplied active flag onto IsActive on save.
     */
    private static Product2 buildProduct(String name, Boolean active) {
        return new Product2(
            Name = name,
            Is_Active_HML__c = active,
            SAP_Product_Id__c = 'TEST-' + name
        );
    }

    @IsTest
    static void testInsertActiveTrue() {
        // Insert with IsActive=false, Is_Active_HML__c=true.
        // The mirror flow should detect the divergence and set IsActive=true.
        Product2 mirrorTarget = new Product2(
            Name = 'PMH-Mirror-True',
            IsActive = false,
            Is_Active_HML__c = true,
            SAP_Product_Id__c = 'TEST-MIRROR-TRUE'
        );
        // Control record: both flags false; mirror flow should leave it untouched.
        Product2 controlRecord = new Product2(
            Name = 'PMH-Mirror-Control',
            IsActive = false,
            Is_Active_HML__c = false,
            SAP_Product_Id__c = 'TEST-MIRROR-CTRL'
        );

        Test.startTest();
        insert new List<Product2>{ mirrorTarget, controlRecord };
        Test.stopTest();

        Product2 mirrored = [SELECT Id, IsActive, Is_Active_HML__c FROM Product2 WHERE Id = :mirrorTarget.Id];
        Product2 control = [SELECT Id, IsActive, Is_Active_HML__c FROM Product2 WHERE Id = :controlRecord.Id];

        System.assertEquals(true, mirrored.IsActive,
            'Mirror flow must set IsActive=true when Is_Active_HML__c=true diverges from IsActive=false.');
        System.assertEquals(false, control.IsActive,
            'Control record (both flags false) must remain IsActive=false; proves the assertion bites.');
    }

    @IsTest
    static void testInsertActiveFalse() {
        Product2 p = buildProduct('P-Inactive', false);

        Test.startTest();
        insert p;
        Test.stopTest();

        Product2 reloaded = [
            SELECT Id, IsActive, Is_Active_HML__c
            FROM Product2
            WHERE Id = :p.Id
            LIMIT 1
        ];
        System.assertEquals(false, reloaded.Is_Active_HML__c, 'HML flag should persist as false');
        System.assertEquals(false, reloaded.IsActive, 'Flow must mirror HML=false to IsActive on insert');
    }

    @IsTest
    static void testBulkInsertMixed() {
        List<Product2> products = new List<Product2>();
        for (Integer i = 0; i < 200; i++) {
            Boolean active = Math.mod(i, 2) == 0;
            products.add(new Product2(
                Name = 'Bulk-' + i,
                Is_Active_HML__c = active,
                SAP_Product_Id__c = 'TEST-BULK-' + i
            ));
        }

        Test.startTest();
        insert products;
        Test.stopTest();

        Map<Id, Product2> reloaded = new Map<Id, Product2>([
            SELECT Id, IsActive, Is_Active_HML__c
            FROM Product2
            WHERE Id IN :products
        ]);
        System.assertEquals(200, reloaded.size(), 'All 200 bulk products should be persisted');
        for (Product2 p : reloaded.values()) {
            System.assertEquals(
                p.Is_Active_HML__c,
                p.IsActive,
                'Flow must mirror Is_Active_HML__c to IsActive for every bulk record'
            );
        }
    }

    @IsTest
    static void testUpdateFlipsActive() {
        Product2 p = buildProduct('P-Flip', true);
        insert p;

        Product2 pre = [SELECT Id, IsActive FROM Product2 WHERE Id = :p.Id LIMIT 1];
        System.assertEquals(true, pre.IsActive, 'Baseline: product starts active after insert');

        Test.startTest();
        p.Is_Active_HML__c = false;
        update p;
        Test.stopTest();

        Product2 post = [SELECT Id, IsActive, Is_Active_HML__c FROM Product2 WHERE Id = :p.Id LIMIT 1];
        System.assertEquals(false, post.Is_Active_HML__c, 'HML flag must persist as false after update');
        System.assertEquals(false, post.IsActive, 'Flow must mirror HML=false to IsActive on update');
    }

    @IsTest
    static void testManualIsActiveOverridden() {
        // Operator explicitly sets IsActive=true while the SAP-driven HML flag is false.
        // The flow is authoritative and should drive IsActive back to false.
        Product2 p = new Product2(
            Name = 'P-Override',
            IsActive = true,
            Is_Active_HML__c = false,
            SAP_Product_Id__c = 'TEST-OVERRIDE'
        );

        Test.startTest();
        insert p;
        Test.stopTest();

        Product2 reloaded = [
            SELECT Id, IsActive, Is_Active_HML__c
            FROM Product2
            WHERE Id = :p.Id
            LIMIT 1
        ];
        System.assertEquals(false, reloaded.Is_Active_HML__c, 'HML flag stays false as supplied');
        System.assertEquals(false, reloaded.IsActive, 'Flow must override manual IsActive=true when HML=false');
    }
}
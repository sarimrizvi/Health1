/**
 * SampleRequestTriggerHandlerTest
 *
 * Smoke coverage for the Sample_Request__c trigger skeleton and the
 * Max-3-Units validation rule on Sample_Item__c. Real behaviour tests
 * arrive with S2-SRA-02 when SampleInventoryService exists.
 *
 * Introduced by slice S2-SRA-01.
 */
@IsTest
private class SampleRequestTriggerHandlerTest {

    private static Id rtId(String dev) {
        return Schema.SObjectType.Sample_Request__c
            .getRecordTypeInfosByDeveloperName()
            .get(dev)
            .getRecordTypeId();
    }

    @IsTest
    static void insertAndUpdate_fireTriggerWithoutError() {
        Sample_Request__c sr = new Sample_Request__c(
            RecordTypeId    = rtId('Domestic_AS_Sample_Request'),
            Requested_Date__c = Date.today(),
            Status__c       = 'Draft'
        );

        Test.startTest();
        insert sr;
        TriggerContext.reset();
        sr.Status__c = 'Pending for Approval';
        update sr;
        Test.stopTest();

        Sample_Request__c reloaded = [SELECT Id, Status__c FROM Sample_Request__c WHERE Id = :sr.Id];
        System.assertEquals('Pending for Approval', reloaded.Status__c,
            'Trigger skeleton must not interfere with normal DML');
    }

    @IsTest
    static void maxThreeUnits_blocksDomesticLineOverThree() {
        Sample_Request__c sr = new Sample_Request__c(
            RecordTypeId    = rtId('Domestic_AS_Sample_Request'),
            Requested_Date__c = Date.today(),
            Status__c       = 'Draft'
        );
        insert sr;

        Account hospital = new Account(Name = 'Fixture Hospital');
        insert hospital;
        Contact doctor = new Contact(
            LastName = 'Fixture Doctor',
            AccountId = hospital.Id,
            Email = 'doctor@healthium.invalid'
        );
        insert doctor;
        Product2 prod = new Product2(Name = 'Sample SKU', IsActive = true);
        insert prod;

        Sample_Item__c line = new Sample_Item__c(
            Sample_Request__c        = sr.Id,
            Product__c               = prod.Id,
            Requested_Quantity__c    = 4,
            Requested_For_Contact__c = doctor.Id,
            Requested_For_Account__c = hospital.Id
        );

        Test.startTest();
        try {
            insert line;
            System.assert(false, 'Domestic line with qty=4 should be blocked by Max-3 VR');
        } catch (DmlException e) {
            System.assert(
                e.getMessage().contains('cannot exceed 3'),
                'VR message must mention the 3-unit cap; actual: ' + e.getMessage()
            );
        }
        Test.stopTest();
    }

    @IsTest
    static void maxThreeUnits_allowsIbLineOverThree() {
        Sample_Request__c sr = new Sample_Request__c(
            RecordTypeId    = rtId('IB_Sample_Request'),
            Requested_Date__c = Date.today(),
            Status__c       = 'Draft'
        );
        insert sr;

        Account hospital = new Account(Name = 'IB Fixture');
        insert hospital;
        Contact doctor = new Contact(
            LastName = 'IB Doctor',
            AccountId = hospital.Id,
            Email = 'ib.doctor@healthium.invalid'
        );
        insert doctor;
        Product2 prod = new Product2(Name = 'IB SKU', IsActive = true);
        insert prod;

        Sample_Item__c line = new Sample_Item__c(
            Sample_Request__c        = sr.Id,
            Product__c               = prod.Id,
            Requested_Quantity__c    = 25,
            Requested_For_Contact__c = doctor.Id,
            Requested_For_Account__c = hospital.Id
        );

        Test.startTest();
        insert line;  // must NOT throw
        Test.stopTest();

        Sample_Item__c reloaded = [SELECT Id, Requested_Quantity__c FROM Sample_Item__c WHERE Id = :line.Id];
        System.assertEquals(25, reloaded.Requested_Quantity__c,
            'IB record type must allow uncapped quantities');
    }

    @IsTest
    static void dispatchTransition_creditsRepInventory() {
        // Pending-for-Dispatch -> In-Transit transition should credit the rep's
        // Rep_Sample_Inventory__c for each Sample_Item__c (product, qty).
        Sample_Request__c sr = new Sample_Request__c(
            RecordTypeId      = rtId('IB_Sample_Request'),  // IB lifts the 3-unit cap so we can test qty>3
            Requested_Date__c = Date.today(),
            Status__c         = 'Draft',
            Request_Raised_By__c = UserInfo.getUserId()
        );
        insert sr;

        Account hospital = new Account(Name = 'Dispatch Fixture');
        insert hospital;
        Contact doctor = new Contact(LastName = 'Dispatch Doctor', AccountId = hospital.Id, Email = 'd@d.invalid');
        insert doctor;
        Product2 prod = new Product2(Name = 'Dispatch SKU', IsActive = true);
        insert prod;

        insert new Sample_Item__c(
            Sample_Request__c        = sr.Id,
            Product__c               = prod.Id,
            Requested_Quantity__c    = 5,
            Requested_For_Contact__c = doctor.Id,
            Requested_For_Account__c = hospital.Id
        );

        // Walk the request through to In-Transit. Each update is its own
        // transaction-level pass, so reset the recursion guard between them.
        sr.Status__c = 'Pending for Approval'; update sr; TriggerContext.reset();
        sr.Status__c = 'Pending for Dispatch'; update sr; TriggerContext.reset();

        Test.startTest();
        sr.Status__c = 'In Transit';
        update sr;
        Test.stopTest();

        List<Rep_Sample_Inventory__c> ledger = [
            SELECT Rep__c, Product__c, Balance__c
            FROM Rep_Sample_Inventory__c
            WHERE Rep__c = :UserInfo.getUserId() AND Product__c = :prod.Id
        ];
        System.assertEquals(1, ledger.size(), 'One ledger row expected for (rep, product)');
        System.assertEquals(5, ledger[0].Balance__c, 'Balance should equal the dispatched quantity');
    }

    @IsTest
    static void nonDispatchTransition_doesNotMoveInventory() {
        // Status changes that aren't Pending-for-Dispatch -> In-Transit should leave the ledger alone.
        Sample_Request__c sr = new Sample_Request__c(
            RecordTypeId      = rtId('Domestic_AS_Sample_Request'),
            Requested_Date__c = Date.today(),
            Status__c         = 'Draft',
            Request_Raised_By__c = UserInfo.getUserId()
        );
        insert sr;

        Test.startTest();
        sr.Status__c = 'Pending for Approval';
        update sr;
        Test.stopTest();

        Integer ledgerRows = [SELECT count() FROM Rep_Sample_Inventory__c WHERE Rep__c = :UserInfo.getUserId()];
        System.assertEquals(0, ledgerRows, 'Draft -> Pending for Approval must not touch the ledger');
    }

    @IsTest
    static void rollups_aggregateAcrossLineItems() {
        Sample_Request__c sr = new Sample_Request__c(
            RecordTypeId    = rtId('Domestic_AS_Sample_Request'),
            Requested_Date__c = Date.today(),
            Status__c       = 'Draft'
        );
        insert sr;

        Account hospital = new Account(Name = 'Rollup Fixture');
        insert hospital;
        Contact doctor = new Contact(
            LastName = 'Rollup Doctor',
            AccountId = hospital.Id,
            Email = 'rollup.doctor@healthium.invalid'
        );
        insert doctor;
        Product2 prod = new Product2(Name = 'Rollup SKU', IsActive = true);
        insert prod;

        insert new List<Sample_Item__c>{
            new Sample_Item__c(
                Sample_Request__c        = sr.Id,
                Product__c               = prod.Id,
                Requested_Quantity__c    = 2,
                List_Price__c            = 100,
                Requested_For_Contact__c = doctor.Id,
                Requested_For_Account__c = hospital.Id
            ),
            new Sample_Item__c(
                Sample_Request__c        = sr.Id,
                Product__c               = prod.Id,
                Requested_Quantity__c    = 3,
                List_Price__c            = 50,
                Requested_For_Contact__c = doctor.Id,
                Requested_For_Account__c = hospital.Id
            )
        };

        Sample_Request__c reloaded = [
            SELECT Id, Total_Qty_Requested__c, Total_Value_Requested__c
            FROM Sample_Request__c WHERE Id = :sr.Id
        ];
        System.assertEquals(5, reloaded.Total_Qty_Requested__c, 'Qty rollup = 2 + 3');
        System.assertEquals(350, reloaded.Total_Value_Requested__c, 'Value rollup = 200 + 150');
    }
}
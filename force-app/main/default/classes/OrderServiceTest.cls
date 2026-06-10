/**
 * OrderServiceTest
 *
 * Covers OrderService.submitToSap + OrderSubmitBatch end-to-end against
 * the SapHttpMock. No live callouts.
 *
 * Introduced by slice S2-POM-03b.
 */
@IsTest
private class OrderServiceTest {

    private static Id orderRtId() {
        return Schema.SObjectType.Order
            .getRecordTypeInfosByDeveloperName()
            .get('Domestic_AS_Order')
            .getRecordTypeId();
    }

    /** Create one Account + one approved Order + attach a stub mock. */
    private static Order fixtureOrder() {
        Account acc = new Account(Name = 'Fixture Account');
        insert acc;

        // Pricebook2Id = the standard Pricebook is required if the Order
        // has OrderItems; we skip items in this test so only Account,
        // EffectiveDate, Status are required.
        Order o = new Order(
            RecordTypeId        = orderRtId(),
            AccountId           = acc.Id,
            EffectiveDate       = Date.today(),
            Status              = 'Draft',
            Order_Status__c     = 'Approved',
            Discount_Tier__c    = 'Standard'
        );
        insert o;
        return [
            SELECT Id, OrderNumber, AccountId, EffectiveDate, Status,
                   Customer_PO_Number__c, Bill_To_Account__c,
                   Bill_For_Account__c, Discount_Tier__c,
                   Order_Status__c, SAP_Order_Reference__c, TotalAmount
            FROM Order WHERE Id = :o.Id
        ];
    }

    // -------------------------------------------------------------------
    // OrderService.submitToSap
    // -------------------------------------------------------------------

    @IsTest
    static void submit_success_returnsSapReference() {
        Test.setMock(HttpCalloutMock.class,
            new SapHttpMock(200, '{"orderRef":"SAP-12345"}'));
        Order o = fixtureOrder();

        Test.startTest();
        OrderService.SubmitResult r = OrderService.submitToSap(o);
        Test.stopTest();

        System.assertEquals(true, r.success,
            'submit must succeed; errorMessage=' + r.errorMessage);
        System.assertEquals('SAP-12345', r.sapReference);
        System.assertEquals(o.Id, r.orderId);
    }

    @IsTest
    static void submit_acceptsAlternateResponseKey() {
        Test.setMock(HttpCalloutMock.class,
            new SapHttpMock(200, '{"sapOrderReference":"SAP-Alt-9"}'));
        Order o = fixtureOrder();

        Test.startTest();
        OrderService.SubmitResult r = OrderService.submitToSap(o);
        Test.stopTest();

        System.assertEquals(true, r.success);
        System.assertEquals('SAP-Alt-9', r.sapReference);
    }

    @IsTest
    static void submit_200WithMissingRef_isFailure() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(200, '{"unrelated":"x"}'));
        Order o = fixtureOrder();

        Test.startTest();
        OrderService.SubmitResult r = OrderService.submitToSap(o);
        Test.stopTest();

        System.assertEquals(false, r.success);
        System.assert(r.errorMessage.contains('missing orderRef'),
            'Missing-ref message must surface; got: ' + r.errorMessage);
    }

    @IsTest
    static void submit_5xxResponse_surfacesTransientError() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(503, 'Service Unavailable'));
        Order o = fixtureOrder();

        Test.startTest();
        OrderService.SubmitResult r = OrderService.submitToSap(o);
        Test.stopTest();

        System.assertEquals(false, r.success);
        System.assertNotEquals(null, r.errorMessage,
            'Failure must populate errorMessage');
    }

    @IsTest
    static void submit_nullOrder_returnsFailureNoThrow() {
        Test.startTest();
        OrderService.SubmitResult r = OrderService.submitToSap(null);
        Test.stopTest();
        System.assertEquals(false, r.success);
        System.assert(r.errorMessage.contains('null'));
    }

    @IsTest
    static void submit_orderWithoutId_returnsFailure() {
        Test.startTest();
        OrderService.SubmitResult r = OrderService.submitToSap(new Order());
        Test.stopTest();
        System.assertEquals(false, r.success);
    }

    // -------------------------------------------------------------------
    // Selector
    // -------------------------------------------------------------------

    @IsTest
    static void selector_findReadyToSubmit_filtersByStatusAndRef() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(200, '{"orderRef":"X"}'));
        Order pending  = fixtureOrder();                       // Approved + no ref → included
        Order alreadyPushed = fixtureOrder();
        alreadyPushed.SAP_Order_Reference__c = 'SAP-OLD';
        update alreadyPushed;                                  // Approved + ref → excluded

        Test.startTest();
        List<Order> rows = OrderSelector.findReadyToSubmit(200);
        Test.stopTest();

        Set<Id> ids = new Set<Id>();
        for (Order o : rows) ids.add(o.Id);
        System.assert(ids.contains(pending.Id),  'Approved + no-ref must be returned');
        System.assert(!ids.contains(alreadyPushed.Id),
            'Approved + existing-ref must be excluded');
    }

    @IsTest
    static void selector_byId_returnsOrder() {
        Order o = fixtureOrder();
        Test.startTest();
        Order fetched = OrderSelector.byId(o.Id);
        Test.stopTest();
        System.assertEquals(o.Id, fetched.Id);
    }

    // -------------------------------------------------------------------
    // OrderSubmitBatch end-to-end
    // -------------------------------------------------------------------

    @IsTest
    static void batch_pushesApprovedOrdersAndStampsReference() {
        Test.setMock(HttpCalloutMock.class,
            new SapHttpMock(200, '{"orderRef":"SAP-BATCH-1"}'));
        Order o = fixtureOrder();

        Test.startTest();
        Database.executeBatch(new OrderSubmitBatch(), 1);
        Test.stopTest();

        Order reloaded = [
            SELECT SAP_Order_Reference__c, Order_Status__c
            FROM Order WHERE Id = :o.Id
        ];
        System.assertEquals('SAP-BATCH-1', reloaded.SAP_Order_Reference__c,
            'Batch must stamp SAP_Order_Reference__c from the mock response');
        System.assertEquals('Pushed to SAP', reloaded.Order_Status__c,
            'Batch must flip Order_Status__c on success');
    }

    @IsTest
    static void batch_transientFailure_leavesRowUnpushed() {
        Test.setMock(HttpCalloutMock.class, new SapHttpMock(503, 'Service Unavailable'));
        Order o = fixtureOrder();

        Test.startTest();
        Database.executeBatch(new OrderSubmitBatch(), 1);
        Test.stopTest();

        Order reloaded = [
            SELECT SAP_Order_Reference__c, Order_Status__c
            FROM Order WHERE Id = :o.Id
        ];
        System.assertEquals(null, reloaded.SAP_Order_Reference__c,
            'Failed push must NOT stamp a reference');
        System.assertEquals('Approved', reloaded.Order_Status__c,
            'Failed push must leave status as Approved for the next retry');
    }

    @IsTest
    static void schedulable_registers() {
        Test.startTest();
        String jobId = System.schedule(
            'Test Order Submit',
            '0 0 * * * ?',
            new OrderSubmitBatch()
        );
        Test.stopTest();
        System.assertNotEquals(null, jobId);
    }
}
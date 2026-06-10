/**
 * OrderSelector
 *
 * Selector for Order queries used by OrderService + OrderSubmitBatch.
 * Keeps SOQL concentrated so a single place owns field lists that might
 * change as the Order schema grows.
 *
 * Introduced by slice S2-POM-03b.
 */
public with sharing class OrderSelector {

    /** Fields fetched for SAP-submit. Kept as a constant so tests and batch agree. */
    @TestVisible
    private static final String READY_SELECT =
        'SELECT Id, OrderNumber, AccountId, EffectiveDate, Status, '
      + 'Customer_PO_Number__c, Bill_To_Account__c, Bill_For_Account__c, '
      + 'Order_Status__c, Discount_Tier__c, SAP_Order_Reference__c, TotalAmount '
      + 'FROM Order ';

    /**
     * Returns orders whose Order_Status__c = 'Approved' and that have not
     * yet been pushed to SAP (SAP_Order_Reference__c null).
     */
    public static List<Order> findReadyToSubmit(Integer limitRows) {
        Integer cap = (limitRows == null || limitRows <= 0) ? 200 : limitRows;
        return Database.query(
            READY_SELECT +
            'WHERE Order_Status__c = \'Approved\' ' +
            'AND SAP_Order_Reference__c = null ' +
            'ORDER BY CreatedDate ' +
            'LIMIT :cap'
        );
    }

    /** Single-record fetch for OrderService.submitToSap. */
    public static Order byId(Id orderId) {
        List<Order> rows = Database.query(
            READY_SELECT + 'WHERE Id = :orderId LIMIT 1'
        );
        return rows.isEmpty() ? null : rows[0];
    }
}
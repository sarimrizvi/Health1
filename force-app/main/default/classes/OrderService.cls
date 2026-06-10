/**
 * OrderService
 *
 * Submit-an-Order-to-SAP domain service. Introduced by slice S2-POM-03b
 * per BRD §9.1 stage 3: "Approved order pushed via REST API; SAP returns
 * reference number".
 *
 * Wraps the F-04 SapOrderAdapter skeleton with the Order-specific
 * payload shape + response parse. Calling code is expected to be either
 * {@link OrderSubmitBatch} (scheduled bulk) or an admin-triggered
 * "resubmit" button (future).
 *
 * Callout-after-DML caveat:
 *   Every `submitToSap` call executes an HTTP callout. Apex forbids
 *   callouts after DML in the same transaction. This service therefore
 *   returns a SubmitResult value; the caller is responsible for batching
 *   the resulting DML update at the end of the transaction. See
 *   OrderSubmitBatch.execute for the bulk-safe usage pattern.
 *
 * Activation:
 *   The underlying Named Credential (NC_SAP_*) is not yet provisioned —
 *   blocked on BR-S1-T2 SAP integration workshop. This class compiles
 *   and tests green via SapHttpMock; live callouts will return whatever
 *   the admin configures on the Named Credential.
 *
 * Sharing: `with sharing` so the submitting user's record visibility
 * applies to the Order read.
 */
public with sharing class OrderService {

    /** Default Named Credential — admin overrides via the admin handover page. */
    @TestVisible
    private static final String DEFAULT_NC = 'NC_SAP_Dev';

    /** Default endpoint path on the SAP side. */
    @TestVisible
    private static final String DEFAULT_ENDPOINT = '/sap/orders';

    /**
     * Result of submitting one order. Callers inspect `success` to decide
     * whether to stamp `SAP_Order_Reference__c` + flip `Order_Status__c`
     * on the live record.
     */
    public class SubmitResult {
        public Id       orderId;
        public Boolean  success;
        public String   sapReference;
        public String   errorMessage;

        public SubmitResult(Id orderId) {
            this.orderId = orderId;
            this.success = false;
        }
    }

    /**
     * Submit a single order to SAP. **Does NOT update the Order record.**
     * The caller is responsible for applying `sapReference` /
     * `Order_Status__c` mutations in a single post-callout DML.
     *
     * @param order The order to push. Must have Id set; other fields are
     *              used only if non-null (the DTO builder omits blanks).
     * @return A SubmitResult describing the outcome.
     */
    public static SubmitResult submitToSap(Order order) {
        SubmitResult result = new SubmitResult(order == null ? null : order.Id);
        if (order == null || order.Id == null) {
            result.errorMessage = 'Order or Order.Id is null';
            return result;
        }

        String payload = buildPayload(order);
        IntegrationDTO.IntegrationRequest req = new IntegrationDTO.IntegrationRequest();
        req.system_x        = 'SAP';
        req.namedCredential = DEFAULT_NC;
        req.endpoint        = DEFAULT_ENDPOINT;
        req.method          = 'POST';
        req.body            = payload;
        req.headers.put('Content-Type', 'application/json');

        try {
            IntegrationDTO.IntegrationResponse res = new SapOrderAdapter().execute(req);
            String sapRef = extractSapRef(res.body);
            if (String.isBlank(sapRef)) {
                result.errorMessage = 'SAP response missing orderRef: ' + res.body;
                return result;
            }
            result.success      = true;
            result.sapReference = sapRef;
            return result;
        } catch (IntegrationException ie) {
            result.errorMessage = ie.getMessage();
            return result;
        } catch (Exception e) {
            result.errorMessage = 'Unexpected: ' + e.getMessage();
            return result;
        }
    }

    /**
     * Serialise the order header + a minimal field set into the JSON body
     * SAP expects. The real field map is BR-S1-T2; this is the placeholder
     * shape so the pipeline wires end-to-end.
     */
    @TestVisible
    private static String buildPayload(Order order) {
        Map<String, Object> body = new Map<String, Object>{
            'orderNumber'      => order.OrderNumber,
            'accountId'        => String.valueOf(order.AccountId),
            'effectiveDate'    => String.valueOf(order.EffectiveDate),
            'customerPoNumber' => order.Customer_PO_Number__c,
            'billToAccountId'  => String.valueOf(order.Bill_To_Account__c),
            'billForAccountId' => String.valueOf(order.Bill_For_Account__c),
            'discountTier'     => order.Discount_Tier__c,
            'totalAmount'      => order.TotalAmount
        };
        return System.JSON.serialize(body);
    }

    /**
     * Pull the SAP reference out of the response body. Expects either
     * `{"orderRef":"..."}` or `{"sapOrderReference":"..."}` — the real
     * key arrives in BR-S1-T2; for now the parser accepts both.
     */
    @TestVisible
    private static String extractSapRef(String responseBody) {
        if (String.isBlank(responseBody)) {
            return null;
        }
        try {
            Map<String, Object> parsed =
                (Map<String, Object>) System.JSON.deserializeUntyped(responseBody);
            Object ref = parsed.get('orderRef');
            if (ref == null) {
                ref = parsed.get('sapOrderReference');
            }
            return (ref == null) ? null : String.valueOf(ref);
        } catch (Exception e) {
            return null;
        }
    }
}
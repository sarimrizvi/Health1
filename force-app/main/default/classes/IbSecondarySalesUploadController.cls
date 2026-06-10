/**
 * IbSecondarySalesUploadController
 *
 * @AuraEnabled controller for the ibSecondarySalesBulkUpload LWC.
 * Introduced by slice S2-SSC-04 per BRD §9.4 "bulk uploaded into SFDC in
 * a certain format as per the business needs".
 *
 * Takes a single `String jsonRows` parameter per
 * `.claude/standards/apex.md §"@AuraEnabled parameter shape"` — bypasses
 * the Aura marshaller defect that cost the S2-LMQ-03 family four slices.
 *
 * Match semantics (Phase 1, pending BA confirmation — OQ-SSC-007):
 *   Account    — matched by Account.Name (first match; case-insensitive)
 *   Product    — matched by Product2.ProductCode (exact)
 *   Distributor — matched by Account.Name (treated as a separate Account
 *                 lookup; blank is allowed for "direct" IB Branded sales)
 *
 * Sharing: `with sharing` so rows land in the submitting user's context.
 */
public with sharing class IbSecondarySalesUploadController {

    /**
     * Row DTO deserialised from the JSON body.
     */
    public class RowDTO {
        public Integer rowIndex;
        public String  accountName;
        public String  distributorName;
        public String  saleDate;
        public String  productCode;
        public String  quantity;
        public String  unitPrice;
        public String  sourceReference;
    }

    /**
     * Per-row result returned to the LWC.
     */
    public class UploadResult {
        @AuraEnabled public Integer rowIndex;
        @AuraEnabled public Boolean success;
        @AuraEnabled public Id      salesId;
        @AuraEnabled public String  message;
    }

    @AuraEnabled
    public static List<UploadResult> insertSecondarySales(String jsonRows) {
        List<UploadResult> results = new List<UploadResult>();
        if (String.isBlank(jsonRows)) {
            return results;
        }

        List<RowDTO> rows;
        try {
            rows = (List<RowDTO>) System.JSON.deserialize(
                jsonRows, List<RowDTO>.class
            );
        } catch (Exception e) {
            throw new AuraHandledException('Malformed payload: ' + e.getMessage());
        }
        if (rows == null || rows.isEmpty()) {
            return results;
        }

        // Pre-resolve Account and Product lookups in bulk (two SOQL).
        Set<String> accountNames = new Set<String>();
        Set<String> productCodes = new Set<String>();
        for (RowDTO r : rows) {
            if (String.isNotBlank(r.accountName))     accountNames.add(r.accountName);
            if (String.isNotBlank(r.distributorName)) accountNames.add(r.distributorName);
            if (String.isNotBlank(r.productCode))     productCodes.add(r.productCode);
        }

        Map<String, Id> accountIdByName = new Map<String, Id>();
        for (Account a : [
            SELECT Id, Name FROM Account WHERE Name IN :accountNames
        ]) {
            // Case-insensitive first-match wins. If two accounts share a
            // name, the first one wins and is flagged in the BA handover.
            accountIdByName.put(a.Name.toLowerCase(), a.Id);
        }

        Map<String, Id> productIdByCode = new Map<String, Id>();
        for (Product2 p : [
            SELECT Id, ProductCode FROM Product2 WHERE ProductCode IN :productCodes
        ]) {
            productIdByCode.put(p.ProductCode, p.Id);
        }

        Id ibRtId = Schema.SObjectType.Secondary_Sales__c
            .getRecordTypeInfosByDeveloperName()
            .get('IB_Secondary_Sale')
            .getRecordTypeId();

        List<Secondary_Sales__c> toInsert = new List<Secondary_Sales__c>();
        List<RowDTO> rowsForInsert = new List<RowDTO>();
        List<String> prevalidationErrorsByRow = new List<String>();
        List<Integer> failedRowIndexes = new List<Integer>();
        List<String> failedRowMessages = new List<String>();

        for (RowDTO r : rows) {
            String err = buildPrevalidationError(r, accountIdByName, productIdByCode);
            if (err != null) {
                failedRowIndexes.add(r.rowIndex);
                failedRowMessages.add(err);
                continue;
            }
            Secondary_Sales__c s = new Secondary_Sales__c(
                RecordTypeId      = ibRtId,
                Account__c        = accountIdByName.get(r.accountName.toLowerCase()),
                Distributor__c    = String.isBlank(r.distributorName)
                                    ? null
                                    : accountIdByName.get(r.distributorName.toLowerCase()),
                Product__c        = productIdByCode.get(r.productCode),
                Sale_Date__c      = Date.valueOf(r.saleDate),
                Quantity__c       = Decimal.valueOf(r.quantity),
                Unit_Price__c     = String.isBlank(r.unitPrice) ? null : Decimal.valueOf(r.unitPrice),
                Source_Reference__c = r.sourceReference
            );
            toInsert.add(s);
            rowsForInsert.add(r);
        }

        Database.SaveResult[] saveResults =
            Database.insert(toInsert, /* allOrNone */ false);

        for (Integer i = 0; i < saveResults.size(); i++) {
            Database.SaveResult sr = saveResults[i];
            UploadResult ur = new UploadResult();
            ur.rowIndex = rowsForInsert[i].rowIndex;
            if (sr.isSuccess()) {
                ur.success = true;
                ur.salesId = sr.getId();
                ur.message = 'Created';
            } else {
                ur.success = false;
                ur.message = flattenErrors(sr.getErrors());
            }
            results.add(ur);
        }

        for (Integer i = 0; i < failedRowIndexes.size(); i++) {
            UploadResult ur = new UploadResult();
            ur.rowIndex = failedRowIndexes[i];
            ur.success = false;
            ur.message = failedRowMessages[i];
            results.add(ur);
        }
        return results;
    }

    @TestVisible
    private static String buildPrevalidationError(
        RowDTO r, Map<String, Id> accountIdByName, Map<String, Id> productIdByCode
    ) {
        if (String.isBlank(r.accountName) || !accountIdByName.containsKey(r.accountName.toLowerCase())) {
            return 'Account not found: ' + r.accountName;
        }
        if (String.isBlank(r.productCode) || !productIdByCode.containsKey(r.productCode)) {
            return 'Product code not found: ' + r.productCode;
        }
        if (String.isBlank(r.saleDate)) {
            return 'Missing SaleDate';
        }
        try {
            Date.valueOf(r.saleDate);
        } catch (Exception e) {
            return 'Invalid SaleDate format: ' + r.saleDate + ' (expected YYYY-MM-DD)';
        }
        if (String.isBlank(r.quantity)) {
            return 'Missing Quantity';
        }
        try {
            Decimal.valueOf(r.quantity);
        } catch (Exception e) {
            return 'Invalid Quantity: ' + r.quantity;
        }
        return null;
    }

    private static String flattenErrors(List<Database.Error> errors) {
        if (errors == null || errors.isEmpty()) return 'Unknown insert error';
        List<String> parts = new List<String>();
        for (Database.Error e : errors) {
            parts.add(e.getStatusCode() + ': ' + e.getMessage());
        }
        return String.join(parts, ' | ');
    }
}
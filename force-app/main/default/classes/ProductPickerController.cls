/**
 * ProductPickerController
 *
 * Apex controller for the opportunityProductPicker LWC. Powers the
 * cascading Vertical → Division → Category → SKU picker for adding
 * Opportunity Product line items per IB-OPP-003 (Wave 5).
 *
 * Patterns mirror IbCustomer360Controller — primitive parameters in,
 * DTO outbound, `with sharing`, cacheable wires for read methods.
 *
 * Method shape:
 *   - getDivisions(vertical)            → List<String>
 *   - getCategories(vertical, division) → List<String>
 *   - getProducts(vertical, div, cat)   → List<ProductPickerOptionDTO>
 *   - addProductToOpportunity(...)      → @AuraEnabled (NOT cacheable — DML)
 *
 * The picker queries Product2 directly (no Pricebook2 dependency for
 * the SKU list — UnitPrice is captured separately via the LWC input
 * because IB pricebook seed data is sparse).
 */
public with sharing class ProductPickerController {

    @AuraEnabled(cacheable=true)
    public static List<String> getDivisions(String vertical) {
        Set<String> distinctDivisions = new Set<String>();
        if (String.isBlank(vertical)) {
            return new List<String>();
        }
        for (Product2 p : [
            SELECT Division__c
            FROM Product2
            WHERE Vertical__c = :vertical
              AND Division__c != null
              AND IsActive = true
            LIMIT 2000
        ]) {
            distinctDivisions.add(p.Division__c);
        }
        List<String> out = new List<String>(distinctDivisions);
        out.sort();
        return out;
    }

    @AuraEnabled(cacheable=true)
    public static List<String> getCategories(String vertical, String division) {
        Set<String> distinctCategories = new Set<String>();
        if (String.isBlank(vertical) || String.isBlank(division)) {
            return new List<String>();
        }
        for (Product2 p : [
            SELECT Category__c
            FROM Product2
            WHERE Vertical__c = :vertical
              AND Division__c = :division
              AND Category__c != null
              AND IsActive = true
            LIMIT 2000
        ]) {
            distinctCategories.add(p.Category__c);
        }
        List<String> out = new List<String>(distinctCategories);
        out.sort();
        return out;
    }

    @AuraEnabled(cacheable=true)
    public static List<ProductPickerOptionDTO> getProducts(String vertical, String division, String category) {
        List<ProductPickerOptionDTO> out = new List<ProductPickerOptionDTO>();
        if (String.isBlank(vertical) || String.isBlank(division) || String.isBlank(category)) {
            return out;
        }
        for (Product2 p : [
            SELECT Id, Name, ProductCode, Sub_Category_Picklist__c, MRP__c
            FROM Product2
            WHERE Vertical__c = :vertical
              AND Division__c = :division
              AND Category__c = :category
              AND IsActive = true
            ORDER BY Name ASC
            LIMIT 200
        ]) {
            ProductPickerOptionDTO d = new ProductPickerOptionDTO();
            d.id = p.Id;
            d.name = p.Name;
            d.productCode = p.ProductCode;
            d.subCategory = p.Sub_Category_Picklist__c;
            d.mrp = p.MRP__c;
            out.add(d);
        }
        return out;
    }

    /**
     * Adds an OpportunityLineItem via Opp's standard Pricebook entry,
     * AND stamps SKU_Code__c + SKU_Name__c on the Opportunity itself.
     * Returns the new OLI Id.
     *
     * Uses standard pricebook because IB-specific pricebook is W4
     * (paused — multi-currency decision pending). Falls back to MRP
     * if no pricebook entry exists for the standard pricebook.
     */
    @AuraEnabled
    public static Id addProductToOpportunity(
        Id opportunityId,
        Id productId,
        Decimal quantity,
        Decimal unitPrice
    ) {
        if (opportunityId == null || productId == null) {
            throw new AuraHandledException('Opportunity Id and Product Id are required.');
        }
        if (quantity == null || quantity <= 0) {
            throw new AuraHandledException('Quantity must be greater than zero.');
        }
        if (unitPrice == null || unitPrice < 0) {
            throw new AuraHandledException('Unit Price cannot be negative.');
        }

        // Resolve the standard Pricebook Id. In tests Salesforce hides the
        // standard pricebook from SOQL — Test.getStandardPricebookId() is the
        // documented escape hatch. Fall back to it when SOQL returns nothing.
        Id stdPbId;
        for (Pricebook2 pb : [
            SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1
        ]) {
            stdPbId = pb.Id;
        }
        if (stdPbId == null && Test.isRunningTest()) {
            stdPbId = Test.getStandardPricebookId();
        }
        if (stdPbId == null) {
            throw new AuraHandledException('Standard Pricebook not found.');
        }

        Id pbeId;
        for (PricebookEntry pbe : [
            SELECT Id
            FROM PricebookEntry
            WHERE Pricebook2Id = :stdPbId
              AND Product2Id = :productId
              AND IsActive = true
            LIMIT 1
        ]) {
            pbeId = pbe.Id;
        }
        if (pbeId == null) {
            // Auto-create a standard pricebook entry so the OLI insert succeeds.
            PricebookEntry newPbe = new PricebookEntry(
                Pricebook2Id = stdPbId,
                Product2Id = productId,
                UnitPrice = unitPrice,
                IsActive = true,
                UseStandardPrice = false
            );
            insert newPbe;
            pbeId = newPbe.Id;
        }

        // Ensure the Opp uses the standard pricebook (required for OLI
        // insert when no other pricebook is set).
        Opportunity opp;
        for (Opportunity o : [
            SELECT Id, Pricebook2Id FROM Opportunity WHERE Id = :opportunityId LIMIT 1
        ]) {
            opp = o;
        }
        if (opp == null) {
            throw new AuraHandledException('Opportunity not found.');
        }
        if (opp.Pricebook2Id == null) {
            opp.Pricebook2Id = stdPbId;
            update opp;
        }

        OpportunityLineItem oli = new OpportunityLineItem(
            OpportunityId = opportunityId,
            PricebookEntryId = pbeId,
            Quantity = quantity,
            UnitPrice = unitPrice
        );
        insert oli;

        // Stamp SKU_Code and SKU_Name on the Opp from the chosen Product2.
        Product2 src;
        for (Product2 p : [
            SELECT Id, Name, ProductCode FROM Product2 WHERE Id = :productId LIMIT 1
        ]) {
            src = p;
        }
        if (src != null) {
            update new Opportunity(
                Id = opportunityId,
                SKU_Code__c = src.ProductCode,
                SKU_Name__c = src.Name
            );
        }

        return oli.Id;
    }
}
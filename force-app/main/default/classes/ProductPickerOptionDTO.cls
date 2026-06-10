/**
 * ProductPickerOptionDTO
 *
 * Outbound DTO for the opportunityProductPicker LWC's product
 * dropdown — one row per Product2 matching the cascading filter.
 */
public class ProductPickerOptionDTO {
    @AuraEnabled public Id      id;
    @AuraEnabled public String  name;
    @AuraEnabled public String  productCode;
    @AuraEnabled public String  subCategory;
    @AuraEnabled public Decimal mrp;
}
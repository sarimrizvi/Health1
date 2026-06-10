/**
 * BrandRegistrationDTO
 *
 * Outbound DTO for ibCustomer360Panel Section 3 (Product Registration
 * Matrix). Top-level per the team convention — deserialises robustly
 * even though it only ships as a return type.
 */
public class BrandRegistrationDTO {
    @AuraEnabled public String  division;
    @AuraEnabled public String  status;
    @AuraEnabled public Date    expiryDate;
    @AuraEnabled public String  notes;
}
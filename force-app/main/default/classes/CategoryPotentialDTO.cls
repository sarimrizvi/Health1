/**
 * CategoryPotentialDTO
 *
 * Outbound DTO for Customer 360 Section 3 (AsCustomer360Controller).
 * Top-level (not controller-nested) so deserialisation is robust even
 * though it ships only as a return type. All fields @AuraEnabled public.
 */
public class CategoryPotentialDTO {
    @AuraEnabled public Id id;
    @AuraEnabled public String surgeryType;
    @AuraEnabled public Decimal annualPotential;
    @AuraEnabled public Decimal numberOfSurgeries;
}
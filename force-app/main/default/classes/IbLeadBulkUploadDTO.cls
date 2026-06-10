/**
 * IbLeadBulkUploadDTO
 *
 * Per-row payload sent from the ibLeadBulkUpload LWC to
 * IbLeadBulkUploadController.insertLeads. Field names use camelCase to
 * match the JSON keys the LWC emits.
 *
 * Top-level (not inner) because Aura / LWC @AuraEnabled parameter
 * deserialisation silently drops all fields when the parameter type is
 * a controller-nested inner class. Promoting the DTO to its own
 * top-level class is the documented workaround and was the root cause
 * of the 2026-04-15 UAT defect on S2-LMQ-03 (see
 * docs/decisions/S2-LMQ-03.3-bulk-upload-dto-toplevel.md).
 */
public class IbLeadBulkUploadDTO {
    @AuraEnabled public Integer rowIndex;
    @AuraEnabled public String firstName;
    @AuraEnabled public String lastName;
    @AuraEnabled public String company;
    @AuraEnabled public String email;
    @AuraEnabled public String phone;
    @AuraEnabled public String country;
    @AuraEnabled public String theme;
}
/**
 * IbLeadBulkUploadResultDTO
 *
 * Per-row result returned from IbLeadBulkUploadController.insertLeads
 * to the ibLeadBulkUpload LWC. Top-level (not inner) for the same
 * reason as IbLeadBulkUploadDTO — see that class's header comment and
 * docs/decisions/S2-LMQ-03.3-bulk-upload-dto-toplevel.md.
 */
public class IbLeadBulkUploadResultDTO {
    @AuraEnabled public Integer rowIndex;
    @AuraEnabled public Boolean success;
    @AuraEnabled public String message;
    @AuraEnabled public String leadId;
}
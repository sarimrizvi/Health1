/**
 * IbLeadBulkUploadController
 *
 * Apex controller for the ibLeadBulkUpload LWC. Bulk-inserts Leads
 * with allOrNone=false and returns per-row results so the LWC can
 * surface per-row errors.
 *
 * Signature note (S2-LMQ-03.4)
 * ---------------------------
 * `insertLeads` takes a single `String jsonRows` parameter rather than
 * `List<IbLeadBulkUploadDTO>`. Two earlier attempts at fixing the
 * 2026-04-15 UAT defect failed because Salesforce's Aura `@AuraEnabled`
 * parameter marshaller silently drops every field of a class-typed
 * parameter in this org — the behaviour is identical whether the DTO
 * is an inner class or a top-level class. By taking a `String`, Aura
 * only has to pass a scalar through untouched, and the controller
 * deserialises it itself via `System.JSON.deserialize`, which we
 * proved works correctly via anonymous Apex on 2026-04-15 (Lead ids
 * 00QBh00000G12JV/W/X, rolled back). Do not revert to a typed
 * List<DTO> parameter without first adding an LWC Jest test that
 * actually round-trips through the Aura marshaller. See
 * docs/decisions/S2-LMQ-03.4-bulk-upload-string-payload.md.
 *
 * The insert fires the LeadTrigger which delegates to
 * LeadAssignmentService — the routing infrastructure is already in
 * place from S2-LMQ-02. This controller adds NO routing logic of its
 * own.
 *
 * Sharing
 * -------
 * Declared `with sharing` so the bulk insert honours the invoking
 * user's record visibility per `.claude/standards/security.md`.
 */
public with sharing class IbLeadBulkUploadController {

    /**
     * Bulk-inserts the supplied rows. Uses Database.insert with
     * allOrNone=false so a single bad row does not abort the batch.
     * Returns one result per input row, in the same order.
     *
     * @param jsonRows A JSON-serialised `List<IbLeadBulkUploadDTO>`.
     *                 Null or empty-string input returns an empty
     *                 result list. Malformed JSON surfaces as an
     *                 AuraHandledException so the LWC can display it.
     */
    @AuraEnabled
    public static List<IbLeadBulkUploadResultDTO> insertLeads(String jsonRows) {
        List<IbLeadBulkUploadResultDTO> results = new List<IbLeadBulkUploadResultDTO>();
        if (String.isBlank(jsonRows)) {
            return results;
        }

        List<IbLeadBulkUploadDTO> rows;
        try {
            rows = (List<IbLeadBulkUploadDTO>) JSON.deserialize(
                jsonRows,
                List<IbLeadBulkUploadDTO>.class
            );
        } catch (Exception e) {
            throw new AuraHandledException(
                'Could not parse bulk-upload payload: ' + e.getMessage()
            );
        }

        if (rows == null || rows.isEmpty()) {
            return results;
        }

        // Build the Lead records preserving the input order so we can
        // map Database.SaveResult back to the originating rowIndex.
        List<Lead> toInsert = new List<Lead>();
        for (IbLeadBulkUploadDTO dto : rows) {
            Lead l = new Lead();
            l.FirstName = dto.firstName;
            l.LastName  = dto.lastName;
            l.Company   = dto.company;
            l.Email     = dto.email;
            l.Phone     = dto.phone;
            l.Country   = dto.country;
            l.Theme__c  = dto.theme;
            // Tag the source channel so downstream reports can filter
            // bulk-uploaded IB leads from web-to-lead and manual entry.
            l.LeadSource = 'Others';
            l.Other_Lead_Source__c = 'IB Bulk Upload';
            toInsert.add(l);
        }

        Database.SaveResult[] saveResults =
            Database.insert(toInsert, /* allOrNone */ false);

        for (Integer i = 0; i < saveResults.size(); i++) {
            IbLeadBulkUploadResultDTO ur = new IbLeadBulkUploadResultDTO();
            ur.rowIndex = rows[i].rowIndex;
            ur.success  = saveResults[i].isSuccess();
            ur.leadId   = saveResults[i].isSuccess()
                          ? String.valueOf(saveResults[i].getId())
                          : '';
            ur.message  = saveResults[i].isSuccess()
                          ? 'Inserted'
                          : flattenErrors(saveResults[i].getErrors());
            results.add(ur);
        }
        return results;
    }

    private static String flattenErrors(List<Database.Error> errors) {
        if (errors == null || errors.isEmpty()) {
            return 'Unknown insert error';
        }
        List<String> parts = new List<String>();
        for (Database.Error e : errors) {
            parts.add(e.getStatusCode() + ': ' + e.getMessage());
        }
        return String.join(parts, ' | ');
    }
}
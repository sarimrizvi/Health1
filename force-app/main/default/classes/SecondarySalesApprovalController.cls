/**
 * SecondarySalesApprovalController
 *
 * @AuraEnabled controller for the secondarySalesBulkApproval LWC.
 * Introduced by slice S2-SSC-03 per BRD §9.5: "Reporting Manager must
 * approve every submission of rep".
 *
 * Read path (wireable):
 *   getPendingForManager() — returns every Pending record owned by a
 *   direct report of the running user. Cacheable so `@wire` can consume it.
 *
 * Write path (JSON body):
 *   updateApproval(String jsonBody) — decodes { ids: [...], action: "Approve" | "Reject" }
 *   and flips Approval_Status, Approved_By, Approved_Date on each record.
 *
 *   Per `.claude/standards/apex.md §"@AuraEnabled parameter shape"` the
 *   mutate method takes a single `String jsonBody` instead of a class /
 *   list parameter, bypassing the Aura marshaller defect that broke the
 *   S2-LMQ-03 slice family.
 *
 * Sharing: `with sharing` so managers only see records they can actually
 * read through the standard hierarchy.
 */
public with sharing class SecondarySalesApprovalController {

    /**
     * Flat DTO the LWC consumes for its datatable.
     */
    public class PendingRow {
        @AuraEnabled public Id       id;
        @AuraEnabled public String   name;
        @AuraEnabled public String   accountName;
        @AuraEnabled public Date     saleDate;
        @AuraEnabled public Decimal  quantity;
        @AuraEnabled public Decimal  totalValue;
        @AuraEnabled public String   ownerName;
    }

    /**
     * Input payload for updateApproval. Top-level class per naming standard.
     */
    public class ApprovalRequest {
        public List<Id> ids;
        public String   action;
        public String   reason;
    }

    /**
     * Returns every Pending Secondary_Sales__c owned by a direct report
     * of the running user. Two SOQL: the reports set, then the rows.
     *
     * @return list ordered by Sale_Date__c DESC (most recent first).
     */
    @AuraEnabled(cacheable=true)
    public static List<PendingRow> getPendingForManager() {
        Id me = UserInfo.getUserId();
        Set<Id> reportIds = new Set<Id>();
        for (User u : [SELECT Id FROM User WHERE ManagerId = :me]) {
            reportIds.add(u.Id);
        }
        if (reportIds.isEmpty()) {
            return new List<PendingRow>();
        }

        List<PendingRow> rows = new List<PendingRow>();
        for (Secondary_Sales__c s : [
            SELECT Id, Name, Account__r.Name, Sale_Date__c, Quantity__c,
                   Total_Value__c, Owner.Name
            FROM Secondary_Sales__c
            WHERE Approval_Status__c IN ('Pending', 'Submitted')
              AND OwnerId IN :reportIds
            ORDER BY Sale_Date__c DESC
            LIMIT 200
        ]) {
            PendingRow r = new PendingRow();
            r.id          = s.Id;
            r.name        = s.Name;
            r.accountName = (s.Account__r == null) ? null : s.Account__r.Name;
            r.saleDate    = s.Sale_Date__c;
            r.quantity    = s.Quantity__c;
            r.totalValue  = s.Total_Value__c;
            r.ownerName   = (s.Owner == null) ? null : s.Owner.Name;
            rows.add(r);
        }
        return rows;
    }

    /**
     * Flips the approval state on a set of records.
     *
     * @param jsonBody JSON-serialised {@link ApprovalRequest}.
     * @throws AuraHandledException when the payload is malformed or the
     *         action is not Approve/Reject.
     */
    @AuraEnabled
    public static void updateApproval(String jsonBody) {
        if (String.isBlank(jsonBody)) {
            throw new AuraHandledException('Missing payload.');
        }
        ApprovalRequest req;
        try {
            req = (ApprovalRequest) System.JSON.deserialize(
                jsonBody, ApprovalRequest.class
            );
        } catch (Exception e) {
            throw new AuraHandledException('Malformed payload: ' + e.getMessage());
        }
        if (req == null || req.ids == null || req.ids.isEmpty()) {
            throw new AuraHandledException('No records selected.');
        }
        String newStatus;
        if (req.action == 'Approve') {
            newStatus = 'Approved';
        } else if (req.action == 'Reject') {
            newStatus = 'Rejected';
            if (String.isBlank(req.reason)) {
                throw new AuraHandledException(
                    'Rejection reason is required when rejecting Secondary Sales.'
                );
            }
        } else {
            throw new AuraHandledException(
                'Invalid action "' + req.action + '" — must be Approve or Reject.'
            );
        }

        Date today = Date.today();
        Id me = UserInfo.getUserId();
        List<Secondary_Sales__c> toUpdate = new List<Secondary_Sales__c>();
        for (Id sid : req.ids) {
            Secondary_Sales__c row = new Secondary_Sales__c(
                Id                 = sid,
                Approval_Status__c = newStatus,
                Approved_By__c     = me,
                Approved_Date__c   = today
            );
            if (newStatus == 'Rejected') {
                row.Rejection_Reason__c = req.reason;
            }
            toUpdate.add(row);
        }
        update toUpdate;
    }
}
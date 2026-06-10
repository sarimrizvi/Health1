public with sharing class BeatPlanHistoryController {

    public class ApprovalStep {
        @AuraEnabled public String label;
        @AuraEnabled public String actorName;
        @AuraEnabled public String status;
        @AuraEnabled public DateTime actionedDate;
        @AuraEnabled public String comments;
    }

    public class FieldHistoryRow {
        @AuraEnabled public DateTime changedAt;
        @AuraEnabled public String who;
        @AuraEnabled public String field;
        @AuraEnabled public String oldValue;
        @AuraEnabled public String newValue;
    }

    public class HistoryResult {
        @AuraEnabled public Boolean hasApprovalProcess;
        @AuraEnabled public String overallApprovalStatus;
        @AuraEnabled public List<ApprovalStep> approvalSteps;
        @AuraEnabled public List<FieldHistoryRow> fieldHistory;
    }

    @AuraEnabled(cacheable=true)
    public static HistoryResult getHistory(Id beatPlanId) {
        HistoryResult res = new HistoryResult();
        res.approvalSteps = new List<ApprovalStep>();
        res.fieldHistory = new List<FieldHistoryRow>();
        res.hasApprovalProcess = false;
        if (beatPlanId == null) {
            return res;
        }

        List<ProcessInstance> processes = [
            SELECT Id, Status, CreatedDate
            FROM ProcessInstance
            WHERE TargetObjectId = :beatPlanId
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        if (!processes.isEmpty()) {
            res.hasApprovalProcess = true;
            res.overallApprovalStatus = processes[0].Status;
            for (ProcessInstanceStep s : [
                SELECT StepStatus, Actor.Name, OriginalActor.Name, CreatedDate, Comments
                FROM ProcessInstanceStep
                WHERE ProcessInstanceId = :processes[0].Id
                ORDER BY CreatedDate ASC
            ]) {
                ApprovalStep js = new ApprovalStep();
                js.label = s.StepStatus == 'Started' ? 'Submitted' : (s.StepStatus == null ? 'Step' : s.StepStatus);
                js.actorName = s.Actor != null ? s.Actor.Name : (s.OriginalActor != null ? s.OriginalActor.Name : null);
                js.status = s.StepStatus;
                js.actionedDate = s.CreatedDate;
                js.comments = s.Comments;
                res.approvalSteps.add(js);
            }
            for (ProcessInstanceWorkitem w : [
                SELECT Actor.Name, OriginalActor.Name, CreatedDate
                FROM ProcessInstanceWorkitem
                WHERE ProcessInstanceId = :processes[0].Id
                ORDER BY CreatedDate ASC
            ]) {
                ApprovalStep js = new ApprovalStep();
                js.label = 'Pending Approval';
                js.actorName = w.Actor != null ? w.Actor.Name : (w.OriginalActor != null ? w.OriginalActor.Name : null);
                js.status = 'Pending';
                js.actionedDate = null;
                js.comments = null;
                res.approvalSteps.add(js);
            }
        }

        for (Beat_Plan__History h : [
            SELECT Field, OldValue, NewValue, CreatedDate, CreatedBy.Name
            FROM Beat_Plan__History
            WHERE ParentId = :beatPlanId
            ORDER BY CreatedDate DESC
            LIMIT 100
        ]) {
            FieldHistoryRow r = new FieldHistoryRow();
            r.changedAt = h.CreatedDate;
            r.who = h.CreatedBy != null ? h.CreatedBy.Name : null;
            r.field = h.Field;
            r.oldValue = h.OldValue == null ? '' : String.valueOf(h.OldValue);
            r.newValue = h.NewValue == null ? '' : String.valueOf(h.NewValue);
            res.fieldHistory.add(r);
        }

        return res;
    }
}
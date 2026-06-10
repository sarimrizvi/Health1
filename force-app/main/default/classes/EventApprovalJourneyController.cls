public with sharing class EventApprovalJourneyController {

    public class JourneyStep {
        @AuraEnabled public String label;
        @AuraEnabled public String actorName;
        @AuraEnabled public String status;
        @AuraEnabled public DateTime actionedDate;
        @AuraEnabled public String comments;
    }

    public class JourneyResult {
        @AuraEnabled public Boolean hasProcess;
        @AuraEnabled public String overallStatus;
        @AuraEnabled public String currentLabel;
        @AuraEnabled public List<JourneyStep> steps;
    }

    @AuraEnabled(cacheable=true)
    public static JourneyResult getJourney(Id eventId) {
        JourneyResult res = new JourneyResult();
        res.steps = new List<JourneyStep>();
        res.hasProcess = false;
        if (eventId == null) {
            return res;
        }

        List<ProcessInstance> processes = [
            SELECT Id, Status, CreatedDate
            FROM ProcessInstance
            WHERE TargetObjectId = :eventId
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        if (processes.isEmpty()) {
            return res;
        }
        res.hasProcess = true;
        res.overallStatus = processes[0].Status;

        for (ProcessInstanceStep s : [
            SELECT StepStatus, Actor.Name, OriginalActor.Name, CreatedDate, Comments, StepNodeId
            FROM ProcessInstanceStep
            WHERE ProcessInstanceId = :processes[0].Id
            ORDER BY CreatedDate ASC
        ]) {
            JourneyStep js = new JourneyStep();
            js.label = s.StepStatus == 'Started' ? 'Submitted' : (s.StepStatus == null ? 'Step' : s.StepStatus);
            js.actorName = s.Actor != null ? s.Actor.Name : (s.OriginalActor != null ? s.OriginalActor.Name : null);
            js.status = s.StepStatus;
            js.actionedDate = s.CreatedDate;
            js.comments = s.Comments;
            res.steps.add(js);
        }

        for (ProcessInstanceWorkitem w : [
            SELECT Actor.Name, OriginalActor.Name, CreatedDate
            FROM ProcessInstanceWorkitem
            WHERE ProcessInstanceId = :processes[0].Id
            ORDER BY CreatedDate ASC
        ]) {
            JourneyStep js = new JourneyStep();
            js.label = 'Pending Approval';
            js.actorName = w.Actor != null ? w.Actor.Name : (w.OriginalActor != null ? w.OriginalActor.Name : null);
            js.status = 'Pending';
            js.actionedDate = null;
            js.comments = null;
            res.steps.add(js);
            if (res.currentLabel == null) {
                res.currentLabel = 'Awaiting ' + js.actorName;
            }
        }

        return res;
    }
}
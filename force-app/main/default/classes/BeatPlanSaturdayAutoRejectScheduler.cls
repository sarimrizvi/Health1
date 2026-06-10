/**
 * Scheduled weekly Saturday EOD IST. Rejects any Beat_Plan__c still in Status='Submitted'
 * whose Plan_Week_Start__c is the upcoming Monday — manager missed the approve-by-Saturday
 * deadline (per QA tracker item #5 + Visit Feedback #2 follow-up).
 *
 * Uses Approval.process(ProcessWorkitemRequest) so the framework cleans up open workitems
 * and the standard finalRejectionActions fire (Status->Rejected). Stamps Approval_Comments__c
 * with the auto-reject reason for audit + downstream submitter notification (point #12).
 *
 * Cron: weekly Saturday 18:00 UTC (= 23:30 IST). Schedule via SF Setup → Apex Classes →
 * Schedule Apex, or via System.schedule() in anonymous Apex.
 */
public class BeatPlanSaturdayAutoRejectScheduler implements Schedulable {

    public static final String AUTO_REJECT_REASON =
        'Auto-rejected: not approved by manager by Saturday EOD deadline.';

    public void execute(SchedulableContext sc) {
        // Saturday-fired auto-reject targets plans for the upcoming Monday (T+2)
        rejectStalePlansForWeek(Date.today().addDays(2));
    }

    /**
     * Reject all Submitted Weekly Beat Plans where Plan_Week_Start = targetWeekStart.
     * Public so admins/ops can re-trigger ad-hoc for a specific week (e.g. backfill after
     * a missed schedule). Called by execute() with Date.today().addDays(2) on Saturdays.
     */
    public static void rejectStalePlansForWeek(Date targetWeekStart) {
        List<Beat_Plan__c> stale = [
            SELECT Id, Name, OwnerId, Status__c
            FROM Beat_Plan__c
            WHERE Status__c = 'Submitted'
              AND Plan_Period__c = 'Weekly'
              AND Plan_Week_Start__c = :targetWeekStart
            LIMIT 1000
        ];
        if (stale.isEmpty()) return;

        Set<Id> staleIds = new Map<Id, Beat_Plan__c>(stale).keySet();
        Map<Id, Id> workitemByPlan = new Map<Id, Id>();
        for (ProcessInstanceWorkitem wi : [
            SELECT Id, ProcessInstance.TargetObjectId
            FROM ProcessInstanceWorkitem
            WHERE ProcessInstance.TargetObjectId IN :staleIds
              AND ProcessInstance.Status = 'Pending'
        ]) {
            workitemByPlan.put(wi.ProcessInstance.TargetObjectId, wi.Id);
        }

        List<Approval.ProcessWorkitemRequest> reqs = new List<Approval.ProcessWorkitemRequest>();
        List<Beat_Plan__c> directUpdate = new List<Beat_Plan__c>();

        for (Beat_Plan__c bp : stale) {
            Id wid = workitemByPlan.get(bp.Id);
            if (wid != null) {
                Approval.ProcessWorkitemRequest r = new Approval.ProcessWorkitemRequest();
                r.setWorkitemId(wid);
                r.setAction('Reject');
                r.setComments(AUTO_REJECT_REASON);
                reqs.add(r);
            } else {
                // Orphan: no pending workitem — direct flip
                directUpdate.add(new Beat_Plan__c(
                    Id = bp.Id, Status__c = 'Rejected', Approval_Comments__c = AUTO_REJECT_REASON
                ));
            }
        }

        if (!reqs.isEmpty()) Approval.process(reqs, false);

        // Stamp Approval_Comments__c for framework-rejected plans (finalRejectionActions doesn't set it)
        List<Beat_Plan__c> stamp = new List<Beat_Plan__c>();
        for (Id pid : workitemByPlan.keySet()) {
            stamp.add(new Beat_Plan__c(Id = pid, Approval_Comments__c = AUTO_REJECT_REASON));
        }
        if (!stamp.isEmpty()) update stamp;
        if (!directUpdate.isEmpty()) update directUpdate;
    }
}
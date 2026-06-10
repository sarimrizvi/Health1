/**
 * BeatPlanLineVisitStamper
 *
 * Async stamping of Beat_Plan_Line__c.Generated_Visit__c after Beat Plan
 * approval. Must run in a separate transaction because during the approval
 * commit, the parent Beat_Plan__c is locked (Pending workitem cascades to
 * master-detail children → ENTITY_IS_LOCKED on naked update from any
 * after-save automation in the same txn).
 *
 * By the time this Queueable executes, the approval txn has committed and
 * the lock is released (assuming finalApprovalRecordLock=false on the AP).
 */
public with sharing class BeatPlanLineVisitStamper implements Queueable {

    private Map<Id, Id> visitIdByLineId;

    public BeatPlanLineVisitStamper(Map<Id, Id> visitIdByLineId) {
        this.visitIdByLineId = visitIdByLineId;
    }

    public void execute(QueueableContext ctx) {
        if (visitIdByLineId == null || visitIdByLineId.isEmpty()) return;
        List<Beat_Plan_Line__c> lines = new List<Beat_Plan_Line__c>();
        for (Id lineId : visitIdByLineId.keySet()) {
            lines.add(new Beat_Plan_Line__c(
                Id = lineId,
                Generated_Visit__c = visitIdByLineId.get(lineId)
            ));
        }
        update lines;
    }
}
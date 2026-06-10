/**
 * Invocable Apex called from Beat_Plan_Notify_Approver flow when a Beat Plan
 * moves to Submitted. Enqueues a Queueable so the workitem lookup happens
 * AFTER the approval-framework commits the new pending workitem (direct
 * lookup from the after-save flow races the framework).
 */
public without sharing class BeatPlanApprovalStepNotifier {

    private static final String NOTIF_TYPE_DEV_NAME = 'Beat_Plan_Approval_Status';

    public class Request {
        @InvocableVariable(required=true label='Beat Plan Id')
        public Id beatPlanId;
    }

    @InvocableMethod(label='Notify Current Beat Plan Approver' description='Grants share + sends bell to the latest pending approval workitem assignee for each given Beat Plan.')
    public static void notifyCurrentApprover(List<Request> requests) {
        if (requests == null || requests.isEmpty()) return;
        Set<Id> bpIds = new Set<Id>();
        for (Request r : requests) {
            if (r != null && r.beatPlanId != null) bpIds.add(r.beatPlanId);
        }
        if (bpIds.isEmpty()) return;

        if (System.isQueueable() || System.isFuture() || System.isBatch() || Test.isRunningTest()) {
            processNow(bpIds);
        } else {
            System.enqueueJob(new NotifyJob(bpIds));
        }
    }

    public class NotifyJob implements Queueable {
        private Set<Id> bpIds;
        public NotifyJob(Set<Id> ids) { this.bpIds = ids; }
        public void execute(QueueableContext qc) { processNow(bpIds); }
    }

    public static void processNow(Set<Id> bpIds) {
        Id notifTypeId;
        for (CustomNotificationType t : [SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIF_TYPE_DEV_NAME LIMIT 1]) {
            notifTypeId = t.Id;
        }

        Map<Id, Beat_Plan__c> bps = new Map<Id, Beat_Plan__c>([
            SELECT Id, Name, Plan_Month_Start__c
            FROM Beat_Plan__c
            WHERE Id IN :bpIds
        ]);

        Map<Id, Id> bpToActor = new Map<Id, Id>();
        for (ProcessInstanceWorkitem w : [
            SELECT Id, ActorId, ProcessInstance.TargetObjectId, CreatedDate
            FROM ProcessInstanceWorkitem
            WHERE ProcessInstance.TargetObjectId IN :bpIds
            ORDER BY CreatedDate DESC
        ]) {
            Id bpId = (Id) w.ProcessInstance.TargetObjectId;
            if (!bpToActor.containsKey(bpId)) {
                bpToActor.put(bpId, w.ActorId);
            }
        }

        List<Beat_Plan__Share> sharesToInsert = new List<Beat_Plan__Share>();
        Set<String> existingPairs = new Set<String>();
        for (Beat_Plan__Share existing : [
            SELECT ParentId, UserOrGroupId
            FROM Beat_Plan__Share
            WHERE ParentId IN :bpIds AND RowCause = 'Manual'
        ]) {
            existingPairs.add(existing.ParentId + '|' + existing.UserOrGroupId);
        }
        for (Id bpId : bpIds) {
            Id actorId = bpToActor.get(bpId);
            if (actorId == null) continue;
            if (existingPairs.contains(bpId + '|' + actorId)) continue;
            sharesToInsert.add(new Beat_Plan__Share(
                ParentId = bpId,
                UserOrGroupId = actorId,
                AccessLevel = 'Edit',
                RowCause = 'Manual'
            ));
        }
        if (!sharesToInsert.isEmpty()) {
            Database.SaveResult[] srs = Database.insert(sharesToInsert, false);
            for (Database.SaveResult sr : srs) {
                if (!sr.isSuccess()) {
                    System.debug('Beat_Plan__Share insert failed: ' + sr.getErrors());
                }
            }
        }

        if (notifTypeId == null) return;
        for (Id bpId : bpIds) {
            Id actorId = bpToActor.get(bpId);
            Beat_Plan__c bp = bps.get(bpId);
            if (actorId == null || bp == null) continue;
            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(notifTypeId);
            n.setTargetId(bpId);
            n.setTitle('Beat Plan Approval Needed: ' + (bp.Name == null ? 'Beat Plan' : bp.Name));
            n.setBody('A Beat Plan is pending your approval. Tap to review and approve.');
            try {
                n.send(new Set<String>{ String.valueOf(actorId) });
            } catch (Exception e) {
                System.debug('CustomNotification send failed for ' + bpId + ': ' + e.getMessage());
            }
        }
    }
}
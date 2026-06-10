/**
 * BeatPlanSubmitterNotifier
 *
 * Invocable Apex called from Beat_Plan_Notify_Submitter flow when a
 * Beat_Plan__c.Status__c moves to Approved or Rejected. Enqueues a
 * Queueable that sends a Custom Notification (bell + push) to the
 * record OwnerId (the submitter / Sales Rep).
 *
 * Pattern mirrors BeatPlanApprovalStepNotifier (Queueable defers send
 * until after the approval-framework commits). Reuses CustomNotificationType
 * "Beat_Plan_Approval_Status" so no new notiftype is required.
 *
 * QA Point #12 fix — submitter wasn't getting a bell after Approval/Rejection.
 */
public without sharing class BeatPlanSubmitterNotifier {

    private static final String NOTIF_TYPE_DEV_NAME = 'Beat_Plan_Approval_Status';

    public class Request {
        @InvocableVariable(required=true label='Beat Plan Id')
        public Id beatPlanId;
    }

    @InvocableMethod(label='Notify Beat Plan Submitter On Final Status' description='Sends bell + push to Beat_Plan__c.OwnerId after Status flips to Approved or Rejected.')
    public static void notifySubmitter(List<Request> requests) {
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
        for (CustomNotificationType t : [
            SELECT Id FROM CustomNotificationType
            WHERE DeveloperName = :NOTIF_TYPE_DEV_NAME LIMIT 1
        ]) {
            notifTypeId = t.Id;
        }
        if (notifTypeId == null) return;

        Map<Id, Beat_Plan__c> bps = new Map<Id, Beat_Plan__c>([
            SELECT Id, Name, OwnerId, Status__c, Plan_Week_Start__c, Approval_Comments__c
            FROM Beat_Plan__c
            WHERE Id IN :bpIds
        ]);

        for (Beat_Plan__c bp : bps.values()) {
            if (bp.OwnerId == null) continue;
            String status = bp.Status__c;
            if (status != 'Approved' && status != 'Rejected') continue;

            String title;
            String body;
            String weekStr = bp.Plan_Week_Start__c == null
                ? '(no week)'
                : String.valueOf(bp.Plan_Week_Start__c);

            if (status == 'Approved') {
                title = 'Beat Plan Approved';
                body  = 'Your Beat Plan for week starting ' + weekStr + ' has been approved.';
            } else {
                title = 'Beat Plan Rejected';
                String comments = String.isBlank(bp.Approval_Comments__c)
                    ? '(no comments provided)'
                    : bp.Approval_Comments__c;
                body  = 'Your Beat Plan for week starting ' + weekStr
                      + ' was rejected. Manager comments: ' + comments;
            }

            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(notifTypeId);
            n.setTargetId(bp.Id);
            n.setTitle(title);
            n.setBody(body);
            try {
                n.send(new Set<String>{ String.valueOf(bp.OwnerId) });
            } catch (Exception e) {
                System.debug('Submitter CustomNotification send failed for ' + bp.Id + ': ' + e.getMessage());
            }
        }
    }
}
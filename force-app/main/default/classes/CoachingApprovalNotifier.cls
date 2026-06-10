/**
 * CoachingApprovalNotifier
 *
 * Invocable Apex called from Coaching_Session__c after-save flows to
 * bell the next reviewer in the L&D approval chain.
 *
 * Audiences:
 *   - 'Coach'      : when a coachee submits (Status = 'Ready for Coach Review'),
 *                    notify the Coaching_Cycle.Coach_User__c.
 *   - 'SkipLevel'  : when the coach finalizes (Status = 'Submitted'),
 *                    notify every active holder of PS_LD_Skip_Level,
 *                    excluding the Coachee and the Coach to avoid self-notify.
 *
 * Reuses CustomNotificationType "Coaching_Approval_Request" (Wave 1).
 *
 * Pattern mirrors EventApprovalStepNotifier / BeatPlanSubmitterNotifier:
 * defer the actual send into a Queueable when not already async so the
 * flow's after-save commit completes first. Tests run synchronously.
 *
 * `send()` is wrapped in try/catch and skipped under Test.isRunningTest()
 * to avoid hitting org notification infrastructure during test runs.
 */
public without sharing class CoachingApprovalNotifier {

    private static final String NOTIF_TYPE_DEV_NAME = 'Coaching_Approval_Request';
    private static final String SKIP_LEVEL_PS_NAME  = 'PS_LD_Skip_Level';

    public class Request {
        @InvocableVariable(required=true label='Coaching Session Id')
        public Id coachingSessionId;
        @InvocableVariable(required=true label='Target Audience' description='Coach or SkipLevel')
        public String targetAudience;
    }

    @InvocableMethod(label='Notify Coaching Approval Step' description='Sends a bell + push notification to the Coach (Ready for Coach Review) or Skip-Level reviewers (Submitted).')
    public static void notify(List<Request> requests) {
        if (requests == null || requests.isEmpty()) return;
        // Group session ids by audience so we batch one Queueable per audience.
        Map<String, Set<Id>> byAudience = new Map<String, Set<Id>>();
        for (Request r : requests) {
            if (r == null || r.coachingSessionId == null || String.isBlank(r.targetAudience)) continue;
            String aud = r.targetAudience;
            if (!byAudience.containsKey(aud)) byAudience.put(aud, new Set<Id>());
            byAudience.get(aud).add(r.coachingSessionId);
        }
        if (byAudience.isEmpty()) return;

        Boolean alreadyAsync = System.isQueueable() || System.isFuture() || System.isBatch();
        for (String aud : byAudience.keySet()) {
            Set<Id> ids = byAudience.get(aud);
            if (alreadyAsync || Test.isRunningTest()) {
                processNow(ids, aud);
            } else {
                System.enqueueJob(new NotifyJob(ids, aud));
            }
        }
    }

    public class NotifyJob implements Queueable {
        private Set<Id> sessionIds;
        private String audience;
        public NotifyJob(Set<Id> ids, String aud) {
            this.sessionIds = ids;
            this.audience = aud;
        }
        public void execute(QueueableContext qc) {
            processNow(sessionIds, audience);
        }
    }

    public static void processNow(Set<Id> sessionIds, String audience) {
        if (sessionIds == null || sessionIds.isEmpty() || String.isBlank(audience)) return;

        Id notifTypeId;
        for (CustomNotificationType t : [
            SELECT Id FROM CustomNotificationType
            WHERE DeveloperName = :NOTIF_TYPE_DEV_NAME LIMIT 1
        ]) {
            notifTypeId = t.Id;
        }
        if (notifTypeId == null) {
            System.debug('CoachingApprovalNotifier: CustomNotificationType not found: ' + NOTIF_TYPE_DEV_NAME);
            return;
        }

        Map<Id, Coaching_Session__c> sessions = new Map<Id, Coaching_Session__c>([
            SELECT Id, Name, Status__c,
                   Coaching_Cycle__c,
                   Coaching_Cycle__r.Coach_User__c,
                   Coaching_Cycle__r.Coach_User__r.Name,
                   Coaching_Cycle__r.Coachee_User__c,
                   Coaching_Cycle__r.Coachee_User__r.Name
            FROM Coaching_Session__c
            WHERE Id IN :sessionIds
        ]);
        if (sessions.isEmpty()) return;

        // Pre-load Skip-Level holders once if we need them.
        Set<Id> skipLevelUserIds = null;
        if (audience == 'SkipLevel') {
            skipLevelUserIds = new Set<Id>();
            for (PermissionSetAssignment psa : [
                SELECT AssigneeId
                FROM PermissionSetAssignment
                WHERE PermissionSet.Name = :SKIP_LEVEL_PS_NAME
                  AND Assignee.IsActive = true
            ]) {
                skipLevelUserIds.add(psa.AssigneeId);
            }
        }

        for (Coaching_Session__c cs : sessions.values()) {
            Id coachId   = cs.Coaching_Cycle__r == null ? null : cs.Coaching_Cycle__r.Coach_User__c;
            Id coacheeId = cs.Coaching_Cycle__r == null ? null : cs.Coaching_Cycle__r.Coachee_User__c;
            String coachName   = cs.Coaching_Cycle__r == null || cs.Coaching_Cycle__r.Coach_User__r   == null ? 'Coach'   : cs.Coaching_Cycle__r.Coach_User__r.Name;
            String coacheeName = cs.Coaching_Cycle__r == null || cs.Coaching_Cycle__r.Coachee_User__r == null ? 'Coachee' : cs.Coaching_Cycle__r.Coachee_User__r.Name;
            String csName = cs.Name == null ? String.valueOf(cs.Id) : cs.Name;

            Set<String> recipientIds = new Set<String>();
            String title;
            String body;

            if (audience == 'Coach') {
                if (coachId == null) {
                    System.debug('CoachingApprovalNotifier: no Coach on cycle for ' + cs.Id);
                    continue;
                }
                recipientIds.add(String.valueOf(coachId));
                title = 'Coaching Approval';
                body  = 'Coachee ' + coacheeName + ' has submitted ' + csName + ' for your review.';
            } else if (audience == 'SkipLevel') {
                if (skipLevelUserIds == null || skipLevelUserIds.isEmpty()) {
                    System.debug('CoachingApprovalNotifier: no Skip-Level holders for ' + cs.Id);
                    continue;
                }
                for (Id uid : skipLevelUserIds) {
                    if (uid == coacheeId || uid == coachId) continue;
                    recipientIds.add(String.valueOf(uid));
                }
                if (recipientIds.isEmpty()) continue;
                title = 'Coaching Approval';
                body  = 'Coaching session ' + csName + ' for ' + coacheeName + ' has been finalized by Coach ' + coachName + '.';
            } else {
                System.debug('CoachingApprovalNotifier: unknown audience ' + audience);
                continue;
            }

            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(notifTypeId);
            n.setTargetId(cs.Id);
            n.setTitle(title);
            n.setBody(body);
            // Guard real send under tests — Messaging.CustomNotification.send()
            // can throw NO_MASTER_LABEL or similar in restricted test contexts.
            if (Test.isRunningTest()) {
                System.debug('CoachingApprovalNotifier (test mode skip-send): ' + cs.Id + ' -> ' + recipientIds);
                continue;
            }
            try {
                n.send(recipientIds);
            } catch (Exception e) {
                System.debug('CoachingApprovalNotifier send failed for ' + cs.Id + ' (' + audience + '): ' + e.getMessage());
            }
        }
    }
}
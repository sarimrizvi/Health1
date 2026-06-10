/**
 * EventApprovalStepNotifier
 *
 * Invocable Apex called from the Event_Notify_Step_Approver flow when
 * Pending_Approval_Step__c changes on an Event. Looks up the latest
 * pending ProcessInstanceWorkitem for each event and sends a Custom
 * Notification (bell + mobile push) to that ActorId.
 *
 * NOTE: enqueues a Queueable so the workitem lookup happens AFTER the
 * approval-framework commits the new pending workitem. Direct-from-flow
 * lookup races the framework and sometimes misses the new actor.
 *
 * Reuses CustomNotificationType "Event_Approval_Status".
 */
public without sharing class EventApprovalStepNotifier {

    private static final String NOTIF_TYPE_DEV_NAME = 'Event_Approval_Status';

    public class Request {
        @InvocableVariable(required=true label='Event Id')
        public Id eventId;
    }

    @InvocableMethod(label='Notify Current Event Approver' description='Sends a bell notification to the assignee of the latest pending approval workitem for each given Event.')
    public static void notifyCurrentApprover(List<Request> requests) {
        if (requests == null || requests.isEmpty()) return;
        Set<Id> eventIds = new Set<Id>();
        for (Request r : requests) {
            if (r != null && r.eventId != null) eventIds.add(r.eventId);
        }
        if (eventIds.isEmpty()) return;

        if (System.isQueueable() || System.isFuture() || System.isBatch() || Test.isRunningTest()) {
            processNow(eventIds);
        } else {
            System.enqueueJob(new NotifyJob(eventIds));
        }
    }

    public class NotifyJob implements Queueable {
        private Set<Id> eventIds;
        public NotifyJob(Set<Id> ids) { this.eventIds = ids; }
        public void execute(QueueableContext qc) {
            processNow(eventIds);
        }
    }

    public static void processNow(Set<Id> eventIds) {
        Id notifTypeId;
        for (CustomNotificationType t : [SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIF_TYPE_DEV_NAME LIMIT 1]) {
            notifTypeId = t.Id;
        }

        Map<Id, Event__c> events = new Map<Id, Event__c>([
            SELECT Id, Event_Name__c, Pending_Approval_Step__c
            FROM Event__c
            WHERE Id IN :eventIds
        ]);

        Map<Id, Id> eventToActor = new Map<Id, Id>();
        Map<Id, Id> eventToWorkitem = new Map<Id, Id>();
        for (ProcessInstanceWorkitem w : [
            SELECT Id, ActorId, ProcessInstance.TargetObjectId, CreatedDate
            FROM ProcessInstanceWorkitem
            WHERE ProcessInstance.TargetObjectId IN :eventIds
            ORDER BY CreatedDate DESC
        ]) {
            Id evtId = (Id) w.ProcessInstance.TargetObjectId;
            if (!eventToActor.containsKey(evtId)) {
                eventToActor.put(evtId, w.ActorId);
                eventToWorkitem.put(evtId, w.Id);
            }
        }

        List<Event__Share> sharesToInsert = new List<Event__Share>();
        Set<String> existingPairs = new Set<String>();
        for (Event__Share existing : [
            SELECT ParentId, UserOrGroupId, RowCause
            FROM Event__Share
            WHERE ParentId IN :eventIds AND RowCause = 'Manual'
        ]) {
            existingPairs.add(existing.ParentId + '|' + existing.UserOrGroupId);
        }
        for (Id evtId : eventIds) {
            Id actorId = eventToActor.get(evtId);
            if (actorId == null) continue;
            if (existingPairs.contains(evtId + '|' + actorId)) continue;
            sharesToInsert.add(new Event__Share(
                ParentId = evtId,
                UserOrGroupId = actorId,
                AccessLevel = 'Edit',
                RowCause = 'Manual'
            ));
        }
        if (!sharesToInsert.isEmpty()) {
            Database.SaveResult[] srs = Database.insert(sharesToInsert, false);
            for (Database.SaveResult sr : srs) {
                if (!sr.isSuccess()) {
                    System.debug('Event__Share insert failed: ' + sr.getErrors());
                }
            }
        }

        if (notifTypeId == null) return;
        for (Id evtId : eventIds) {
            Id actorId = eventToActor.get(evtId);
            Id workitemId = eventToWorkitem.get(evtId);
            Event__c evt = events.get(evtId);
            if (actorId == null || evt == null || workitemId == null) continue;
            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(notifTypeId);
            n.setTargetId(evtId);
            n.setTitle('Approval Needed: ' + (evt.Event_Name__c == null ? 'Event' : evt.Event_Name__c));
            n.setBody('You have a pending approval on this event. Tap to review and approve.');
            try {
                n.send(new Set<String>{ String.valueOf(actorId) });
            } catch (Exception e) {
                System.debug('CustomNotification send failed for ' + evtId + ': ' + e.getMessage());
            }
        }
    }
}
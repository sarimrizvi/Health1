/**
 * BeatPlanReminderService
 *
 * Invocable Apex called from scheduled flows:
 *   - Beat_Plan_Friday_Reminder  → reminds REPS who don't have a Submitted/Approved
 *     Beat Plan for the upcoming week.
 *   - Beat_Plan_Saturday_Reminder → reminds MANAGERS of pending-approval Beat Plans
 *     for the upcoming week.
 *
 * Reuses CustomNotificationType "Beat_Plan_Reminder".
 */
public without sharing class BeatPlanReminderService {

    private static final String NOTIF_TYPE = 'Beat_Plan_Reminder';

    public class Request {
        @InvocableVariable(required=true label='Phase' description='Friday or Saturday')
        public String phase;
    }

    @InvocableMethod(label='Send Beat Plan Reminder' description='Sends bell reminders to reps (Friday) or managers (Saturday) about unsubmitted/unapproved Beat Plans for next week.')
    public static void sendReminders(List<Request> requests) {
        if (requests == null || requests.isEmpty()) return;
        Id notifTypeId;
        for (CustomNotificationType t : [SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIF_TYPE LIMIT 1]) {
            notifTypeId = t.Id;
        }
        if (notifTypeId == null) return;

        Date nextMonday = nextMondayDate();
        String phase = requests[0].phase;

        if (phase == 'Friday') {
            sendRepRemindersFriday(notifTypeId, nextMonday);
        } else if (phase == 'Saturday') {
            sendManagerRemindersSaturday(notifTypeId, nextMonday);
        }
    }

    private static void sendRepRemindersFriday(Id notifTypeId, Date nextMonday) {
        // Find users who have NO Submitted/Approved Beat Plan for next week
        Set<Id> usersWithBP = new Set<Id>();
        for (Beat_Plan__c bp : [
            SELECT OwnerId FROM Beat_Plan__c
            WHERE Plan_Week_Start__c = :nextMonday
              AND Status__c IN ('Submitted','Approved')
        ]) {
            usersWithBP.add(bp.OwnerId);
        }
        // All active reps with a BU PS — narrow to "supposed to submit"
        Set<Id> repIds = new Set<Id>();
        Set<String> buPSes = new Set<String>{'PS_AS_Tender','PS_AS_Trade','PS_AS_Endo','PS_AS_KA','PS_AS_CV','PS_IB_Branded','PS_IB_OEM','PS_Sironix','PS_Sironix_INT'};
        for (PermissionSetAssignment psa : [
            SELECT AssigneeId FROM PermissionSetAssignment
            WHERE PermissionSet.Name IN :buPSes AND Assignee.IsActive = true
        ]) {
            repIds.add(psa.AssigneeId);
        }
        repIds.removeAll(usersWithBP);
        if (repIds.isEmpty()) return;

        Messaging.CustomNotification n = new Messaging.CustomNotification();
        n.setNotificationTypeId(notifTypeId);
        n.setTitle('Submit your Beat Plan');
        n.setBody('Your Beat Plan for the week starting ' + String.valueOf(nextMonday) + ' is not Submitted yet. Submit by tonight so your manager can approve before Saturday EOD.');
        Set<String> recipientStrings = new Set<String>();
        for (Id u : repIds) recipientStrings.add(String.valueOf(u));
        try { n.send(recipientStrings); }
        catch (Exception e) { System.debug('Friday reminder send failed: ' + e.getMessage()); }
    }

    private static void sendManagerRemindersSaturday(Id notifTypeId, Date nextMonday) {
        // Find Submitted (not yet Approved) BPs for next week
        List<Beat_Plan__c> pending = [
            SELECT Id, Name, OwnerId
            FROM Beat_Plan__c
            WHERE Plan_Week_Start__c = :nextMonday
              AND Status__c = 'Submitted'
        ];
        if (pending.isEmpty()) return;
        Set<Id> ownerIds = new Set<Id>();
        for (Beat_Plan__c bp : pending) ownerIds.add(bp.OwnerId);
        Map<Id, Id> ownerToManager = new Map<Id, Id>();
        for (User u : [SELECT Id, ManagerId FROM User WHERE Id IN :ownerIds]) {
            if (u.ManagerId != null) ownerToManager.put(u.Id, u.ManagerId);
        }
        Map<Id, List<Beat_Plan__c>> byManager = new Map<Id, List<Beat_Plan__c>>();
        for (Beat_Plan__c bp : pending) {
            Id mgr = ownerToManager.get(bp.OwnerId);
            if (mgr == null) continue;
            if (!byManager.containsKey(mgr)) byManager.put(mgr, new List<Beat_Plan__c>());
            byManager.get(mgr).add(bp);
        }
        for (Id mgrId : byManager.keySet()) {
            List<Beat_Plan__c> bps = byManager.get(mgrId);
            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(notifTypeId);
            n.setTargetId(bps[0].Id);
            n.setTitle('Approve Beat Plans for ' + String.valueOf(nextMonday));
            n.setBody(bps.size() + ' Beat Plan(s) pending your approval for next week. Tap to review.');
            try { n.send(new Set<String>{ String.valueOf(mgrId) }); }
            catch (Exception e) { System.debug('Saturday reminder send failed for ' + mgrId + ': ' + e.getMessage()); }
        }
    }

    private static Date nextMondayDate() {
        Date today = Date.today();
        Integer dow = Math.mod(Date.newInstance(1900,1,7).daysBetween(today), 7); // 0=Sun
        Integer addDays = (8 - dow); // days until next Monday
        if (dow == 1) addDays = 7; // if today is Monday, target next Monday
        return today.addDays(addDays);
    }
}
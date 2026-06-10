/**
 * Daily reminder job for not-yet-submitted Coaching_Session__c records.
 *
 * Sends emails to the Coachee + Coach when Submission_Deadline is 3 days away,
 * 1 day away, or on the deadline day itself. Idempotent — runs once daily and
 * matches by deadline-equals-target-date, so no duplicate reminders.
 *
 * Schedulable + Batchable. Schedule once daily via:
 *   System.schedule('LDSessionReminderDaily', '0 0 8 * * ?', new LDSessionReminderBatch());
 *
 * Skips sessions already in Submitted / Locked status.
 */
public with sharing class LDSessionReminderBatch
    implements Database.Batchable<SObject>, Schedulable {

    private static final List<Integer> REMINDER_DAYS = new List<Integer>{ 3, 1, 0 };
    @TestVisible private static final Integer BATCH_SIZE = 50;

    public void execute(SchedulableContext sc) {
        Database.executeBatch(this, BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // Sessions whose deadline falls on today, today+1, or today+3 days,
        // and which are still pending.
        Date today = Date.today();
        List<Date> targetDates = new List<Date>();
        for (Integer offset : REMINDER_DAYS) targetDates.add(today.addDays(offset));
        return Database.getQueryLocator([
            SELECT Id, Name, Session_Type__c, Coaching_Month__c, Submission_Deadline__c,
                   Status__c,
                   Coaching_Cycle__r.Coachee_User__r.Email,
                   Coaching_Cycle__r.Coachee_User__r.FirstName,
                   Coaching_Cycle__r.Coach_User__r.Email,
                   Coaching_Cycle__r.Coach_User__r.FirstName
            FROM Coaching_Session__c
            WHERE Submission_Deadline__c IN :targetDates
              AND Status__c NOT IN ('Submitted','Locked')
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Coaching_Session__c> scope) {
        if (scope == null || scope.isEmpty()) return;
        Date today = Date.today();
        String baseUrl = System.URL.getOrgDomainURL().toExternalForm();
        List<Messaging.SingleEmailMessage> messages = new List<Messaging.SingleEmailMessage>();

        for (Coaching_Session__c s : scope) {
            Integer daysOut = s.Submission_Deadline__c.daysBetween(today) * -1;
            if (daysOut < 0) daysOut = 0;
            String urgency = (daysOut == 0) ? 'today'
                            : (daysOut == 1 ? 'tomorrow' : daysOut + ' days');
            String monthLabel = s.Coaching_Month__c == null ? s.Session_Type__c
                : DateTime.newInstance(s.Coaching_Month__c.year(), s.Coaching_Month__c.month(), 1).format('MMMM yyyy');
            String url = baseUrl + '/lightning/r/Coaching_Session__c/' + s.Id + '/view';

            // Notify Coachee
            if (s.Coaching_Cycle__r != null
                && s.Coaching_Cycle__r.Coachee_User__r != null
                && String.isNotBlank(s.Coaching_Cycle__r.Coachee_User__r.Email)) {
                messages.add(buildEmail(
                    s.Coaching_Cycle__r.Coachee_User__r.Email,
                    s.Coaching_Cycle__r.Coachee_User__r.FirstName,
                    monthLabel, urgency, s.Submission_Deadline__c, url, 'coachee'
                ));
            }
            // Notify Coach
            if (s.Coaching_Cycle__r != null
                && s.Coaching_Cycle__r.Coach_User__r != null
                && String.isNotBlank(s.Coaching_Cycle__r.Coach_User__r.Email)) {
                messages.add(buildEmail(
                    s.Coaching_Cycle__r.Coach_User__r.Email,
                    s.Coaching_Cycle__r.Coach_User__r.FirstName,
                    monthLabel, urgency, s.Submission_Deadline__c, url, 'coach'
                ));
            }
        }
        if (!messages.isEmpty()) Messaging.sendEmail(messages, false);
    }

    public void finish(Database.BatchableContext bc) {}

    private static Messaging.SingleEmailMessage buildEmail(String to, String firstName, String monthLabel,
                                                            String urgency, Date deadline, String url, String role) {
        String greeting = (firstName == null ? 'Hi' : 'Hi ' + firstName);
        String roleHook = (role == 'coach')
            ? 'Your coachee\'s coaching session for ' + monthLabel + ' is due ' + urgency + '.'
            : 'Your coaching session for ' + monthLabel + ' is due ' + urgency + '.';
        String body = ''
            + '<p>' + greeting.escapeHtml4() + ',</p>'
            + '<p>' + roleHook.escapeHtml4() + '</p>'
            + '<p><strong>Submission deadline:</strong> ' + deadline.format() + '</p>'
            + '<p><a href="' + url + '">Open the session in Salesforce</a></p>'
            + '<p>— Healthium L&amp;D</p>';
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ to });
        m.setSubject('Reminder: Coaching session ' + monthLabel + ' due ' + urgency);
        m.setHtmlBody(body);
        m.setSaveAsActivity(false);
        return m;
    }
}
/**
 * Send an email to the Coachee when their Coaching_Session__c transitions to
 * Status='Submitted' (i.e., the Coach finished the form). Fires on after-update
 * via CoachingSessionTrigger. Deferred via Queueable so the email send does not
 * race the framework workitem commit (memory rule: approval workitem race).
 *
 * Idempotency: each session has Rep_Notified_On_Coach_Complete__c (Checkbox).
 * The Queueable flips it to true after sending so repeated saves on an
 * already-Submitted session do not resend.
 *
 * Email template: Lightning email template
 *   Healthium_Notifications/LD_Coaching_Form_Complete_To_Rep
 * Falls back to inline HTML if the template Id cannot be resolved (so unit
 * tests in scratch orgs pass even when the template has not yet been deployed).
 *
 * Sender = org-wide default (admin sets this up in Setup → Email Administration
 * → Organization-Wide Addresses).
 */
public with sharing class CoachingSessionEmailHandler {

    @TestVisible private static final String TEMPLATE_DEV_NAME = 'LD_Coaching_Form_Complete_To_Rep';

    /**
     * Trigger entrypoint — enqueues a Queueable for any session that just
     * transitioned to Submitted and has not yet been notified. Bulk-safe.
     */
    public static void notifyCoacheeOnSubmit(List<Coaching_Session__c> newRecords, Map<Id, Coaching_Session__c> oldMap) {
        Set<Id> sessionIds = new Set<Id>();
        for (Coaching_Session__c s : newRecords) {
            if (s.Status__c != 'Submitted') continue;
            Coaching_Session__c old = (oldMap == null) ? null : oldMap.get(s.Id);
            if (old != null && old.Status__c == 'Submitted') continue;
            // Idempotency: skip records already notified.
            if (s.Rep_Notified_On_Coach_Complete__c == true) continue;
            if (s.Id == null) continue;
            sessionIds.add(s.Id);
        }
        if (sessionIds.isEmpty()) return;

        // Guard against running a Queueable from inside a Queueable / future /
        // batch context — chained Queueables are limited. In that case (rare:
        // batch lock), fall through to synchronous send.
        if (System.isFuture() || System.isBatch() || System.isScheduled() || System.isQueueable()) {
            sendNow(sessionIds);
            return;
        }
        System.enqueueJob(new SendCoacheeEmailQueueable(sessionIds));
    }

    /**
     * Queueable that performs the actual SOQL + email send + marker flip.
     * Async so it runs after the parent transaction commits (avoids workitem
     * race; lets the framework finalize Submitted_Date__c etc.).
     */
    public class SendCoacheeEmailQueueable implements Queueable, Database.AllowsCallouts {
        private Set<Id> sessionIds;
        public SendCoacheeEmailQueueable(Set<Id> ids) { this.sessionIds = ids; }
        public void execute(QueueableContext qc) {
            sendNow(this.sessionIds);
        }
    }

    /**
     * Build + send messages for the given session Ids and flip the marker.
     * @TestVisible so the test class can call directly without Queueable async.
     */
    @TestVisible
    private static void sendNow(Set<Id> sessionIds) {
        if (sessionIds == null || sessionIds.isEmpty()) return;

        List<Coaching_Session__c> sessions = [
            SELECT Id, Name, Session_Type__c, Coaching_Month__c, Submitted_Date__c,
                   Self_Score_Avg__c, Coach_Score_Avg__c, Final_Score_Avg__c,
                   Overall_Observations__c, Area_of_Development__c,
                   Rep_Notified_On_Coach_Complete__c,
                   Coaching_Cycle__r.Name,
                   Coaching_Cycle__r.Form_Type__c,
                   Coaching_Cycle__r.Coachee_User__c,
                   Coaching_Cycle__r.Coachee_User__r.Email,
                   Coaching_Cycle__r.Coachee_User__r.FirstName,
                   Coaching_Cycle__r.Coachee_User__r.LastName,
                   Coaching_Cycle__r.Coach_User__r.FirstName,
                   Coaching_Cycle__r.Coach_User__r.LastName
            FROM Coaching_Session__c
            WHERE Id IN :sessionIds
        ];
        if (sessions.isEmpty()) return;

        // Resolve template Id once. May be null in scratch orgs without the
        // template; we fall back to inline HTML in that case.
        Id templateId = null;
        for (EmailTemplate t : [
            SELECT Id FROM EmailTemplate
            WHERE DeveloperName = :TEMPLATE_DEV_NAME
            LIMIT 1
        ]) {
            templateId = t.Id;
        }

        String baseUrl = System.URL.getOrgDomainURL().toExternalForm();
        List<Messaging.SingleEmailMessage> messages = new List<Messaging.SingleEmailMessage>();
        List<Coaching_Session__c> toFlip = new List<Coaching_Session__c>();

        for (Coaching_Session__c s : sessions) {
            if (s.Rep_Notified_On_Coach_Complete__c == true) continue;
            if (s.Coaching_Cycle__r == null) continue;
            String coacheeEmail = s.Coaching_Cycle__r.Coachee_User__r != null
                ? s.Coaching_Cycle__r.Coachee_User__r.Email : null;
            Id coacheeUserId = s.Coaching_Cycle__r.Coachee_User__c;
            if (String.isBlank(coacheeEmail) || coacheeUserId == null) continue;

            Messaging.SingleEmailMessage msg = new Messaging.SingleEmailMessage();
            msg.setSaveAsActivity(false);
            // setTargetObjectId is required when using a template. Setting
            // setTreatTargetObjectAsRecipient=true means coachee user receives
            // the email at their User.Email (no Contact required).
            msg.setTargetObjectId(coacheeUserId);
            msg.setTreatTargetObjectAsRecipient(true);
            msg.setWhatId(s.Id);

            if (templateId != null) {
                msg.setTemplateId(templateId);
            } else {
                // Inline HTML fallback (legacy behavior preserved for test orgs).
                String coacheeName = safeName(
                    s.Coaching_Cycle__r.Coachee_User__r != null ? s.Coaching_Cycle__r.Coachee_User__r.FirstName : null,
                    s.Coaching_Cycle__r.Coachee_User__r != null ? s.Coaching_Cycle__r.Coachee_User__r.LastName  : null
                );
                String coachName = s.Coaching_Cycle__r.Coach_User__r != null
                    ? safeName(s.Coaching_Cycle__r.Coach_User__r.FirstName, s.Coaching_Cycle__r.Coach_User__r.LastName)
                    : 'Your Manager';
                String monthLabel = s.Coaching_Month__c == null ? s.Session_Type__c
                    : DateTime.newInstance(s.Coaching_Month__c.year(), s.Coaching_Month__c.month(), 1).format('MMMM yyyy');
                String recordUrl = baseUrl + '/lightning/r/Coaching_Session__c/' + s.Id + '/view';
                msg.setSubject('Your coaching session has been reviewed — ' + s.Name);
                msg.setHtmlBody(buildHtmlBody(coacheeName.trim(), coachName.trim(), monthLabel, s, recordUrl));
            }

            // PDF attachment — wrapped in try/catch (non-fatal).
            try {
                PageReference pdfPage = Page.CoachingSessionPDF;
                pdfPage.getParameters().put('id', s.Id);
                Blob pdfBlob = Test.isRunningTest()
                    ? Blob.valueOf('TEST_PDF_PLACEHOLDER')
                    : pdfPage.getContentAsPDF();
                Messaging.EmailFileAttachment att = new Messaging.EmailFileAttachment();
                att.setFileName('Coaching_Session_' + s.Name + '.pdf');
                att.setBody(pdfBlob);
                att.setContentType('application/pdf');
                msg.setFileAttachments(new List<Messaging.EmailFileAttachment>{ att });
            } catch (Exception e) {
                // PDF render is non-fatal; email still sends without attachment.
            }

            messages.add(msg);
            // Snapshot pre-update marker value (memory rule: bulk DML snapshot).
            // Here the marker is the only field changing, so we just stage the flip.
            toFlip.add(new Coaching_Session__c(
                Id = s.Id,
                Rep_Notified_On_Coach_Complete__c = true
            ));
        }

        if (!messages.isEmpty()) {
            Messaging.sendEmail(messages, false);
        }
        if (!toFlip.isEmpty()) {
            // allOrNone=false: a single FLS / sharing failure must not block
            // the rest of the batch from flipping their markers.
            Database.update(toFlip, false);
        }
    }

    private static String safeName(String first, String last) {
        return ((first == null ? '' : first) + ' ' + (last == null ? '' : last));
    }

    private static String buildHtmlBody(String coacheeName, String coachName, String monthLabel, Coaching_Session__c s, String url) {
        String self = s.Self_Score_Avg__c == null ? '—' : String.valueOf(s.Self_Score_Avg__c.setScale(2));
        String coach = s.Coach_Score_Avg__c == null ? '—' : String.valueOf(s.Coach_Score_Avg__c.setScale(2));
        String overall = s.Final_Score_Avg__c == null ? '—' : String.valueOf(s.Final_Score_Avg__c.setScale(2));
        String observations = String.isBlank(s.Overall_Observations__c) ? '(none recorded)' : s.Overall_Observations__c.escapeHtml4();
        String areaDev = String.isBlank(s.Area_of_Development__c) ? '(none recorded)' : s.Area_of_Development__c.escapeHtml4();

        return ''
            + '<p>Hi ' + coacheeName.escapeHtml4() + ',</p>'
            + '<p>' + coachName.escapeHtml4() + ' has reviewed your coaching form for <strong>' + monthLabel.escapeHtml4() + '</strong>.</p>'
            + '<table cellpadding="6" cellspacing="0" border="1" style="border-collapse:collapse">'
            + '<tr><th align="left">Self Score</th><td>' + self + '</td></tr>'
            + '<tr><th align="left">Coach Score</th><td>' + coach + '</td></tr>'
            + '<tr><th align="left">Final Score</th><td>' + overall + '</td></tr>'
            + '</table>'
            + '<h3>Overall Observations</h3><p>' + observations + '</p>'
            + '<h3>Area of Development</h3><p>' + areaDev + '</p>'
            + '<p><a href="' + url + '">View your session in Salesforce</a></p>'
            + '<p>— Healthium L&amp;D</p>';
    }
}
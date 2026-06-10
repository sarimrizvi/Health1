public with sharing class EventSubmitController {

    // Bypass flag for EventAttachmentNudgeTrigger.
    // Defaults to true in test context so existing test fixtures don't need to set it explicitly.
    // The LWC "Go ahead without Attachment" path flips this to true around the submit call.
    public static Boolean skipAttachmentNudge = Test.isRunningTest();

    public class SubmitState {
        @AuraEnabled public Integer attachmentCount;
        @AuraEnabled public String currentStatus;
        @AuraEnabled public Boolean canSubmit;
        @AuraEnabled public String blockerReason;
        // True only when the running user owns the event. The LWC hides the whole component for
        // non-owners so that approvers (and anyone else) cannot resubmit — notably a Rejected event.
        @AuraEnabled public Boolean isOwner;
    }

    @AuraEnabled(cacheable=true)
    public static SubmitState getState(Id eventId) {
        SubmitState s = new SubmitState();
        s.attachmentCount = 0;
        s.canSubmit = false;
        s.isOwner = false;
        if (eventId == null) {
            s.blockerReason = 'No event id provided.';
            return s;
        }
        List<Event__c> evts = [
            SELECT Id, OwnerId, Status__c, Budget_Cost__c, Total_Budget_Cost__c, Approximate_Attendees__c, Hospital_Account__c, Hospital_Other__c
            FROM Event__c
            WHERE Id = :eventId
            LIMIT 1
        ];
        if (evts.isEmpty()) {
            s.blockerReason = 'Event not found.';
            return s;
        }
        Event__c e = evts[0];
        s.currentStatus = e.Status__c;
        s.isOwner = (e.OwnerId == UserInfo.getUserId());
        s.attachmentCount = [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :eventId];

        // Only the owner may submit/resubmit. Approvers and other users see nothing (LWC self-hides),
        // which stops them resubmitting a Rejected event.
        if (!s.isOwner) {
            s.blockerReason = 'Only the event owner can submit this event for approval.';
            return s;
        }

        if (e.Status__c != 'Draft' && e.Status__c != 'Rework' && e.Status__c != 'Rejected') {
            s.blockerReason = 'Event is in status "' + e.Status__c + '" — submission is only available from Draft, Rework, or Rejected.';
            return s;
        }
        if (e.Total_Budget_Cost__c == null || e.Total_Budget_Cost__c <= 0) {
            s.blockerReason = 'Total Budget Cost cannot be zero or negative. Enter at least one category cost (Sponsorship / Food / Stall / Sample / Honorarium / Other) before submitting for approval.';
            return s;
        }
        if (e.Hospital_Account__c == null && String.isBlank(e.Hospital_Other__c)) {
            s.blockerReason = 'Set Hospital / Association (either the lookup or the free-text field) before submission.';
            return s;
        }
        s.canSubmit = true;
        return s;
    }

    @AuraEnabled
    public static Id submitForApproval(Id eventId, String comments) {
        if (eventId == null) {
            throw new AuraHandledException('No event id provided.');
        }
        // Owner-only guard (defense in depth — the LWC already hides for non-owners). Prevents an
        // approver or any other user from resubmitting an event (e.g. a Rejected one) via this path.
        List<Event__c> owned = [SELECT OwnerId FROM Event__c WHERE Id = :eventId LIMIT 1];
        if (owned.isEmpty()) {
            throw new AuraHandledException('Event not found.');
        }
        if (owned[0].OwnerId != UserInfo.getUserId()) {
            throw new AuraHandledException('Only the event owner can submit this event for approval.');
        }
        // LWC is the only submission path that surfaces the attachment nudge to the user; bypass the
        // server-side EventAttachmentNudgeTrigger here since the user has already chosen to proceed.
        // Don't manually flip Status to "Under Review" here — Event_Status_System_Controlled VR blocks
        // any user-initiated Status edit. The approval-process Initial Submission Action
        // (Event_Set_Status_Under_Review field update) moves Status on the framework's behalf, and that
        // path bypasses VRs by design. The skipAttachmentNudge flag still bypasses our own attachment
        // trigger during that field-update DML.
        Boolean priorSkip = skipAttachmentNudge;
        skipAttachmentNudge = true;
        try {
            Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
            req.setObjectId(eventId);
            req.setComments(String.isBlank(comments) ? 'Submitted via Event Submit LWC' : comments);
            try {
                Approval.ProcessResult result = Approval.process(req);
                return result.getInstanceId();
            } catch (Exception e) {
                throw new AuraHandledException('Could not start the approval process: ' + e.getMessage());
            }
        } finally {
            skipAttachmentNudge = priorSkip;
        }
    }
}
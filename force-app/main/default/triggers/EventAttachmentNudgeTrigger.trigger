trigger EventAttachmentNudgeTrigger on Event__c (before update) {
    if (EventSubmitController.skipAttachmentNudge) return;

    Set<Id> transitioningToUnderReview = new Set<Id>();
    for (Event__c e : Trigger.new) {
        Event__c old = Trigger.oldMap.get(e.Id);
        if (e.Status__c == 'Under Review' && old.Status__c != 'Under Review') {
            transitioningToUnderReview.add(e.Id);
        }
    }
    if (transitioningToUnderReview.isEmpty()) return;

    Map<Id, Integer> attachmentCount = new Map<Id, Integer>();
    for (Id eid : transitioningToUnderReview) attachmentCount.put(eid, 0);
    for (AggregateResult ar : [
        SELECT LinkedEntityId lid, COUNT(Id) cnt
        FROM ContentDocumentLink
        WHERE LinkedEntityId IN :transitioningToUnderReview
        GROUP BY LinkedEntityId
    ]) {
        attachmentCount.put((Id) ar.get('lid'), (Integer) ar.get('cnt'));
    }

    for (Event__c e : Trigger.new) {
        if (!transitioningToUnderReview.contains(e.Id)) continue;
        Integer cnt = attachmentCount.get(e.Id);
        if (cnt == null || cnt == 0) {
            e.addError(
                'You are submitting without an attachment. Please attach at least one supporting document, OR ' +
                'use the "Submit for Approval" panel on the Event page and click "Go ahead without Attachment" to confirm.'
            );
        }
    }
}
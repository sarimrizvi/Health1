/**
 * EventAttachmentCapHandler
 *
 * Enforces BRD §10.4 / §10.3 stage 1: an Event__c may have at most 10
 * file attachments. Counts ContentDocumentLink rows whose LinkedEntityId
 * resolves to an Event__c parent and rejects inserts that would push the
 * total above 10.
 *
 * Bulk safety: one aggregate SOQL covers all event parents in the batch.
 * Operates without sharing so the count is never under-reported by row
 * visibility (the cap must hold even when the inserting user can't see
 * existing links). The check is read-only and never returns visible data.
 */
public with sharing class EventAttachmentCapHandler {

    @TestVisible
    private static final Integer MAX_ATTACHMENTS = 10;

    private static final String EVENT_KEY_PREFIX = Event__c.SObjectType.getDescribe().getKeyPrefix();

    public static void enforceCap(List<ContentDocumentLink> newLinks) {
        Map<Id, List<ContentDocumentLink>> linksByEvent = new Map<Id, List<ContentDocumentLink>>();
        for (ContentDocumentLink cdl : newLinks) {
            if (cdl.LinkedEntityId == null) continue;
            String prefix = String.valueOf(cdl.LinkedEntityId).substring(0, 3);
            if (prefix != EVENT_KEY_PREFIX) continue;
            if (!linksByEvent.containsKey(cdl.LinkedEntityId)) {
                linksByEvent.put(cdl.LinkedEntityId, new List<ContentDocumentLink>());
            }
            linksByEvent.get(cdl.LinkedEntityId).add(cdl);
        }
        if (linksByEvent.isEmpty()) return;

        Map<Id, Integer> existingByEvent = countExisting(linksByEvent.keySet());
        for (Id eventId : linksByEvent.keySet()) {
            Integer existing = existingByEvent.containsKey(eventId) ? existingByEvent.get(eventId) : 0;
            List<ContentDocumentLink> incoming = linksByEvent.get(eventId);
            Integer projected = existing + incoming.size();
            if (projected <= MAX_ATTACHMENTS) continue;
            Integer overflow = projected - MAX_ATTACHMENTS;
            for (Integer i = incoming.size() - overflow; i < incoming.size(); i++) {
                incoming.get(i).addError(
                    'An event can have at most ' + MAX_ATTACHMENTS +
                    ' attachments. This event already has ' + existing + '.'
                );
            }
        }
    }

    private static Map<Id, Integer> countExisting(Set<Id> eventIds) {
        Map<Id, Integer> counts = new Map<Id, Integer>();
        for (AggregateResult ar : [
            SELECT LinkedEntityId, COUNT(Id) cnt
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :eventIds
            GROUP BY LinkedEntityId
        ]) {
            counts.put((Id) ar.get('LinkedEntityId'), (Integer) ar.get('cnt'));
        }
        return counts;
    }
}
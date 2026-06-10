public with sharing class EventDocumentChecklistController {

    public class ChecklistItem {
        @AuraEnabled public String documentType;
        @AuraEnabled public Boolean uploaded;
        @AuraEnabled public Integer count;
    }

    public class ChecklistResult {
        @AuraEnabled public List<ChecklistItem> items;
        @AuraEnabled public String helpText;
        @AuraEnabled public String status;
    }

    // Required document types per Event lifecycle (QA T16).
    // Currently only "Event Photograph" is enforced by VR (Event_Min_Photograph_On_Close).
    private static final List<String> REQUIRED_TYPES = new List<String>{
        'Event Photograph'
    };

    @AuraEnabled(cacheable=true)
    public static ChecklistResult getChecklist(Id eventId) {
        ChecklistResult res = new ChecklistResult();
        res.items = new List<ChecklistItem>();
        res.helpText = 'Upload via the Event Documents related list on this record.';

        if (eventId == null) {
            res.status = 'No event context';
            return res;
        }

        // Fetch parent event status for context.
        List<Event__c> evts = [
            SELECT Id, Status__c
            FROM Event__c
            WHERE Id = :eventId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];
        res.status = evts.isEmpty() ? null : evts[0].Status__c;

        Map<String, Integer> counts = new Map<String, Integer>();
        for (String t : REQUIRED_TYPES) {
            counts.put(t, 0);
        }
        for (AggregateResult ar : [
            SELECT Document_Type__c docType, COUNT(Id) cnt
            FROM Event_Document__c
            WHERE Event__c = :eventId
            AND Document_Type__c IN :REQUIRED_TYPES
            WITH SECURITY_ENFORCED
            GROUP BY Document_Type__c
        ]) {
            counts.put((String) ar.get('docType'), (Integer) ar.get('cnt'));
        }

        for (String t : REQUIRED_TYPES) {
            ChecklistItem ci = new ChecklistItem();
            ci.documentType = t;
            ci.count = counts.get(t);
            ci.uploaded = ci.count != null && ci.count > 0;
            res.items.add(ci);
        }
        return res;
    }
}
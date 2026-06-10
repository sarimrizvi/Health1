public with sharing class EventDocumentGuidanceController {

    public class GuidanceItem {
        @AuraEnabled public String title;
        @AuraEnabled public String body;
        @AuraEnabled public String contextNote;
    }

    @AuraEnabled(cacheable=true)
    public static List<GuidanceItem> getGuidance() {
        List<GuidanceItem> items = new List<GuidanceItem>();
        for (Document_Type_Guidance__mdt row : [
            SELECT Title__c, Body__c, Context_Note__c
            FROM Document_Type_Guidance__mdt
            WHERE Is_Active__c = true
            ORDER BY Display_Order__c ASC NULLS LAST
        ]) {
            GuidanceItem g = new GuidanceItem();
            g.title = row.Title__c;
            g.body = row.Body__c;
            g.contextNote = row.Context_Note__c;
            items.add(g);
        }
        return items;
    }
}
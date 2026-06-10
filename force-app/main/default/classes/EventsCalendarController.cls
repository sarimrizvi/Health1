public with sharing class EventsCalendarController {

    public class CalEvent {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String status;
        @AuraEnabled public String recordType;
    }

    @AuraEnabled(cacheable=true)
    public static List<CalEvent> getEventsInRange(Date startDate, Date endDate) {
        if (startDate == null || endDate == null) {
            return new List<CalEvent>();
        }
        List<CalEvent> out = new List<CalEvent>();
        for (Event__c e : [
            SELECT Id, Name, Event_Name__c, Start_Date__c, End_Date__c, Status__c, RecordType.Name
            FROM Event__c
            WHERE Start_Date__c <= :endDate
              AND (End_Date__c >= :startDate OR (End_Date__c = NULL AND Start_Date__c >= :startDate))
            ORDER BY Start_Date__c ASC
            LIMIT 500
        ]) {
            CalEvent c = new CalEvent();
            c.id = e.Id;
            c.name = String.isNotBlank(e.Event_Name__c) ? e.Event_Name__c : e.Name;
            c.startDate = e.Start_Date__c;
            c.endDate = e.End_Date__c;
            c.status = e.Status__c;
            c.recordType = e.RecordType != null ? e.RecordType.Name : null;
            out.add(c);
        }
        return out;
    }
}
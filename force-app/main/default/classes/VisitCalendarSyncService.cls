// `without sharing` — Event.OwnerId writes for non-self users require
// elevated context. Invoked only from autoLaunched flow / Apex trigger paths;
// user-facing CRUD/FLS is enforced on Visit__c upstream.
public without sharing class VisitCalendarSyncService {

    private static final Integer DEFAULT_HOUR = 9;
    private static final Integer DEFAULT_DURATION_MINUTES = 60;

    /**
     * InvocableMethod entry point kept for backwards compatibility with
     * existing record-triggered Flows (Visit_Participant_Calendar_Sync,
     * legacy Visit_Calendar_Sync). Delegates to the bulk overload.
     */
    @InvocableMethod(label='Sync Visit to Calendar' description='Creates or updates standard Event records mirroring a Visit so it appears on owner and joint-participant calendars.')
    public static void sync(List<Request> requests) {
        Set<Id> visitIds = new Set<Id>();
        for (Request r : requests) if (r.visitId != null) visitIds.add(r.visitId);
        sync(visitIds);
    }

    /**
     * Bulk-safe entry point. Call from triggers with
     * Trigger.newMap.keySet() to consume a fixed 3 SOQL queries per
     * transaction regardless of batch size (#13 SOQL-101 fix).
     */
    public static void sync(Set<Id> visitIds) {
        if (visitIds == null || visitIds.isEmpty()) return;

        Map<Id, Visit__c> visitsById = new Map<Id, Visit__c>([
            SELECT Id, OwnerId, Planned_Visit_Date__c, Duration_Hours__c,
                   Planned_Start_Time__c, Planned_End_Time__c,
                   Account__c, Account__r.Name, Contact__c, Visit_Type__c
            FROM Visit__c
            WHERE Id IN :visitIds
        ]);
        if (visitsById.isEmpty()) return;

        Map<Id, List<Id>> participantsByVisit = new Map<Id, List<Id>>();
        for (Visit_Participant__c vp : [
            SELECT Visit__c, User__c
            FROM Visit_Participant__c
            WHERE Visit__c IN :visitIds AND User__c != null
        ]) {
            if (!participantsByVisit.containsKey(vp.Visit__c)) {
                participantsByVisit.put(vp.Visit__c, new List<Id>());
            }
            participantsByVisit.get(vp.Visit__c).add(vp.User__c);
        }

        // Existing Events keyed by Visit Id + Owner -- used to update instead of duplicate
        Map<String, Event> existingByKey = new Map<String, Event>();
        for (Event e : [
            SELECT Id, WhatId, OwnerId
            FROM Event
            WHERE WhatId IN :visitIds
        ]) {
            existingByKey.put(e.WhatId + '|' + e.OwnerId, e);
        }

        List<Event> toUpsert = new List<Event>();
        for (Visit__c v : visitsById.values()) {
            if (v.Planned_Visit_Date__c == null) continue;
            Set<Id> ownerIds = new Set<Id>{ v.OwnerId };
            if (participantsByVisit.containsKey(v.Id)) {
                ownerIds.addAll(participantsByVisit.get(v.Id));
            }

            // #33: build ActivityDateTime from Planned_Start_Time when present;
            // fall back to the 9 AM default for legacy/un-timed Visits.
            DateTime startDt;
            if (v.Planned_Start_Time__c != null) {
                Time t = v.Planned_Start_Time__c;
                startDt = DateTime.newInstance(
                    v.Planned_Visit_Date__c.year(),
                    v.Planned_Visit_Date__c.month(),
                    v.Planned_Visit_Date__c.day(),
                    t.hour(), t.minute(), t.second()
                );
            } else {
                startDt = DateTime.newInstance(
                    v.Planned_Visit_Date__c.year(),
                    v.Planned_Visit_Date__c.month(),
                    v.Planned_Visit_Date__c.day(),
                    DEFAULT_HOUR, 0, 0
                );
            }

            // #33: duration preference order: Start+End diff, Duration_Hours formula, fallback 60 min.
            Integer duration = DEFAULT_DURATION_MINUTES;
            if (v.Planned_Start_Time__c != null && v.Planned_End_Time__c != null) {
                Long startMs = v.Planned_Start_Time__c.hour() * 3600000L
                             + v.Planned_Start_Time__c.minute() * 60000L
                             + v.Planned_Start_Time__c.second() * 1000L;
                Long endMs   = v.Planned_End_Time__c.hour() * 3600000L
                             + v.Planned_End_Time__c.minute() * 60000L
                             + v.Planned_End_Time__c.second() * 1000L;
                Long diffMin = (endMs - startMs) / 60000L;
                if (diffMin > 0) duration = (Integer) diffMin;
            } else if (v.Duration_Hours__c != null && v.Duration_Hours__c > 0) {
                duration = Integer.valueOf(v.Duration_Hours__c * 60);
            }
            if (duration <= 0) {
                duration = DEFAULT_DURATION_MINUTES;
            }
            String accountName = v.Account__r != null ? v.Account__r.Name : 'No Account';
            String visitType = v.Visit_Type__c != null ? v.Visit_Type__c : 'Visit';
            String subject = visitType + ': ' + accountName;

            for (Id ownerId : ownerIds) {
                String key = v.Id + '|' + ownerId;
                Event evt = existingByKey.containsKey(key)
                    ? existingByKey.get(key)
                    : new Event(WhatId = v.Id, OwnerId = ownerId);
                evt.Subject = subject;
                evt.ActivityDateTime = startDt;
                evt.DurationInMinutes = duration;
                evt.WhoId = v.Contact__c;
                evt.IsAllDayEvent = false;
                toUpsert.add(evt);
            }
        }
        if (!toUpsert.isEmpty()) upsert toUpsert;
    }

    public class Request {
        @InvocableVariable(required=true)
        public Id visitId;
    }
}
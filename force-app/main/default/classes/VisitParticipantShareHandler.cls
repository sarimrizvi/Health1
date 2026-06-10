/**
 * VisitParticipantShareHandler
 *
 * Manages Visit__Share (Manual RowCause) + calendar Event lifecycle in
 * lockstep with Visit_Participant__c DML.
 *
 *   AFTER_INSERT  — grant Edit share + create Event for User__c
 *   AFTER_UPDATE  — if User__c changed: revoke old share + delete old Event;
 *                   grant new share + create new Event
 *   AFTER_DELETE  — revoke share + delete orphan Event for User__c
 *
 * Apex managed sharing requires Modify All on parent — declared
 * `without sharing` so the share table writes don't get filtered out by the
 * invoking user's row visibility.
 */
public without sharing class VisitParticipantShareHandler {

    private static final String ROW_CAUSE = 'Manual';
    private static final String ACCESS_EDIT = 'Edit';

    public static void afterInsert(List<Visit_Participant__c> newRows) {
        if (newRows == null || newRows.isEmpty()) return;
        Map<Id, Set<Id>> usersByVisit = collect(newRows);
        if (usersByVisit.isEmpty()) return;
        grantShares(usersByVisit);
        // Event creation is handled by Visit_Participant_Calendar_Sync flow
        // (System Context — has rights to set Event.OwnerId to a non-self user).
        // Apex here only manages shares + cleanup on delete/change.
    }

    public static void afterUpdate(
        List<Visit_Participant__c> newRows,
        Map<Id, Visit_Participant__c> oldMap
    ) {
        if (newRows == null || newRows.isEmpty()) return;
        // Snapshot OLD User__c values per memory feedback_bulk_dml_snapshot.
        Map<Id, Set<Id>> revokeUsersByVisit = new Map<Id, Set<Id>>();
        Map<Id, Set<Id>> grantUsersByVisit = new Map<Id, Set<Id>>();

        for (Visit_Participant__c v : newRows) {
            Visit_Participant__c old = oldMap != null ? oldMap.get(v.Id) : null;
            if (old == null) continue;
            if (v.User__c == old.User__c) continue;
            if (old.User__c != null) {
                addToMap(revokeUsersByVisit, v.Visit__c, old.User__c);
            }
            if (v.User__c != null) {
                addToMap(grantUsersByVisit, v.Visit__c, v.User__c);
            }
        }

        if (!revokeUsersByVisit.isEmpty()) {
            revokeSharesAndEvents(revokeUsersByVisit);
        }
        if (!grantUsersByVisit.isEmpty()) {
            grantShares(grantUsersByVisit);
        }
        // Re-sync for new user's Event is handled by Visit_Participant_Calendar_Sync
        // flow (RecordAfterSave, runs in System Context).
    }

    public static void afterDelete(List<Visit_Participant__c> deletedRows) {
        if (deletedRows == null || deletedRows.isEmpty()) return;
        Map<Id, Set<Id>> usersByVisit = collect(deletedRows);
        if (usersByVisit.isEmpty()) return;
        revokeSharesAndEvents(usersByVisit);
    }

    // ---------- helpers ----------

    private static Map<Id, Set<Id>> collect(List<Visit_Participant__c> rows) {
        Map<Id, Set<Id>> usersByVisit = new Map<Id, Set<Id>>();
        for (Visit_Participant__c v : rows) {
            if (v.Visit__c == null || v.User__c == null) continue;
            addToMap(usersByVisit, v.Visit__c, v.User__c);
        }
        return usersByVisit;
    }

    private static void addToMap(Map<Id, Set<Id>> m, Id key, Id val) {
        if (!m.containsKey(key)) m.put(key, new Set<Id>());
        m.get(key).add(val);
    }

    private static void grantShares(Map<Id, Set<Id>> usersByVisit) {
        // Pre-query existing Manual shares to stay idempotent.
        Set<String> existing = new Set<String>();
        for (Visit__Share s : [
            SELECT ParentId, UserOrGroupId
            FROM Visit__Share
            WHERE ParentId IN :usersByVisit.keySet()
              AND RowCause = :ROW_CAUSE
        ]) {
            existing.add(s.ParentId + '|' + s.UserOrGroupId);
        }
        // Skip owner — they already have full access.
        Map<Id, Id> ownerByVisit = new Map<Id, Id>();
        for (Visit__c v : [SELECT Id, OwnerId FROM Visit__c WHERE Id IN :usersByVisit.keySet()]) {
            ownerByVisit.put(v.Id, v.OwnerId);
        }

        List<Visit__Share> toInsert = new List<Visit__Share>();
        for (Id visitId : usersByVisit.keySet()) {
            Id ownerId = ownerByVisit.get(visitId);
            for (Id userId : usersByVisit.get(visitId)) {
                if (userId == ownerId) continue;
                String key = visitId + '|' + userId;
                if (existing.contains(key)) continue;
                Visit__Share s = new Visit__Share();
                s.ParentId = visitId;
                s.UserOrGroupId = userId;
                s.AccessLevel = ACCESS_EDIT;
                s.RowCause = ROW_CAUSE;
                toInsert.add(s);
                existing.add(key);
            }
        }
        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, false);
        }
    }

    private static void revokeSharesAndEvents(Map<Id, Set<Id>> usersByVisit) {
        // Build a flat predicate set (ParentId, UserOrGroupId) using two filters.
        Set<Id> visitIds = usersByVisit.keySet();
        Set<Id> allUsers = new Set<Id>();
        for (Set<Id> us : usersByVisit.values()) allUsers.addAll(us);

        // Only revoke shares we own (RowCause=Manual).
        List<Visit__Share> sharesToDelete = new List<Visit__Share>();
        for (Visit__Share s : [
            SELECT Id, ParentId, UserOrGroupId
            FROM Visit__Share
            WHERE ParentId IN :visitIds
              AND UserOrGroupId IN :allUsers
              AND RowCause = :ROW_CAUSE
        ]) {
            Set<Id> us = usersByVisit.get(s.ParentId);
            if (us != null && us.contains(s.UserOrGroupId)) {
                sharesToDelete.add(s);
            }
        }
        if (!sharesToDelete.isEmpty()) {
            Database.delete(sharesToDelete, false);
        }

        // Delete orphan Events for those users on those visits.
        // BUT: keep the visit owner's own event — never delete it via this path.
        Map<Id, Id> ownerByVisit = new Map<Id, Id>();
        for (Visit__c v : [SELECT Id, OwnerId FROM Visit__c WHERE Id IN :visitIds]) {
            ownerByVisit.put(v.Id, v.OwnerId);
        }
        List<Event> eventsToDelete = new List<Event>();
        for (Event e : [
            SELECT Id, WhatId, OwnerId
            FROM Event
            WHERE WhatId IN :visitIds
              AND OwnerId IN :allUsers
        ]) {
            Set<Id> us = usersByVisit.get(e.WhatId);
            Id ownerId = ownerByVisit.get(e.WhatId);
            if (us != null && us.contains(e.OwnerId) && e.OwnerId != ownerId) {
                eventsToDelete.add(e);
            }
        }
        if (!eventsToDelete.isEmpty()) {
            Database.delete(eventsToDelete, false);
        }
    }

}
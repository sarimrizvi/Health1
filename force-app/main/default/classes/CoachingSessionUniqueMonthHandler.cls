/**
 * Enforce: at most one Submitted Coaching_Session__c per (Coachee_User, Coaching_Month).
 *
 * Fires before-insert and before-update on Coaching_Session__c. If the
 * incoming session is being transitioned to Submitted (or inserted as
 * Submitted) and another Submitted session already exists for the same
 * Coachee + Coaching_Month, the save is rejected with a clear error.
 *
 * Bulkified — works for batches of sessions across multiple coachees.
 */
public with sharing class CoachingSessionUniqueMonthHandler {

    public static void enforceUnique(List<Coaching_Session__c> newRecords, Map<Id, Coaching_Session__c> oldMap) {
        // Filter to sessions transitioning to Submitted with a populated Coaching_Month.
        List<Coaching_Session__c> candidates = new List<Coaching_Session__c>();
        Set<Id> cycleIds = new Set<Id>();
        for (Coaching_Session__c s : newRecords) {
            if (s.Status__c != 'Submitted') continue;
            if (s.Coaching_Month__c == null) continue;
            Coaching_Session__c old = (oldMap == null) ? null : oldMap.get(s.Id);
            Boolean transitioningToSubmitted = (old == null) || (old.Status__c != 'Submitted');
            if (!transitioningToSubmitted) continue;
            candidates.add(s);
            if (s.Coaching_Cycle__c != null) cycleIds.add(s.Coaching_Cycle__c);
        }
        if (candidates.isEmpty()) return;

        // Resolve coachee per cycle in one query.
        Map<Id, Id> coacheeByCycle = new Map<Id, Id>();
        for (Coaching_Cycle__c c : [
            SELECT Id, Coachee_User__c FROM Coaching_Cycle__c WHERE Id IN :cycleIds
        ]) {
            coacheeByCycle.put(c.Id, c.Coachee_User__c);
        }

        // Build lookup of (coachee|month) → list of candidate Ids in this batch
        // — to also catch in-batch duplicates.
        Map<String, Set<Id>> batchKeys = new Map<String, Set<Id>>();
        Map<Id, String> keyBySession = new Map<Id, String>();
        for (Coaching_Session__c s : candidates) {
            Id coachee = coacheeByCycle.get(s.Coaching_Cycle__c);
            if (coachee == null) continue;
            String key = coachee + '|' + s.Coaching_Month__c;
            keyBySession.put(s.Id == null ? (Id)null : s.Id, key);
            if (!batchKeys.containsKey(key)) batchKeys.put(key, new Set<Id>());
            if (s.Id != null) batchKeys.get(key).add(s.Id);
        }

        // Look up existing Submitted sessions matching any of these (coachee, month)
        // pairs — exclude the candidate session Ids themselves.
        Set<Id> coacheeIds = new Set<Id>(coacheeByCycle.values());
        Set<Date> months = new Set<Date>();
        for (Coaching_Session__c s : candidates) months.add(s.Coaching_Month__c);

        Map<String, Id> existingByKey = new Map<String, Id>();
        for (Coaching_Session__c existing : [
            SELECT Id, Coaching_Month__c, Coaching_Cycle__r.Coachee_User__c
            FROM Coaching_Session__c
            WHERE Coaching_Cycle__r.Coachee_User__c IN :coacheeIds
              AND Coaching_Month__c IN :months
              AND Status__c = 'Submitted'
        ]) {
            String key = existing.Coaching_Cycle__r.Coachee_User__c + '|' + existing.Coaching_Month__c;
            existingByKey.put(key, existing.Id);
        }

        // Apply errors.
        for (Coaching_Session__c s : candidates) {
            Id coachee = coacheeByCycle.get(s.Coaching_Cycle__c);
            if (coachee == null) continue;
            String key = coachee + '|' + s.Coaching_Month__c;
            // Existing other-record duplicate?
            if (existingByKey.containsKey(key) && existingByKey.get(key) != s.Id) {
                s.addError('A coaching session has already been submitted for this user and month.');
                continue;
            }
            // In-batch duplicate (multiple new submits for same key)?
            Set<Id> idsForKey = batchKeys.get(key);
            if (idsForKey != null && idsForKey.size() > 1 && s.Id != null) {
                Id firstId = null;
                for (Id i : idsForKey) { firstId = i; break; }
                if (s.Id != firstId) {
                    s.addError('Cannot submit two sessions for the same user and month in one save.');
                }
            }
        }
    }
}
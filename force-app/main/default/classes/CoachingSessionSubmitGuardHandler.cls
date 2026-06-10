/**
 * Enforce data-integrity rules at the Submitted transition on
 * Coaching_Session__c:
 *   - The submitter must have filled the column they own (Coachee → Self_Rating,
 *     Coach → Reviewer_Rating) for every rating row.
 *   - At least one rating row must exist (seeder ran).
 *
 * Fires before insert/update. If any of the submitter's ratings are blank, the
 * save is rejected with a clear error.
 */
public with sharing class CoachingSessionSubmitGuardHandler {

    public static void enforceAllRatingsComplete(List<Coaching_Session__c> newRecords, Map<Id, Coaching_Session__c> oldMap) {
        Set<Id> sessionIds = new Set<Id>();
        for (Coaching_Session__c s : newRecords) {
            if (s.Status__c != 'Submitted') continue;
            Coaching_Session__c old = (oldMap == null) ? null : oldMap.get(s.Id);
            if (old != null && old.Status__c == 'Submitted') continue;
            if (s.Id != null) sessionIds.add(s.Id);
        }
        if (sessionIds.isEmpty()) return;

        // Resolve coachee + coach per session so we know what the running user owns.
        Map<Id, Id> coacheeBySession = new Map<Id, Id>();
        Map<Id, Id> coachBySession = new Map<Id, Id>();
        for (Coaching_Session__c s : [
            SELECT Id, Coaching_Cycle__r.Coachee_User__c, Coaching_Cycle__r.Coach_User__c
            FROM Coaching_Session__c
            WHERE Id IN :sessionIds
        ]) {
            coacheeBySession.put(s.Id, s.Coaching_Cycle__r.Coachee_User__c);
            coachBySession.put(s.Id, s.Coaching_Cycle__r.Coach_User__c);
        }

        // Count blanks for each side per session.
        Map<Id, Integer> blankSelfBySession = new Map<Id, Integer>();
        Map<Id, Integer> blankReviewerBySession = new Map<Id, Integer>();
        for (AggregateResult ar : [
            SELECT Coaching_Session__c sessionId, COUNT(Id) cnt
            FROM Coaching_Rating__c
            WHERE Coaching_Session__c IN :sessionIds AND Self_Rating__c = null
            GROUP BY Coaching_Session__c
        ]) {
            blankSelfBySession.put((Id) ar.get('sessionId'), (Integer) ar.get('cnt'));
        }
        for (AggregateResult ar : [
            SELECT Coaching_Session__c sessionId, COUNT(Id) cnt
            FROM Coaching_Rating__c
            WHERE Coaching_Session__c IN :sessionIds AND Reviewer_Rating__c = null
            GROUP BY Coaching_Session__c
        ]) {
            blankReviewerBySession.put((Id) ar.get('sessionId'), (Integer) ar.get('cnt'));
        }

        // Also catch the zero-ratings case (no rows seeded yet).
        Map<Id, Integer> totalCountBySession = new Map<Id, Integer>();
        for (AggregateResult ar : [
            SELECT Coaching_Session__c sessionId, COUNT(Id) cnt
            FROM Coaching_Rating__c
            WHERE Coaching_Session__c IN :sessionIds
            GROUP BY Coaching_Session__c
        ]) {
            totalCountBySession.put((Id) ar.get('sessionId'), (Integer) ar.get('cnt'));
        }

        Id me = UserInfo.getUserId();
        for (Coaching_Session__c s : newRecords) {
            if (!sessionIds.contains(s.Id)) continue;
            Integer total = totalCountBySession.get(s.Id);
            if (total == null || total == 0) {
                s.addError('Cannot submit: this session has no rating rows yet.');
                continue;
            }
            Boolean meIsCoachee = (me == coacheeBySession.get(s.Id));
            Boolean meIsCoach   = (me == coachBySession.get(s.Id));
            Integer blankSelf     = blankSelfBySession.containsKey(s.Id) ? blankSelfBySession.get(s.Id) : 0;
            Integer blankReviewer = blankReviewerBySession.containsKey(s.Id) ? blankReviewerBySession.get(s.Id) : 0;

            if (meIsCoachee && blankSelf > 0) {
                s.addError('Cannot submit: ' + blankSelf + ' self rating(s) are blank. Fill all self ratings before submitting.');
            } else if (meIsCoach && blankReviewer > 0) {
                s.addError('Cannot submit: ' + blankReviewer + ' manager rating(s) are blank. Fill all manager ratings before submitting.');
            } else if (!meIsCoachee && !meIsCoach) {
                // Admin or other path — fall back to original "both must be complete" rule
                if (blankSelf > 0 || blankReviewer > 0) {
                    s.addError('Cannot submit: ' + (blankSelf + blankReviewer) + ' rating(s) are still blank.');
                }
            }
        }
    }
}
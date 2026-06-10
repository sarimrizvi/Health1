/**
 * Backend for ldRatingHistoryGrid LWC. Returns the current session's ratings
 * plus prior-session ratings within the same cycle (Baseline / S1 / S2) so
 * supervisors can see history side-by-side when entering subsequent ratings.
 * Also returns the cycle's Form_Type so the LWC can render per-form column
 * labels, and the running user's role on the cycle (Coachee / Coach / Viewer)
 * so the LWC can hide / disable columns the user is not allowed to edit.
 */
public with sharing class LDRatingHistoryController {

    public class GridResponse {
        @AuraEnabled public String formType;
        @AuraEnabled public String currentSessionType;
        @AuraEnabled public String currentSessionStatus; // 'Not Started' | 'In Progress' | 'Submitted' | 'Locked'
        @AuraEnabled public Boolean isLocked;
        @AuraEnabled public String currentUserRole; // 'Coachee' | 'Coach' | 'Viewer'
        @AuraEnabled public List<GridRow> rows;

        public GridResponse() {
            this.rows = new List<GridRow>();
        }
    }

    public class GridRow {
        @AuraEnabled public Id ratingId;
        @AuraEnabled public String competency;
        @AuraEnabled public String subCompetency;
        @AuraEnabled public Decimal displayOrder;
        @AuraEnabled public String selfRating;
        @AuraEnabled public String reviewerRating;
        @AuraEnabled public Decimal averageRating;
        @AuraEnabled public String observations;
        @AuraEnabled public Decimal baselineAvg;
        @AuraEnabled public Decimal s1Avg;
        @AuraEnabled public Decimal s2Avg;
    }

    @AuraEnabled(cacheable=true)
    public static GridResponse getRatingsForSession(Id sessionId) {
        GridResponse response = new GridResponse();
        if (sessionId == null) return response;

        List<Coaching_Rating__c> currentRatings = [
            SELECT Id, Competency__c, Sub_Competency__c,
                   Sub_Competency__r.Name, Sub_Competency__r.Description__c,
                   Sub_Competency__r.Competency__r.Display_Order__c,
                   Display_Order__c, Self_Rating__c, Reviewer_Rating__c,
                   Average_Rating__c, Observations__c,
                   Coaching_Session__r.Session_Type__c,
                   Coaching_Session__r.Sequence__c,
                   Coaching_Session__r.Status__c,
                   Coaching_Session__r.Is_Locked__c,
                   Coaching_Session__r.Coaching_Cycle__c,
                   Coaching_Session__r.Coaching_Cycle__r.Form_Type__c,
                   Coaching_Session__r.Coaching_Cycle__r.Coachee_User__c,
                   Coaching_Session__r.Coaching_Cycle__r.Coach_User__c
            FROM Coaching_Rating__c
            WHERE Coaching_Session__c = :sessionId
            ORDER BY Sub_Competency__r.Competency__r.Display_Order__c ASC NULLS LAST,
                     Display_Order__c ASC NULLS LAST,
                     Sub_Competency__r.Name ASC
        ];
        if (currentRatings.isEmpty()) {
            // No ratings yet — still return session status if the session exists.
            for (Coaching_Session__c s : [
                SELECT Session_Type__c, Status__c, Is_Locked__c FROM Coaching_Session__c
                WHERE Id = :sessionId LIMIT 1
            ]) {
                response.currentSessionType = s.Session_Type__c;
                response.currentSessionStatus = s.Status__c;
                response.isLocked = s.Is_Locked__c;
            }
            return response;
        }

        Id cycleId = currentRatings[0].Coaching_Session__r.Coaching_Cycle__c;
        Id coacheeId = currentRatings[0].Coaching_Session__r.Coaching_Cycle__r.Coachee_User__c;
        Id coachId   = currentRatings[0].Coaching_Session__r.Coaching_Cycle__r.Coach_User__c;
        Id me = UserInfo.getUserId();

        response.formType = currentRatings[0].Coaching_Session__r.Coaching_Cycle__r.Form_Type__c;
        response.currentSessionType = currentRatings[0].Coaching_Session__r.Session_Type__c;
        response.currentSessionStatus = currentRatings[0].Coaching_Session__r.Status__c;
        response.isLocked = currentRatings[0].Coaching_Session__r.Is_Locked__c;
        response.currentUserRole = (me == coacheeId) ? 'Coachee'
                                  : (me == coachId)   ? 'Coach'
                                  : 'Viewer';

        Set<Id> subCompIds = new Set<Id>();
        for (Coaching_Rating__c r : currentRatings) {
            if (r.Sub_Competency__c != null) subCompIds.add(r.Sub_Competency__c);
        }

        Map<Id, Decimal> baselineBySub = new Map<Id, Decimal>();
        Map<Id, Decimal> s1BySub = new Map<Id, Decimal>();
        Map<Id, Decimal> s2BySub = new Map<Id, Decimal>();
        if (cycleId != null && !subCompIds.isEmpty()) {
            for (Coaching_Rating__c prior : [
                SELECT Sub_Competency__c, Average_Rating__c,
                       Coaching_Session__r.Session_Type__c,
                       Coaching_Session__r.Sequence__c
                FROM Coaching_Rating__c
                WHERE Sub_Competency__c IN :subCompIds
                  AND Coaching_Session__r.Coaching_Cycle__c = :cycleId
                  AND Coaching_Session__c != :sessionId
                  AND Coaching_Session__r.Status__c IN ('Submitted','Locked')
                ORDER BY Coaching_Session__r.Sequence__c ASC
            ]) {
                // Prefer numeric Sequence__c — works for both legacy ('Baseline'/'Session 1'/'Session 2')
                // and monthly ('Month 1..6') session naming schemes. D-M6-03.
                Decimal priorSeq = prior.Coaching_Session__r != null
                                    ? prior.Coaching_Session__r.Sequence__c : null;
                String sessionType = prior.Coaching_Session__r != null
                                      ? prior.Coaching_Session__r.Session_Type__c : null;
                // Map prior sessions to the LWC's 3 prior-rating columns by sequence position.
                // Sequence 1 = baseline column; Sequence 2 = s1 column; Sequence 3 = s2 column.
                // Higher-sequence priors (Month 4, 5, etc.) are dropped; LWC currently shows only 3 prior columns.
                if (priorSeq != null) {
                    if (priorSeq == 1) {
                        baselineBySub.put(prior.Sub_Competency__c, prior.Average_Rating__c);
                    } else if (priorSeq == 2) {
                        s1BySub.put(prior.Sub_Competency__c, prior.Average_Rating__c);
                    } else if (priorSeq == 3) {
                        s2BySub.put(prior.Sub_Competency__c, prior.Average_Rating__c);
                    }
                } else if (sessionType == 'Baseline') {
                    baselineBySub.put(prior.Sub_Competency__c, prior.Average_Rating__c);
                } else if (sessionType == 'Session 1') {
                    s1BySub.put(prior.Sub_Competency__c, prior.Average_Rating__c);
                } else if (sessionType == 'Session 2') {
                    s2BySub.put(prior.Sub_Competency__c, prior.Average_Rating__c);
                }
            }
        }

        for (Coaching_Rating__c r : currentRatings) {
            GridRow row = new GridRow();
            row.ratingId = r.Id;
            row.competency = r.Competency__c;
            row.subCompetency = r.Sub_Competency__r != null ? r.Sub_Competency__r.Description__c : null;
            row.displayOrder = r.Display_Order__c;
            row.selfRating = r.Self_Rating__c;
            row.reviewerRating = r.Reviewer_Rating__c;
            row.averageRating = r.Average_Rating__c;
            row.observations = r.Observations__c;
            row.baselineAvg = baselineBySub.get(r.Sub_Competency__c);
            row.s1Avg = s1BySub.get(r.Sub_Competency__c);
            row.s2Avg = s2BySub.get(r.Sub_Competency__c);
            response.rows.add(row);
        }
        return response;
    }

    @AuraEnabled
    public static void saveRating(Id ratingId, String selfRating, String reviewerRating, String observations) {
        if (ratingId == null) return;

        Coaching_Rating__c context = [
            SELECT Id,
                   Coaching_Session__r.Coaching_Cycle__r.Coachee_User__c,
                   Coaching_Session__r.Coaching_Cycle__r.Coach_User__c
            FROM Coaching_Rating__c
            WHERE Id = :ratingId
            LIMIT 1
        ];
        Id coacheeId = context.Coaching_Session__r.Coaching_Cycle__r.Coachee_User__c;
        Id coachId   = context.Coaching_Session__r.Coaching_Cycle__r.Coach_User__c;
        Id me = UserInfo.getUserId();
        Boolean isCoachee = (me == coacheeId);
        Boolean isCoach   = (me == coachId);

        if (!isCoachee && !isCoach) {
            throw new AuraHandledException('Only the Coachee or Coach on this cycle can update ratings.');
        }

        Coaching_Rating__c rating = new Coaching_Rating__c(Id = ratingId);
        if (isCoachee && selfRating != null) {
            rating.Self_Rating__c = selfRating;
        }
        if (isCoach && reviewerRating != null) {
            rating.Reviewer_Rating__c = reviewerRating;
        }
        if (isCoach && observations != null) {
            rating.Observations__c = observations;
        }
        update rating;
    }

    /**
     * Submit a coaching session — two-stage workflow:
     *   - Coachee submit: Status -> 'Ready for Coach Review', Is_Locked stays FALSE.
     *     Coach can then still edit Reviewer_Rating and Observations.
     *   - Coach submit: Status -> 'Submitted', Is_Locked -> TRUE. VR_NoEditAfterSubmit
     *     blocks subsequent edits unless Bypass_LD_Session_Lock is held.
     *
     * Role is detected server-side from Coaching_Cycle.Coachee/Coach_User — the LWC
     * doesn't pass a role flag (single source of truth, can't be spoofed by client).
     *
     * CoachingSessionSubmitGuardHandler still runs on the Coach-stage submit (the
     * Status -> 'Submitted' transition) and enforces "all ratings complete".
     */
    @AuraEnabled
    public static void submitSession(Id sessionId) {
        if (sessionId == null) return;
        Coaching_Session__c session = [
            SELECT Id, Status__c, Is_Locked__c,
                   Coaching_Cycle__r.Coach_User__c,
                   Coaching_Cycle__r.Coachee_User__c
            FROM Coaching_Session__c
            WHERE Id = :sessionId
            LIMIT 1
        ];
        Id me = UserInfo.getUserId();
        Boolean isCoach   = (me == session.Coaching_Cycle__r.Coach_User__c);
        Boolean isCoachee = (me == session.Coaching_Cycle__r.Coachee_User__c);
        if (!isCoach && !isCoachee) {
            throw new AuraHandledException('Only the assigned Coachee or Manager can submit this session.');
        }
        if (session.Status__c == 'Submitted' || session.Status__c == 'Locked') {
            throw new AuraHandledException('This session is already submitted.');
        }

        if (isCoachee) {
            // Coachee finishes self-rating. Hand off to coach for review.
            // Do NOT lock — coach still needs to enter reviewer ratings.
            session.Status__c = 'Ready for Coach Review';
            session.Is_Locked__c = false;
        } else {
            // Coach finalises and locks. CoachingSessionSubmitGuardHandler will
            // enforce that all Reviewer_Rating values are filled before allowing
            // the Status='Submitted' transition to commit.
            session.Status__c = 'Submitted';
            session.Is_Locked__c = true;
        }

        try {
            update session;
        } catch (DmlException de) {
            // Surface the first VR/trigger message cleanly to the LWC.
            String msg = de.getNumDml() > 0 ? de.getDmlMessage(0) : de.getMessage();
            AuraHandledException ah = new AuraHandledException(msg);
            ah.setMessage(msg);
            throw ah;
        }
    }
}
/**
 * Read-only getter for the managerCoachingDashboard LWC. Returns a per-rep
 * summary for each Rep_Profile whose L1_Manager__c is the invoking user.
 *
 * Per-cycle scoring:
 *   - selfScoreAvg     = AVG(Self_Rating_Numeric__c) across the cycle's ratings
 *   - coachScoreAvg    = AVG(Reviewer_Rating_Numeric__c) across the cycle's ratings
 *   - combinedScoreAvg = (selfScoreAvg + coachScoreAvg) / 2 when both present;
 *                        otherwise whichever is populated.
 *
 * Includes both pending (Open) and completed cycles — the dashboard surfaces
 * the rep's most recent cycle regardless of status.
 */
public with sharing class ManagerCoachingDashboardController {

    @AuraEnabled(cacheable=true)
    public static List<RepCoachingSummaryDTO> getDirectReportsSummary() {
        Id managerId = UserInfo.getUserId();
        List<RepCoachingSummaryDTO> out = new List<RepCoachingSummaryDTO>();

        List<Rep_Profile__c> reps = [
            SELECT Id, Name, Rep__c, Role_Type__c, HQ_Location__c,
                (SELECT Id, Status__c, Cycle_Start_Date__c, Cycle_End_Date__c,
                        Form_Type__c, Submitted_Session_Count__c
                 FROM Coaching_Cycles__r
                 ORDER BY Cycle_Start_Date__c DESC NULLS LAST
                 LIMIT 1)
            FROM Rep_Profile__c
            WHERE L1_Manager__c = :managerId
            LIMIT 200
        ];

        Set<Id> latestCycleIds = new Set<Id>();
        for (Rep_Profile__c rp : reps) {
            if (!rp.Coaching_Cycles__r.isEmpty()) {
                latestCycleIds.add(rp.Coaching_Cycles__r[0].Id);
            }
        }

        // Self / Coach / count aggregates per cycle.
        Map<Id, Decimal> selfAvgByCycle = new Map<Id, Decimal>();
        Map<Id, Decimal> coachAvgByCycle = new Map<Id, Decimal>();
        Map<Id, Integer> ratingCountByCycle = new Map<Id, Integer>();
        if (!latestCycleIds.isEmpty()) {
            for (AggregateResult ar : [
                SELECT Coaching_Session__r.Coaching_Cycle__c cycleId,
                    AVG(Self_Rating_Numeric__c) selfAvg,
                    AVG(Reviewer_Rating_Numeric__c) coachAvg,
                    COUNT(Id) ratingCount
                FROM Coaching_Rating__c
                WHERE Coaching_Session__r.Coaching_Cycle__c IN :latestCycleIds
                GROUP BY Coaching_Session__r.Coaching_Cycle__c
            ]) {
                Id cycleId = (Id) ar.get('cycleId');
                selfAvgByCycle.put(cycleId, (Decimal) ar.get('selfAvg'));
                coachAvgByCycle.put(cycleId, (Decimal) ar.get('coachAvg'));
                ratingCountByCycle.put(cycleId, (Integer) ar.get('ratingCount'));
            }
        }

        // Pending session count per cycle (Open / Not Started — anything not Submitted/Locked).
        Map<Id, Integer> pendingByCycle = new Map<Id, Integer>();
        if (!latestCycleIds.isEmpty()) {
            for (AggregateResult ar : [
                SELECT Coaching_Cycle__c cycleId, COUNT(Id) cnt
                FROM Coaching_Session__c
                WHERE Coaching_Cycle__c IN :latestCycleIds
                  AND Status__c NOT IN ('Submitted','Locked')
                GROUP BY Coaching_Cycle__c
            ]) {
                pendingByCycle.put((Id) ar.get('cycleId'), (Integer) ar.get('cnt'));
            }
        }

        // Resolve rep names.
        Set<Id> repUserIds = new Set<Id>();
        for (Rep_Profile__c rp : reps) {
            if (rp.Rep__c != null) repUserIds.add(rp.Rep__c);
        }
        Map<Id, String> userNameById = new Map<Id, String>();
        for (User u : [SELECT Id, Name FROM User WHERE Id IN :repUserIds]) {
            userNameById.put(u.Id, u.Name);
        }

        for (Rep_Profile__c rp : reps) {
            RepCoachingSummaryDTO d = new RepCoachingSummaryDTO();
            d.repProfileId = rp.Id;
            d.repProfileName = rp.Name;
            d.repName = rp.Rep__c == null ? '(unassigned)' : userNameById.get(rp.Rep__c);
            d.roleType = rp.Role_Type__c;
            d.hqLocation = rp.HQ_Location__c;
            d.ratingCount = 0;
            d.submittedSessionCount = 0;
            d.pendingSessionCount = 0;

            if (!rp.Coaching_Cycles__r.isEmpty()) {
                Coaching_Cycle__c cc = rp.Coaching_Cycles__r[0];
                d.latestCycleStatus = cc.Status__c;
                d.latestCycleStart = cc.Cycle_Start_Date__c;
                d.latestCycleEnd = cc.Cycle_End_Date__c;
                d.formType = cc.Form_Type__c;
                d.submittedSessionCount = cc.Submitted_Session_Count__c == null
                    ? 0 : Integer.valueOf(cc.Submitted_Session_Count__c);

                if (pendingByCycle.containsKey(cc.Id)) {
                    d.pendingSessionCount = pendingByCycle.get(cc.Id);
                }

                if (selfAvgByCycle.containsKey(cc.Id)) {
                    d.selfScoreAvg = selfAvgByCycle.get(cc.Id);
                    d.coachScoreAvg = coachAvgByCycle.get(cc.Id);
                    d.ratingCount = ratingCountByCycle.get(cc.Id);

                    // Combined: average of self + coach when both present;
                    // otherwise whichever side has data.
                    if (d.selfScoreAvg != null && d.coachScoreAvg != null) {
                        d.combinedScoreAvg = (d.selfScoreAvg + d.coachScoreAvg) / 2;
                    } else if (d.selfScoreAvg != null) {
                        d.combinedScoreAvg = d.selfScoreAvg;
                    } else if (d.coachScoreAvg != null) {
                        d.combinedScoreAvg = d.coachScoreAvg;
                    }
                }
            }
            out.add(d);
        }

        return out;
    }

    /**
     * Yearly history across the invoking user's direct reports. Returns cycles
     * bucketed by calendar year (descending) with per-year roll-up of
     * count/completed/average coach score. Powers the collapsible accordion on
     * the manager dashboard. If repProfileId is supplied, scopes to that single
     * rep; otherwise scopes to all reps where L1_Manager__c = current user.
     */
    @AuraEnabled(cacheable=true)
    public static List<YearGroupDTO> getYearlyCycles(Id repProfileId) {
        Id managerId = UserInfo.getUserId();

        Set<Id> repProfileIds = new Set<Id>();
        Map<Id, String> repNameByProfile = new Map<Id, String>();
        if (repProfileId != null) {
            for (Rep_Profile__c rp : [
                SELECT Id, Name, Rep__r.Name FROM Rep_Profile__c WHERE Id = :repProfileId
            ]) {
                repProfileIds.add(rp.Id);
                repNameByProfile.put(rp.Id, rp.Rep__r != null ? rp.Rep__r.Name : rp.Name);
            }
        } else {
            for (Rep_Profile__c rp : [
                SELECT Id, Name, Rep__r.Name
                FROM Rep_Profile__c
                WHERE L1_Manager__c = :managerId
                LIMIT 200
            ]) {
                repProfileIds.add(rp.Id);
                repNameByProfile.put(rp.Id, rp.Rep__r != null ? rp.Rep__r.Name : rp.Name);
            }
        }
        if (repProfileIds.isEmpty()) return new List<YearGroupDTO>();

        List<Coaching_Cycle__c> cycles = [
            SELECT Id, Name, Status__c, Cycle_Start_Date__c, Cycle_End_Date__c,
                   Form_Type__c, Half_Year__c, Submitted_Session_Count__c, Rep_Profile__c
            FROM Coaching_Cycle__c
            WHERE Rep_Profile__c IN :repProfileIds
            ORDER BY Cycle_Start_Date__c DESC NULLS LAST
            LIMIT 500
        ];

        Set<Id> cycleIds = new Set<Id>();
        for (Coaching_Cycle__c cc : cycles) cycleIds.add(cc.Id);

        Map<Id, Decimal> coachAvgByCycle = new Map<Id, Decimal>();
        if (!cycleIds.isEmpty()) {
            for (AggregateResult ar : [
                SELECT Coaching_Session__r.Coaching_Cycle__c cycleId,
                       AVG(Reviewer_Rating_Numeric__c) coachAvg
                FROM Coaching_Rating__c
                WHERE Coaching_Session__r.Coaching_Cycle__c IN :cycleIds
                GROUP BY Coaching_Session__r.Coaching_Cycle__c
            ]) {
                coachAvgByCycle.put((Id) ar.get('cycleId'), (Decimal) ar.get('coachAvg'));
            }
        }

        Map<Integer, YearGroupDTO> byYear = new Map<Integer, YearGroupDTO>();
        for (Coaching_Cycle__c cc : cycles) {
            Integer yr = cc.Cycle_Start_Date__c == null ? 0 : cc.Cycle_Start_Date__c.year();
            YearGroupDTO yg = byYear.get(yr);
            if (yg == null) {
                yg = new YearGroupDTO();
                yg.year = yr;
                yg.label = yr == 0 ? 'Undated' : String.valueOf(yr);
                yg.cycles = new List<CycleRowDTO>();
                yg.totalCycles = 0;
                yg.completed = 0;
                byYear.put(yr, yg);
            }

            CycleRowDTO row = new CycleRowDTO();
            row.id = cc.Id;
            row.name = cc.Name;
            row.status = cc.Status__c;
            row.formType = cc.Form_Type__c;
            row.halfYear = cc.Half_Year__c;
            row.startDate = cc.Cycle_Start_Date__c;
            row.endDate = cc.Cycle_End_Date__c;
            row.repName = repNameByProfile.get(cc.Rep_Profile__c);
            row.submittedCount = cc.Submitted_Session_Count__c == null
                ? 0 : Integer.valueOf(cc.Submitted_Session_Count__c);
            row.coachScoreAvg = coachAvgByCycle.get(cc.Id);
            yg.cycles.add(row);

            yg.totalCycles++;
            if (cc.Status__c == 'Closed' || cc.Status__c == 'Completed') yg.completed++;
        }

        // Per-year avg coach score (across cycles that have data).
        List<YearGroupDTO> out = new List<YearGroupDTO>();
        List<Integer> years = new List<Integer>(byYear.keySet());
        years.sort();
        // Descending order
        for (Integer i = years.size() - 1; i >= 0; i--) {
            YearGroupDTO yg = byYear.get(years[i]);
            Decimal sum = 0; Integer n = 0;
            for (CycleRowDTO r : yg.cycles) {
                if (r.coachScoreAvg != null) { sum += r.coachScoreAvg; n++; }
            }
            yg.avgCoachScore = (n > 0) ? sum.divide(n, 2) : null;
            out.add(yg);
        }
        return out;
    }

    public class YearGroupDTO {
        @AuraEnabled public Integer year;
        @AuraEnabled public String label;
        @AuraEnabled public Integer totalCycles;
        @AuraEnabled public Integer completed;
        @AuraEnabled public Decimal avgCoachScore;
        @AuraEnabled public List<CycleRowDTO> cycles;
    }

    public class CycleRowDTO {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String status;
        @AuraEnabled public String formType;
        @AuraEnabled public String halfYear;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String repName;
        @AuraEnabled public Integer submittedCount;
        @AuraEnabled public Decimal coachScoreAvg;
    }
}
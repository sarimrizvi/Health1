/**
 * RepCoverageController
 *
 * Apex controller for the repCoverageKpiWidget LWC (ACT-002 AC73).
 * Returns rollup metrics for the running user over the trailing 30 days:
 *   - daysInField     : distinct calendar dates with >= 1 Completed Visit
 *   - accountsVisited : distinct Accounts with >= 1 Completed Visit
 *   - physiciansVisited: distinct Contacts with >= 1 Completed Visit
 *   - totalVisits     : total Completed Visits in window
 *
 * Parameter-shape: primitive parameters, DTO outbound per
 * .claude/standards/apex.md §"@AuraEnabled parameter shape".
 *
 * SOQL: one AggregateResult query for COUNT + distinct Account/Contact
 * counters. Days-in-field derived in Apex because inline SOQL does not
 * accept DAY_ONLY(convertTimezone(Datetime)) — the Apex parser rejects
 * the nested function even though the REST endpoint supports it.
 *
 * Sharing
 * -------
 * `with sharing` — "my coverage" must only count Visits the running user
 * can see.
 */
public with sharing class RepCoverageController {

    private static final Integer WINDOW_DAYS = 30;

    @AuraEnabled(cacheable=true)
    public static RepCoverageDTO getMyCoverageLast30Days() {
        RepCoverageDTO out = new RepCoverageDTO();
        out.windowDays         = WINDOW_DAYS;
        out.daysInField        = 0;
        out.accountsVisited    = 0;
        out.physiciansVisited  = 0;
        out.totalVisits        = 0;

        Id me = UserInfo.getUserId();
        Datetime since = Datetime.now().addDays(-WINDOW_DAYS);

        for (AggregateResult ar : [
            SELECT COUNT(Id)                  total,
                   COUNT_DISTINCT(Account__c) accounts,
                   COUNT_DISTINCT(Contact__c) contacts
            FROM Visit__c
            WHERE OwnerId = :me
              AND Visit_Status__c = 'Completed'
              AND Check_Out_Time__c >= :since
        ]) {
            out.totalVisits       = toInt(ar.get('total'));
            out.accountsVisited   = toInt(ar.get('accounts'));
            out.physiciansVisited = toInt(ar.get('contacts'));
        }

        Set<Date> distinctDays = new Set<Date>();
        for (Visit__c v : [
            SELECT Check_Out_Time__c
            FROM Visit__c
            WHERE OwnerId = :me
              AND Visit_Status__c = 'Completed'
              AND Check_Out_Time__c >= :since
        ]) {
            if (v.Check_Out_Time__c != null) {
                distinctDays.add(v.Check_Out_Time__c.date());
            }
        }
        out.daysInField = distinctDays.size();
        return out;
    }

    private static Integer toInt(Object o) {
        return o == null ? 0 : ((Integer) o);
    }
}
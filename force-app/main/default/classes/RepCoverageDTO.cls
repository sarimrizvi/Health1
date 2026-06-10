/**
 * RepCoverageDTO
 *
 * Outbound DTO for repCoverageKpiWidget — rolling 30-day coverage
 * counters for the running user.
 */
public class RepCoverageDTO {
    @AuraEnabled public Integer windowDays;
    @AuraEnabled public Integer totalVisits;
    @AuraEnabled public Integer daysInField;
    @AuraEnabled public Integer accountsVisited;
    @AuraEnabled public Integer physiciansVisited;
}
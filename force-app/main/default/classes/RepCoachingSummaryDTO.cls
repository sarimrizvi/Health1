/**
 * Outbound DTO for the managerCoachingDashboard LWC.
 */
public class RepCoachingSummaryDTO {
    @AuraEnabled public Id repProfileId;
    @AuraEnabled public String repProfileName;
    @AuraEnabled public String repName;
    @AuraEnabled public String roleType;
    @AuraEnabled public String hqLocation;
    @AuraEnabled public String formType;
    @AuraEnabled public String latestCycleStatus;
    @AuraEnabled public Date latestCycleStart;
    @AuraEnabled public Date latestCycleEnd;
    @AuraEnabled public Integer submittedSessionCount;
    @AuraEnabled public Integer pendingSessionCount;
    @AuraEnabled public Decimal selfScoreAvg;
    @AuraEnabled public Decimal coachScoreAvg;
    @AuraEnabled public Decimal combinedScoreAvg;
    @AuraEnabled public Integer ratingCount;
}
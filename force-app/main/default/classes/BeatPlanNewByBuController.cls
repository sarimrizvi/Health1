public with sharing class BeatPlanNewByBuController {
    private static final Map<String, String> BU_TO_RT = new Map<String, String>{
        'AS' => 'Domestic_AS_Beat_Plan',
        'IB' => 'IB_Beat_Plan',
        'Sironix' => 'Domestic_AS_Beat_Plan'
    };

    @AuraEnabled(cacheable=true)
    public static Id getRtIdForCurrentUser() {
        return resolveRtId(getBuForCurrentUser());
    }

    @TestVisible
    private static String getBuForCurrentUser() {
        for (User u : [SELECT BU__c FROM User WHERE Id = :UserInfo.getUserId() LIMIT 1]) {
            return u.BU__c;
        }
        return null;
    }

    @TestVisible
    private static Id resolveRtId(String bu) {
        String devName = (bu != null && BU_TO_RT.containsKey(bu))
            ? BU_TO_RT.get(bu)
            : 'Domestic_AS_Beat_Plan';
        for (RecordType rt : [
            SELECT Id FROM RecordType
            WHERE SobjectType = 'Beat_Plan__c'
              AND DeveloperName = :devName
              AND IsActive = true
            LIMIT 1
        ]) {
            return rt.Id;
        }
        return null;
    }
}
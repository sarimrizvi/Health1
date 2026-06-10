trigger CoachingCycleShareTrigger on Coaching_Cycle__c (after insert, after update) {
    CoachingCycleShareHandler.maintainShares(Trigger.new, Trigger.oldMap);
}
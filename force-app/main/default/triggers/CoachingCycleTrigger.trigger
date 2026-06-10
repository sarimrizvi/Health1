trigger CoachingCycleTrigger on Coaching_Cycle__c (before insert, before update, after insert) {
    if (Trigger.isBefore) {
        CoachingCycleDefaultsHandler.setDefaults(Trigger.new);
    } else if (Trigger.isAfter && Trigger.isInsert) {
        CoachingCycleDefaultsHandler.createMonthlySessions(Trigger.new);
    }
}
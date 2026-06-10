trigger CoachingSessionTrigger on Coaching_Session__c (before insert, before update, after update) {
    if (Trigger.isBefore) {
        CoachingSessionUniqueMonthHandler.enforceUnique(Trigger.new, Trigger.oldMap);
        CoachingSessionSubmitGuardHandler.enforceAllRatingsComplete(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        // D-M6-05 — wire up the previously-orphaned email handler.
        CoachingSessionEmailHandler.notifyCoacheeOnSubmit(Trigger.new, Trigger.oldMap);
    }
}
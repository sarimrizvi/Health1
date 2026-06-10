/**
 * VisitTrigger — dispatches to VisitTriggerHandler.
 * AFTER_INSERT added for Visit_Participant auto-seed (QA #29 + #30).
 */
trigger VisitTrigger on Visit__c (before insert, before update, after insert) {
    new VisitTriggerHandler().run();
}
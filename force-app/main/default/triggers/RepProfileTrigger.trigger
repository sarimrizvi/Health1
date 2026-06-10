/**
 * RepProfileTrigger
 *
 * One-line dispatch trigger for Rep_Profile__c. Delegates all logic to
 * {@link RepProfileTriggerHandler}. Introduced by slice S4-LDC-01a.
 *
 * No business logic in the trigger itself per `.claude/standards/apex.md`.
 */
trigger RepProfileTrigger on Rep_Profile__c (before insert, before update) {
    new RepProfileTriggerHandler().run();
}
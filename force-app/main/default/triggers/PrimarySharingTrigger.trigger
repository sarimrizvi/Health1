/**
 * PrimarySharingTrigger
 *
 * One-line dispatch trigger for Primary_Sharing__c. Delegates integrity
 * enforcement to {@link PrimarySharingTriggerHandler}. Introduced by
 * slice S4-PSI-02a per CLAUDE.md naming + one-trigger-per-object policy.
 */
trigger PrimarySharingTrigger on Primary_Sharing__c (before insert, before update) {
    new PrimarySharingTriggerHandler().run();
}
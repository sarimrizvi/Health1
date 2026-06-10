/**
 * SampleRequestTrigger
 *
 * One-line dispatch trigger for Sample_Request__c. Delegates all logic to
 * {@link SampleRequestTriggerHandler}. Introduced by slice S2-SRA-01 as a
 * skeleton — real business logic (dispatch-time inventory increment, etc.)
 * arrives in S2-SRA-02 once SampleInventoryService exists.
 */
trigger SampleRequestTrigger on Sample_Request__c (before insert, before update, after update) {
    new SampleRequestTriggerHandler().run();
}
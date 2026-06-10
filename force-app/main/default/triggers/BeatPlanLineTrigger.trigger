/**
 * BeatPlanLineTrigger
 *
 * After Beat_Plan_Auto_Generate_Visits flow sets BPL.Generated_Visit__c,
 * this trigger pushes Start_Time__c + End_Time__c into the linked Visit__c
 * as Planned_Start_Time__c + Planned_End_Time__c.
 *
 * Built as Apex (not Flow) because Salesforce Flow's recordCreates
 * inputAssignments rejects Time-field cross-record references with a
 * misleading "X can't be a Text" error (D-QA-Followup).
 *
 * QA Tracker Visit #2.
 */
trigger BeatPlanLineTrigger on Beat_Plan_Line__c (after insert, after update) {
    BeatPlanLineTriggerHandler.run();
}
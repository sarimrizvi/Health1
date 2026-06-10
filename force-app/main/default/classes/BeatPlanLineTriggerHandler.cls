public with sharing class BeatPlanLineTriggerHandler {

    public static void run() {
        if (!Trigger.isExecuting) return;
        if (Trigger.isAfter && (Trigger.isInsert || Trigger.isUpdate)) {
            stampVisitPlannedTimes((List<Beat_Plan_Line__c>) Trigger.new,
                                   (Map<Id, Beat_Plan_Line__c>) Trigger.oldMap);
        }
    }

    private static void stampVisitPlannedTimes(List<Beat_Plan_Line__c> news, Map<Id, Beat_Plan_Line__c> olds) {
        Map<Id, Visit__c> toUpdate = new Map<Id, Visit__c>();
        for (Beat_Plan_Line__c bpl : news) {
            if (bpl.Generated_Visit__c == null) continue;
            Beat_Plan_Line__c old = (olds == null) ? null : olds.get(bpl.Id);
            Boolean newlyLinked = (old == null) || (old.Generated_Visit__c == null);
            if (!newlyLinked) continue;
            // QA Tracker Visit #7 — also flow Notes / Joint_Visit_Planned / Additional_Visit_Participants
            toUpdate.put(bpl.Generated_Visit__c, new Visit__c(
                Id = bpl.Generated_Visit__c,
                Planned_Start_Time__c          = bpl.Start_Time__c,
                Planned_End_Time__c            = bpl.End_Time__c,
                Planned_Notes__c               = bpl.Notes__c,
                Joint_Visit_Planned__c         = bpl.Joint_Visit_Planned__c,
                Additional_Visit_Participants__c = bpl.Additional_Visit_Participants__c
            ));
        }
        if (!toUpdate.isEmpty()) update toUpdate.values();
    }
}
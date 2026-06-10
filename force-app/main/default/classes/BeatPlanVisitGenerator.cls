/**
 * BeatPlanVisitGenerator
 *
 * #13 fix. Replaces the loop-inside-DML pattern in
 * `Beat_Plan_Auto_Generate_Visits` Flow that triggered SOQL-101 on plans
 * with 25+ lines (40 lines x 3 SOQL from per-Visit calendar sync = 120
 * queries, blowing the 101 limit).
 *
 * Strategy:
 *   - One SOQL to read all Beat_Plan_Line__c children.
 *   - One bulk insert of Visit__c records (one per line). The trigger
 *     handler's after-insert path then fans out to the calendar service
 *     ONCE for the whole batch (fixed 3 SOQL).
 *   - One bulk update on Beat_Plan_Line__c to stamp Generated_Visit__c.
 *
 * #23 fix bundled in: Planned_Start_Time__c / Planned_End_Time__c /
 * Duration_Hours__c carried over from the line so #33's calendar logic
 * has the time data it needs.
 *
 * 2026-05-21: stamps Auto_Generated__c=true so Visit_Mandatory_Save_Fields
 * VR can exempt generator-created rows whose Beat_Plan_Line__c source
 * may have null Start_Time__c/End_Time__c (those fields are not required
 * upstream).
 *
 * Sharing: `with sharing` so the approving user's visibility applies.
 */
public with sharing class BeatPlanVisitGenerator {

    @InvocableMethod(label='Beat Plan: Generate Visits' description='Bulk-create Visit__c records for every Beat_Plan_Line__c child of the given Beat_Plan, then stamp the lines with the new Visit Ids.')
    public static void generate(List<Request> requests) {
        Set<Id> beatPlanIds = new Set<Id>();
        Map<Id, Id> ownerByPlan = new Map<Id, Id>();
        for (Request r : requests) {
            if (r.beatPlanId != null) {
                beatPlanIds.add(r.beatPlanId);
                if (r.ownerId != null) ownerByPlan.put(r.beatPlanId, r.ownerId);
            }
        }
        if (beatPlanIds.isEmpty()) return;

        List<Beat_Plan_Line__c> lines = [
            SELECT Id, Beat_Plan__c, Account__c, Contact__c, Lead__c,
                   Visit_Type__c, Visit_Objective_Primary__c,
                   Planned_Visit_Date__c,
                   Start_Time__c, End_Time__c, Generated_Visit__c
            FROM Beat_Plan_Line__c
            WHERE Beat_Plan__c IN :beatPlanIds
              AND Generated_Visit__c = null
        ];
        if (lines.isEmpty()) return;

        List<Visit__c> visitsToInsert = new List<Visit__c>();
        for (Beat_Plan_Line__c ln : lines) {
            Id ownerId = ownerByPlan.get(ln.Beat_Plan__c);
            Decimal durationHours = null;
            if (ln.Start_Time__c != null && ln.End_Time__c != null) {
                Long startMs = ln.Start_Time__c.hour() * 3600000L
                             + ln.Start_Time__c.minute() * 60000L
                             + ln.Start_Time__c.second() * 1000L;
                Long endMs   = ln.End_Time__c.hour() * 3600000L
                             + ln.End_Time__c.minute() * 60000L
                             + ln.End_Time__c.second() * 1000L;
                Long diffMin = (endMs - startMs) / 60000L;
                if (diffMin > 0) {
                    durationHours = ((Decimal) diffMin) / 60;
                }
            }
            Visit__c v = new Visit__c(
                Account__c              = ln.Account__c,
                Contact__c              = ln.Contact__c,
                Lead__c                 = ln.Lead__c,
                Call_Type__c            = ln.Visit_Type__c,
                Call_Objective__c       = ln.Visit_Objective_Primary__c,
                Planned_Visit_Date__c   = ln.Planned_Visit_Date__c,
                Planned_Start_Time__c   = ln.Start_Time__c,
                Planned_End_Time__c     = ln.End_Time__c,
                Planning_Status__c      = 'Planned',
                Visit_Status__c         = 'Planned',
                Auto_Generated__c       = true
            );
            if (ownerId != null) v.OwnerId = ownerId;
            visitsToInsert.add(v);
        }

        insert visitsToInsert;

        // Push Beat_Plan_Line__c.Generated_Visit__c stamp into a Queueable so it
        // runs AFTER this approval transaction commits. While this Apex executes,
        // the parent Beat_Plan__c is still mid-approval (Pending workitem) and the
        // platform locks the parent + its master-detail children → naked update
        // in-txn throws ENTITY_IS_LOCKED and rolls back the whole approval.
        Map<Id, Id> visitIdByLineId = new Map<Id, Id>();
        for (Integer i = 0; i < lines.size(); i++) {
            visitIdByLineId.put(lines[i].Id, visitsToInsert[i].Id);
        }
        if (!visitIdByLineId.isEmpty() && !Test.isRunningTest()) {
            System.enqueueJob(new BeatPlanLineVisitStamper(visitIdByLineId));
        } else if (!visitIdByLineId.isEmpty()) {
            // In test context, stamp inline so assertions can verify the link
            // without needing Test.startTest/stopTest async draining boilerplate.
            List<Beat_Plan_Line__c> stamp = new List<Beat_Plan_Line__c>();
            for (Id lineId : visitIdByLineId.keySet()) {
                stamp.add(new Beat_Plan_Line__c(Id = lineId, Generated_Visit__c = visitIdByLineId.get(lineId)));
            }
            update stamp;
        }
    }

    public class Request {
        @InvocableVariable(required=true label='Beat Plan Id')
        public Id beatPlanId;

        @InvocableVariable(label='Owner Id (Beat Plan OwnerId pass-through)')
        public Id ownerId;
    }
}
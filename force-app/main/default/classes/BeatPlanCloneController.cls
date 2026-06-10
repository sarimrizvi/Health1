/**
 * Apex backend for the "Clone with Data" custom Quick Action on Beat_Plan__c.
 * Clones a Beat_Plan (and all its Beat_Plan_Line__c children) into a new Draft
 * Weekly plan starting on the chosen Monday. Each line's Planned_Visit_Date
 * shifts by (chosen_date - source_plan_start) days.
 */
public with sharing class BeatPlanCloneController {

    @AuraEnabled(cacheable=true)
    public static Beat_Plan__c getMostRecentWeeklyPlan() {
        List<Beat_Plan__c> plans = [
            SELECT Id, Name, Plan_Week_Start__c, Status__c
            FROM Beat_Plan__c
            WHERE OwnerId = :UserInfo.getUserId() AND Plan_Period__c = 'Weekly'
            ORDER BY Plan_Week_Start__c DESC NULLS LAST, CreatedDate DESC
            LIMIT 1
        ];
        return plans.isEmpty() ? null : plans[0];
    }

    @AuraEnabled
    public static Id cloneWithData(Id sourcePlanId, Date newWeekStart) {
        if (sourcePlanId == null || newWeekStart == null) {
            throw new AuraHandledException('Source plan and new week start are required.');
        }
        // Block same-week duplicates for this user.
        List<Beat_Plan__c> existing = [
            SELECT Id FROM Beat_Plan__c
            WHERE OwnerId = :UserInfo.getUserId()
              AND Plan_Period__c = 'Weekly'
              AND Plan_Week_Start__c = :newWeekStart
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            throw new AuraHandledException('You already have a Weekly Beat Plan starting on ' + newWeekStart.format() + '. Pick a different Monday or delete the existing plan first.');
        }

        Beat_Plan__c source = [
            SELECT Id, Plan_Week_Start__c FROM Beat_Plan__c WHERE Id = :sourcePlanId LIMIT 1
        ];
        if (source.Plan_Week_Start__c == null) {
            throw new AuraHandledException('Source plan has no Plan_Week_Start — cannot compute date shift.');
        }
        Integer shiftDays = source.Plan_Week_Start__c.daysBetween(newWeekStart);

        Beat_Plan__c newPlan = new Beat_Plan__c(
            OwnerId = UserInfo.getUserId(),
            Plan_Period__c = 'Weekly',
            Plan_Week_Start__c = newWeekStart,
            Status__c = 'Draft'
        );
        try {
            insert newPlan;
        } catch (DmlException de) {
            throw new AuraHandledException(de.getNumDml() > 0 ? de.getDmlMessage(0) : de.getMessage());
        }

        List<Beat_Plan_Line__c> sourceLines = [
            SELECT Account__c, Contact__c, Lead__c, Planned_Visit_Date__c,
                   Visit_Type__c, Visit_Objective_Primary__c, Notes__c, Start_Time__c, End_Time__c,
                   Joint_Visit_Planned__c, Additional_Visit_Participants__c
            FROM Beat_Plan_Line__c
            WHERE Beat_Plan__c = :sourcePlanId
        ];
        if (!sourceLines.isEmpty()) {
            List<Beat_Plan_Line__c> newLines = new List<Beat_Plan_Line__c>();
            for (Beat_Plan_Line__c sl : sourceLines) {
                Beat_Plan_Line__c nl = new Beat_Plan_Line__c(
                    Beat_Plan__c = newPlan.Id,
                    Account__c = sl.Account__c,
                    Contact__c = sl.Contact__c,
                    Lead__c = sl.Lead__c,
                    Planned_Visit_Date__c = sl.Planned_Visit_Date__c == null ? null : sl.Planned_Visit_Date__c.addDays(shiftDays),
                    Visit_Type__c = sl.Visit_Type__c,
                    Visit_Objective_Primary__c = sl.Visit_Objective_Primary__c,
                    Notes__c = sl.Notes__c,
                    Start_Time__c = sl.Start_Time__c,
                    End_Time__c = sl.End_Time__c,
                    Joint_Visit_Planned__c = sl.Joint_Visit_Planned__c,
                    Additional_Visit_Participants__c = sl.Additional_Visit_Participants__c
                );
                newLines.add(nl);
            }
            try {
                insert newLines;
            } catch (DmlException de) {
                throw new AuraHandledException(de.getNumDml() > 0 ? de.getDmlMessage(0) : de.getMessage());
            }
        }
        return newPlan.Id;
    }
}
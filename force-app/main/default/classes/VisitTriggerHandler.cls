/**
 * VisitTriggerHandler
 *
 * Trigger handler for `Visit__c`.
 *
 *   BEFORE_INSERT — default Planning_Status, populate Distance_From_Hospital
 *                   (S2-VPE-02).
 *   BEFORE_UPDATE — recompute distance only when Geo or Account changes.
 *   AFTER_INSERT  — auto-seed Self + Manager Visit_Participant__c rows via
 *                   VisitParticipantSeederHandler (QA #29 + #30).
 *
 * Sharing: with sharing.
 */
public with sharing class VisitTriggerHandler {

    public void run() {
        String key = 'Visit__c.' + String.valueOf(Trigger.operationType);
        if (TriggerContext.hasExecuted(key)) {
            return;
        }
        TriggerContext.setExecuted(key);

        switch on Trigger.operationType {
            when BEFORE_INSERT {
                defaultPlanningStatus((List<Visit__c>) Trigger.new);
                GeoValidationService.populateDistanceFromHospital(
                    (List<Visit__c>) Trigger.new
                );
            }
            when BEFORE_UPDATE {
                handleBeforeUpdate(
                    (List<Visit__c>) Trigger.new,
                    (Map<Id, Visit__c>) Trigger.oldMap
                );
            }
            when AFTER_INSERT {
                // QA #30 (2026-05-22): seeder disabled — auto-creating Self + Manager
                // Visit_Participant rows was not required per BA. New Visits start with
                // an empty Participants list; reps add only the participants they need.
                // Visit Owner still gets a calendar Event via VisitCalendarSyncService
                // (owner is added to the fanout set independently of any Self row).
                // VisitParticipantSeederHandler.seedOnInsert((List<Visit__c>) Trigger.new);
            }
            when else {
                // Other after-* phases intentionally unsubscribed.
            }
        }
    }

    private void handleBeforeUpdate(List<Visit__c> newVisits, Map<Id, Visit__c> oldMap) {
        if (newVisits == null || oldMap == null || newVisits.isEmpty()) {
            return;
        }
        List<Visit__c> needsRecompute = new List<Visit__c>();
        for (Visit__c v : newVisits) {
            Visit__c prior = oldMap.get(v.Id);
            if (prior == null) {
                continue;
            }
            Boolean geoChanged =
                v.Geo_Location__Latitude__s  != prior.Geo_Location__Latitude__s
             || v.Geo_Location__Longitude__s != prior.Geo_Location__Longitude__s;
            if (geoChanged || v.Account__c != prior.Account__c) {
                needsRecompute.add(v);
            }
        }
        GeoValidationService.populateDistanceFromHospital(needsRecompute);
    }

    private void defaultPlanningStatus(List<Visit__c> newVisits) {
        for (Visit__c v : newVisits) {
            if (v.Planning_Status__c == null) {
                v.Planning_Status__c = 'Ad-hoc';
            }
        }
    }
}
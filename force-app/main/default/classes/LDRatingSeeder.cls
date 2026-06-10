public with sharing class LDRatingSeeder {

    @InvocableMethod(label='Seed Coaching Ratings From Sub-Competencies' description='Creates one Coaching_Rating__c per active Sub-Competency whose parent Competency form type contains the cycle form type.')
    public static void seedRatings(List<Request> requests) {
        Set<Id> sessionIds = new Set<Id>();
        for (Request r : requests) sessionIds.add(r.sessionId);

        Map<Id, Coaching_Session__c> sessionsById = new Map<Id, Coaching_Session__c>([
            SELECT Id, Coaching_Cycle__r.Form_Type__c
            FROM Coaching_Session__c
            WHERE Id IN :sessionIds
        ]);

        Set<String> formTypes = new Set<String>();
        for (Coaching_Session__c s : sessionsById.values()) {
            if (s.Coaching_Cycle__r != null && s.Coaching_Cycle__r.Form_Type__c != null) {
                for (String v : s.Coaching_Cycle__r.Form_Type__c.split(';')) {
                    if (String.isNotBlank(v)) formTypes.add(v);
                }
            }
        }
        if (formTypes.isEmpty()) return;

        List<Sub_Competency_Master__c> matchingSubs = [
            SELECT Id, Competency__r.Form_Type__c
            FROM Sub_Competency_Master__c
            WHERE Is_Active__c = true
              AND Competency__r.Is_Active__c = true
        ];

        List<Coaching_Rating__c> toInsert = new List<Coaching_Rating__c>();
        for (Coaching_Session__c session : sessionsById.values()) {
            String sessionForm = session.Coaching_Cycle__r != null ? session.Coaching_Cycle__r.Form_Type__c : null;
            if (String.isBlank(sessionForm)) continue;
            Set<String> sessionForms = new Set<String>(sessionForm.split(';'));
            for (Sub_Competency_Master__c sub : matchingSubs) {
                String subForm = sub.Competency__r != null ? sub.Competency__r.Form_Type__c : null;
                if (String.isBlank(subForm)) continue;
                Boolean overlap = false;
                for (String v : subForm.split(';')) {
                    if (sessionForms.contains(v)) { overlap = true; break; }
                }
                if (!overlap) continue;
                toInsert.add(new Coaching_Rating__c(
                    Coaching_Session__c = session.Id,
                    Sub_Competency__c = sub.Id
                ));
            }
        }
        if (!toInsert.isEmpty()) insert toInsert;
    }

    public class Request {
        @InvocableVariable(required=true)
        public Id sessionId;
    }
}
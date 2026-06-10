public with sharing class CoachingSessionPDFController {

    public class RatingRow {
        public String subCompetency { get; set; }
        public String selfRating { get; set; }
        public String reviewerRating { get; set; }
        public Decimal averageRating { get; set; }
        public String observations { get; set; }
    }

    public class ActionPlanRow {
        public String competencyName { get; set; }
        public String status { get; set; }
        public String actionPlan { get; set; }
    }

    public List<RatingRow> ratings { get; private set; }
    public List<ActionPlanRow> actionPlans { get; private set; }

    public CoachingSessionPDFController(ApexPages.StandardController stdController) {
        Id sessionId = stdController.getId();
        ratings = new List<RatingRow>();
        actionPlans = new List<ActionPlanRow>();
        if (sessionId == null) return;

        for (Coaching_Rating__c r : [
            SELECT Id, Self_Rating__c, Reviewer_Rating__c, Average_Rating__c, Observations__c,
                   Sub_Competency__r.Description__c
            FROM Coaching_Rating__c
            WHERE Coaching_Session__c = :sessionId
            ORDER BY Display_Order__c ASC NULLS LAST
        ]) {
            RatingRow row = new RatingRow();
            row.subCompetency = r.Sub_Competency__r != null ? r.Sub_Competency__r.Description__c : '';
            row.selfRating = r.Self_Rating__c;
            row.reviewerRating = r.Reviewer_Rating__c;
            row.averageRating = r.Average_Rating__c;
            row.observations = r.Observations__c;
            ratings.add(row);
        }

        for (Coaching_Action_Plan__c ap : [
            SELECT Id, Status__c, Action_Plan__c, Competency__r.Name
            FROM Coaching_Action_Plan__c
            WHERE Coaching_Session__c = :sessionId
        ]) {
            ActionPlanRow row = new ActionPlanRow();
            row.competencyName = ap.Competency__r != null ? ap.Competency__r.Name : '';
            row.status = ap.Status__c;
            row.actionPlan = ap.Action_Plan__c;
            actionPlans.add(row);
        }
    }
}
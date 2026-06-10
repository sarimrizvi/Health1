/**
 * BeatPlanVisitGeneratorTest
 *
 * #13 governor-limit regression test: a 40-line Beat Plan must auto-
 * generate 40 Visits + 40 calendar Events within the 101 SOQL budget.
 * Also verifies #23 (Planned_Start/End/Duration carry-through) and #33
 * (Event ActivityDateTime built from Planned_Start_Time, not the
 * hardcoded 9 AM default).
 */
@IsTest
private class BeatPlanVisitGeneratorTest {

    @IsTest
    static void fortyLineBeatPlanFitsInGovernor() {
        Account a = new Account(Name='Beat Plan Auto-Gen Hospital');
        insert a;

        // Plan_Week_Start__c must be a Monday for the Weekly plan validation.
        Date monday = Date.today();
        while (Datetime.newInstance(monday, Time.newInstance(0,0,0,0)).format('EEEE') != 'Monday') {
            monday = monday.addDays(1);
        }
        Beat_Plan__c bp = new Beat_Plan__c(
            Status__c = 'Draft',
            Plan_Period__c = 'Weekly',
            Plan_Week_Start__c = monday
        );
        insert bp;

        List<Beat_Plan_Line__c> lines = new List<Beat_Plan_Line__c>();
        for (Integer i = 0; i < 40; i++) {
            lines.add(new Beat_Plan_Line__c(
                Beat_Plan__c            = bp.Id,
                Account__c              = a.Id,
                Visit_Type__c           = 'Sales Call',
                Planned_Visit_Date__c   = Date.today().addDays(20 + i),
                Start_Time__c           = Time.newInstance(10, 0, 0, 0),
                End_Time__c             = Time.newInstance(11, 30, 0, 0)
            ));
        }
        insert lines;

        BeatPlanVisitGenerator.Request r = new BeatPlanVisitGenerator.Request();
        r.beatPlanId = bp.Id;
        r.ownerId    = UserInfo.getUserId();

        Test.startTest();
        Integer queriesBefore = Limits.getQueries();
        BeatPlanVisitGenerator.generate(new List<BeatPlanVisitGenerator.Request>{ r });
        Integer queriesAfter = Limits.getQueries();
        Test.stopTest();

        Integer used = queriesAfter - queriesBefore;
        System.assert(used < 101,
            'Bulk 40-line generate must stay well under SOQL-101; used ' + used);

        List<Visit__c> generated = [
            SELECT Id, Planned_Visit_Date__c, Planned_Start_Time__c,
                   Planned_End_Time__c, Account__c
            FROM Visit__c
            WHERE Account__c = :a.Id
        ];
        System.assertEquals(40, generated.size(), 'One Visit per line');
        for (Visit__c v : generated) {
            System.assertNotEquals(null, v.Planned_Start_Time__c,
                '#23: Planned_Start_Time must be populated from line');
            System.assertNotEquals(null, v.Planned_End_Time__c,
                '#23: Planned_End_Time must be populated from line');
        }

        Integer lineWithRef = [
            SELECT COUNT()
            FROM Beat_Plan_Line__c
            WHERE Beat_Plan__c = :bp.Id AND Generated_Visit__c != null
        ];
        System.assertEquals(40, lineWithRef, 'All lines stamped back with Generated_Visit__c');

        // #33: Events created by the after-insert trigger must reflect the
        // planned start time, not 9 AM.
        Set<Id> visitIds = new Set<Id>();
        for (Visit__c v : generated) visitIds.add(v.Id);
        List<Event> events = [
            SELECT WhatId, ActivityDateTime, DurationInMinutes
            FROM Event
            WHERE WhatId IN :visitIds
        ];
        System.assertEquals(40, events.size(), 'One Event per Visit owner');
        for (Event e : events) {
            System.assertEquals(10, e.ActivityDateTime.hour(),
                '#33: Event hour must be 10 (Planned_Start_Time), not 9');
            System.assertEquals(90, e.DurationInMinutes,
                '#33: 10:00 -> 11:30 = 90-minute Event');
        }
    }
}
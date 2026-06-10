@isTest
private class CoachingSubmitWindowCheckerTest {

    @isTest
    static void result_returned_for_each_request() {
        List<CoachingSubmitWindowChecker.Request> reqs = new List<CoachingSubmitWindowChecker.Request>();
        CoachingSubmitWindowChecker.Request r1 = new CoachingSubmitWindowChecker.Request();
        r1.sessionDate = Date.today().addMonths(-1);
        reqs.add(r1);
        CoachingSubmitWindowChecker.Request r2 = new CoachingSubmitWindowChecker.Request();
        r2.sessionDate = null;
        reqs.add(r2);

        Test.startTest();
        List<CoachingSubmitWindowChecker.Result> results = CoachingSubmitWindowChecker.check(reqs);
        Test.stopTest();

        System.assertEquals(2, results.size(), 'should return one result per request');
        System.assertEquals(true, results[1].withinWindow, 'null session date defaults to within-window');
    }

    @isTest
    static void deadline_calculated_for_past_session() {
        CoachingSubmitWindowChecker.Request r = new CoachingSubmitWindowChecker.Request();
        r.sessionDate = Date.newInstance(2026, 1, 15);

        Test.startTest();
        List<CoachingSubmitWindowChecker.Result> results = CoachingSubmitWindowChecker.check(new List<CoachingSubmitWindowChecker.Request>{ r });
        Test.stopTest();

        System.assertNotEquals(null, results[0].deadlineDate, 'deadline must be computed');
        System.assert(results[0].deadlineDate >= Date.newInstance(2026, 2, 1), 'deadline must be in Feb 2026 or later');
        System.assert(results[0].deadlineDate <= Date.newInstance(2026, 2, 10), 'deadline within first ~10 calendar days of next month');
    }
}
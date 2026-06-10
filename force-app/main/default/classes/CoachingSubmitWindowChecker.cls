public with sharing class CoachingSubmitWindowChecker {

    public class Request {
        @InvocableVariable(required=true)
        public Date sessionDate;
    }

    public class Result {
        @InvocableVariable
        public Boolean withinWindow;
        @InvocableVariable
        public Date deadlineDate;
    }

    @InvocableMethod(label='Check Coaching Submit Window' description='Returns whether NOW is within the first 3 business days of (session-date month + 1) using the default BusinessHours.')
    public static List<Result> check(List<Request> reqs) {
        List<Result> results = new List<Result>();

        Id bhId;
        for (BusinessHours bh : [SELECT Id FROM BusinessHours WHERE IsDefault = true LIMIT 1]) {
            bhId = bh.Id;
        }

        DateTime nowDt = DateTime.now();

        for (Request r : reqs) {
            Result res = new Result();
            if (r.sessionDate == null || bhId == null) {
                res.withinWindow = true;
                results.add(res);
                continue;
            }
            Date nextMonthStart = r.sessionDate.toStartOfMonth().addMonths(1);
            Date deadlineDate = nthBusinessDayOnOrAfter(bhId, nextMonthStart, 3);
            res.deadlineDate = deadlineDate;
            DateTime endOfDeadline = DateTime.newInstance(deadlineDate, Time.newInstance(23, 59, 59, 0));
            res.withinWindow = (nowDt <= endOfDeadline);
            results.add(res);
        }
        return results;
    }

    private static Date nthBusinessDayOnOrAfter(Id bhId, Date start, Integer n) {
        Date cursor = start;
        Integer counted = 0;
        Integer safety = 0;
        while (counted < n && safety < 31) {
            DateTime probe = DateTime.newInstance(cursor, Time.newInstance(12, 0, 0, 0));
            if (BusinessHours.isWithin(bhId, probe)) {
                counted++;
                if (counted == n) {
                    return cursor;
                }
            }
            cursor = cursor.addDays(1);
            safety++;
        }
        return cursor;
    }
}
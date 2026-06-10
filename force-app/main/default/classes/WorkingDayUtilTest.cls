@IsTest
private class WorkingDayUtilTest {

    @IsTest
    static void saturdayIsWorking_sundayIsNot() {
        // 2026-05-09 is a Saturday, 2026-05-10 is a Sunday.
        WorkingDayUtil.primeCache(new Set<Date>());
        System.assertEquals(true, WorkingDayUtil.isWorkingDay(Date.newInstance(2026, 5, 9)),
            'Saturday must be a working day');
        System.assertEquals(false, WorkingDayUtil.isWorkingDay(Date.newInstance(2026, 5, 10)),
            'Sunday must not be a working day');
    }

    @IsTest
    static void holidayIsNotWorking() {
        Date holiday = Date.newInstance(2026, 1, 26); // Republic Day (Mon)
        WorkingDayUtil.primeCache(new Set<Date>{ holiday });
        System.assertEquals(false, WorkingDayUtil.isWorkingDay(holiday));
    }

    @IsTest
    static void addWorkingDaysSkipsSunday() {
        // From Saturday 2026-05-09, add 1 working day -> Monday 2026-05-11 (skips Sunday)
        WorkingDayUtil.primeCache(new Set<Date>());
        Date result = WorkingDayUtil.addWorkingDays(Date.newInstance(2026, 5, 9), 1);
        System.assertEquals(Date.newInstance(2026, 5, 11), result);
    }

    @IsTest
    static void nthWorkingDayOfMonthMay2026() {
        // May 2026: 1=Fri, 2=Sat, 3=Sun, 4=Mon
        // 1st working day = May 1, 2nd = May 2 (Sat), 3rd = May 4 (skip Sun)
        WorkingDayUtil.primeCache(new Set<Date>());
        Date third = WorkingDayUtil.nthWorkingDayOfMonth(Date.newInstance(2026, 5, 1), 3);
        System.assertEquals(Date.newInstance(2026, 5, 4), third,
            '3rd working day of May 2026 is Mon May 4 (Fri-1, Sat-2, [Sun-3 skip], Mon-4)');
    }

    @IsTest
    static void firstWorkingDayOnOrAfterAdvancesPastSunday() {
        WorkingDayUtil.primeCache(new Set<Date>());
        Date sunday = Date.newInstance(2026, 5, 10);
        System.assertEquals(Date.newInstance(2026, 5, 11),
            WorkingDayUtil.firstWorkingDayOnOrAfter(sunday));
    }

    @IsTest
    static void nullSafeReturns() {
        WorkingDayUtil.primeCache(new Set<Date>());
        System.assertEquals(false, WorkingDayUtil.isWorkingDay(null));
        System.assertEquals(null, WorkingDayUtil.nthWorkingDayOfMonth(null, 3));
        System.assertEquals(null, WorkingDayUtil.firstWorkingDayOnOrAfter(null));
    }
}
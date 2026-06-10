/**
 * Working-day calendar utility for L&D coaching submission deadlines.
 *
 * Definition (per business rule):
 *   - Saturday is a working day.
 *   - Sunday is non-working.
 *   - Any date in the standard Salesforce `Holiday` object (non-recurring)
 *     OR matching a recurring annual Holiday is non-working.
 *
 * Public methods:
 *   - isWorkingDay(Date d)
 *   - addWorkingDays(Date from, Integer count)        // count >= 0
 *   - nthWorkingDayOfMonth(Date inMonth, Integer n)   // n is 1-based
 *   - firstWorkingDayOnOrAfter(Date d)
 *
 * Holiday lookup is cached per transaction; the first call seeds the cache,
 * subsequent calls reuse it. Bulkified — safe to call inside triggers/flows.
 */
public with sharing class WorkingDayUtil {

    // Lazy-loaded cache: holiday dates seen in this transaction.
    private static Set<Date> holidayDates;

    @TestVisible
    private static void primeCache(Set<Date> dates) {
        holidayDates = dates == null ? new Set<Date>() : new Set<Date>(dates);
    }

    private static Set<Date> getHolidays() {
        if (holidayDates != null) return holidayDates;
        holidayDates = new Set<Date>();
        for (Holiday h : [SELECT ActivityDate, IsRecurrence, RecurrenceStartDate, RecurrenceEndDateOnly,
                                 RecurrenceMonthOfYear, RecurrenceDayOfMonth
                          FROM Holiday]) {
            if (!h.IsRecurrence && h.ActivityDate != null) {
                holidayDates.add(h.ActivityDate);
            }
            // Recurring holidays: expand for the current + next year.
            if (h.IsRecurrence && h.RecurrenceMonthOfYear != null && h.RecurrenceDayOfMonth != null) {
                Integer thisYear = Date.today().year();
                for (Integer y : new List<Integer>{ thisYear, thisYear + 1 }) {
                    Integer monthNum = monthIndex(h.RecurrenceMonthOfYear);
                    if (monthNum == 0) continue;
                    try {
                        holidayDates.add(Date.newInstance(y, monthNum, h.RecurrenceDayOfMonth));
                    } catch (Exception e) {
                        // Invalid date (e.g. Feb 30) — skip.
                    }
                }
            }
        }
        return holidayDates;
    }

    private static Integer monthIndex(String monthName) {
        if (monthName == null) return 0;
        Map<String, Integer> monthMap = new Map<String, Integer>{
            'January' => 1, 'February' => 2, 'March' => 3, 'April' => 4,
            'May' => 5, 'June' => 6, 'July' => 7, 'August' => 8,
            'September' => 9, 'October' => 10, 'November' => 11, 'December' => 12
        };
        return monthMap.containsKey(monthName) ? monthMap.get(monthName) : 0;
    }

    public static Boolean isWorkingDay(Date d) {
        if (d == null) return false;
        DateTime dt = DateTime.newInstance(d.year(), d.month(), d.day());
        String day = dt.format('EEEE');
        if (day == 'Sunday') return false;
        if (getHolidays().contains(d)) return false;
        return true; // Mon-Sat (excluding holidays)
    }

    public static Date addWorkingDays(Date startDate, Integer count) {
        if (startDate == null || count == null || count < 0) return startDate;
        Date cursor = startDate;
        Integer added = 0;
        while (added < count) {
            cursor = cursor.addDays(1);
            if (isWorkingDay(cursor)) added++;
        }
        return cursor;
    }

    public static Date firstWorkingDayOnOrAfter(Date d) {
        if (d == null) return null;
        Date cursor = d;
        while (!isWorkingDay(cursor)) cursor = cursor.addDays(1);
        return cursor;
    }

    public static Date nthWorkingDayOfMonth(Date inMonth, Integer n) {
        if (inMonth == null || n == null || n <= 0) return null;
        Date cursor = Date.newInstance(inMonth.year(), inMonth.month(), 1);
        Integer count = 0;
        Integer monthOf = inMonth.month();
        while (cursor.month() == monthOf) {
            if (isWorkingDay(cursor)) {
                count++;
                if (count == n) return cursor;
            }
            cursor = cursor.addDays(1);
        }
        return null; // Month doesn't have n working days (extreme edge case).
    }
}
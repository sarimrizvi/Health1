/**
 * Before-save defaults + after-insert session creation for Coaching_Cycle__c.
 *
 * setDefaults() (before-save):
 *   - Auto-populates Rep_Profile from the Coachee's profile
 *   - Auto-maps BU from User.BU__c (AS/Sironix/IB) to cycle BU values
 *   - Auto-fills Coach with the Coachee's User.ManagerId when blank
 *
 * createMonthlySessions() (after-insert):
 *   - Creates 6 monthly Coaching_Session__c rows per new cycle
 *   - Coaching_Month is the 1st of each month from Cycle_Start_Date
 *   - Submission_Deadline is the 3rd working day of the FOLLOWING month
 *     (computed via WorkingDayUtil — Saturdays count, Sundays + Holiday rows
 *     don't)
 *   - Triggers LDRatingSeeder to populate the rating rows per the cycle's
 *     Form_Type
 */
public with sharing class CoachingCycleDefaultsHandler {

    private static final Map<String, String> USER_BU_TO_CYCLE_BU = new Map<String, String>{
        'AS' => 'Advanced Surgery',
        'Sironix' => 'Sironix',
        'IB' => 'International Business'
    };

    // User.Team_Type__c value (multipicklist; first matching entry wins) → Coaching_Cycle.Team__c (single picklist)
    private static final Map<String, String> USER_TEAMTYPE_TO_CYCLE_TEAM = new Map<String, String>{
        'Dom-Tender Team'              => 'Tender',
        'Dom-Endo Team'                => 'Endo',
        'Dom-Corporate Team'           => 'Key Accounts',
        'Dom-Hospital Team N & E'      => 'Trade',
        'Dom-Hospital Team S1 S2 & W'  => 'Trade',
        'Sironix-DOM Core'             => 'Sironix Core',
        'Sironix-DOM Speciality'       => 'Sironix Speciality',
        'Sironix-DOM Tender'           => 'Sironix Tender',
        'IB-OEM US & ANZ'              => 'IB-OEM',
        'IB-OEM EU'                    => 'IB-OEM',
        'IB-OEM IPP'                   => 'IB-OEM',
        'IB-Branded UK'                => 'IB-Branded',
        'IB-Branded Chile'             => 'IB-Branded',
        'IB-Branded LATAM'             => 'IB-Branded',
        'IB-Branded Central America'   => 'IB-Branded',
        'IB-Branded APAC'              => 'IB-Branded',
        'IB-Branded Africa'            => 'IB-Branded',
        'IB-Branded ME & CIS'          => 'IB-Branded'
    };

    // QA 2026-05-21 — Fauzan: "Team is not getting populated".
    // Root cause: ~99% of real users have User.Team_Type__c = NULL (the
    // multipicklist above is rarely set). User.Division__c is the populated
    // restricted-picklist field that already carries the team signal. Fall
    // back to Division when Team_Type yields no hit, so Team__c populates
    // for every user with a Division set.
    private static final Map<String, String> USER_DIVISION_TO_CYCLE_TEAM = new Map<String, String>{
        'Trade'              => 'Trade',
        'Tender'             => 'Tender',
        'Endo'               => 'Endo',
        'Key Accounts'       => 'Key Accounts',
        'Key Accounts CV'    => 'Key Accounts',
        'Sironix_Core'       => 'Sironix Core',
        'Sironix_Speciality' => 'Sironix Speciality',
        'Sironix_Tender'     => 'Sironix Tender',
        'IB_OEM'             => 'IB-OEM',
        'IB_Branded'         => 'IB-Branded'
    };

    // User.Division__c → Coaching_Cycle.Sub_BU__c (only unambiguous mappings; others left blank for admin)
    private static final Map<String, String> USER_DIVISION_TO_SUB_BU = new Map<String, String>{
        'Endo'             => 'Endo',
        'Key Accounts CV'  => 'CV'
    };

    private static final List<String> SESSION_TYPES = new List<String>{
        'Month 1', 'Month 2', 'Month 3', 'Month 4', 'Month 5', 'Month 6'
    };

    // Form_Type__c picklist values (must match Coaching_Cycle__c.Form_Type__c).
    @TestVisible
    private static final String FORM_FRONTLINE_TRADE  = 'Frontline — Trade/KA/Endo/Sironix';
    @TestVisible
    private static final String FORM_FRONTLINE_TENDER = 'Frontline — Tender';
    @TestVisible
    private static final String FORM_SALES_LEADER     = 'Sales Leader — FLM/SLM';

    public static void setDefaults(List<Coaching_Cycle__c> newRecords) {
        Set<Id> coacheeIds = new Set<Id>();
        for (Coaching_Cycle__c c : newRecords) {
            if (c.Coachee_User__c != null) coacheeIds.add(c.Coachee_User__c);
        }
        if (coacheeIds.isEmpty()) return;

        Map<Id, User> userById = new Map<Id, User>([
            SELECT Id, BU__c, ManagerId, Team_Type__c, Division__c FROM User WHERE Id IN :coacheeIds
        ]);

        Map<Id, Rep_Profile__c> repProfileByUser = new Map<Id, Rep_Profile__c>();
        for (Rep_Profile__c rp : [SELECT Id, Rep__c, Role_Type__c FROM Rep_Profile__c WHERE Rep__c IN :coacheeIds]) {
            repProfileByUser.put(rp.Rep__c, rp);
        }

        for (Coaching_Cycle__c c : newRecords) {
            if (c.Coachee_User__c == null) continue;
            User coachee = userById.get(c.Coachee_User__c);
            Rep_Profile__c rp = repProfileByUser.get(c.Coachee_User__c);

            if (c.Rep_Profile__c == null && rp != null) {
                c.Rep_Profile__c = rp.Id;
            }
            if (c.BU__c == null && coachee != null) {
                String userBu = coachee.BU__c;
                if (userBu != null && USER_BU_TO_CYCLE_BU.containsKey(userBu)) {
                    c.BU__c = USER_BU_TO_CYCLE_BU.get(userBu);
                }
            }
            if (c.Coach_User__c == null && coachee != null && coachee.ManagerId != null) {
                c.Coach_User__c = coachee.ManagerId;
            }
            if (String.isBlank(c.Half_Year__c) && c.Cycle_Start_Date__c != null) {
                Integer m = c.Cycle_Start_Date__c.month();
                c.Half_Year__c = (m >= 4 && m <= 9) ? 'April – September' : 'October – March';
            }
            // Reverse path: when user picks Half_Year on New form, fill the date range.
            if (c.Cycle_Start_Date__c == null && String.isNotBlank(c.Half_Year__c)) {
                Date today = Date.today();
                Integer y = today.year();
                Integer m = today.month();
                if (c.Half_Year__c == 'April – September') {
                    Integer yr = (m >= 10) ? y + 1 : y;
                    c.Cycle_Start_Date__c = Date.newInstance(yr, 4, 1);
                    c.Cycle_End_Date__c = Date.newInstance(yr, 9, 30);
                } else if (c.Half_Year__c == 'October – March') {
                    Integer yr = (m < 4) ? y - 1 : y;
                    c.Cycle_Start_Date__c = Date.newInstance(yr, 10, 1);
                    c.Cycle_End_Date__c = Date.newInstance(yr + 1, 3, 31);
                }
            }
            // Team__c — try Team_Type__c (multipicklist) first; fall back to Division__c.
            if (String.isBlank(c.Team__c) && coachee != null) {
                if (String.isNotBlank(coachee.Team_Type__c)) {
                    for (String t : coachee.Team_Type__c.split(';')) {
                        String mapped = USER_TEAMTYPE_TO_CYCLE_TEAM.get(t.trim());
                        if (mapped != null) { c.Team__c = mapped; break; }
                    }
                }
                if (String.isBlank(c.Team__c) && String.isNotBlank(coachee.Division__c)) {
                    String mappedDiv = USER_DIVISION_TO_CYCLE_TEAM.get(coachee.Division__c);
                    if (mappedDiv != null) c.Team__c = mappedDiv;
                }
            }
            if (String.isBlank(c.Sub_BU__c) && coachee != null && coachee.Division__c != null) {
                String subBu = USER_DIVISION_TO_SUB_BU.get(coachee.Division__c);
                if (subBu != null) c.Sub_BU__c = subBu;
            }
            // POC QA — IB/AS users were getting cycles without Form_Type, so
            // LDRatingSeeder couldn't seed any Coaching_Rating rows → blank
            // coaching form. Derive from Rep_Profile.Role_Type + User.Team_Type
            // so every auto-created cycle has a valid Form_Type.
            if (String.isBlank(c.Form_Type__c)) {
                c.Form_Type__c = deriveFormType(
                    rp == null ? null : rp.Role_Type__c,
                    coachee == null ? null : coachee.Team_Type__c
                );
            }
        }
    }

    /**
     * Derive Form_Type__c from Rep_Profile.Role_Type__c + User.Team_Type__c.
     *
     * Rules (per L&D docs and POC QA tracker):
     *   - Manager roles (FLM / SLM / BU Head)            → 'Sales Leader — FLM/SLM'
     *   - Frontline Rep on a Tender team                 → 'Frontline — Tender'
     *   - Frontline Rep on any other team (incl. IB/AS)  → 'Frontline — Trade/KA/Endo/Sironix'
     *   - Unknown / missing role                         → 'Frontline — Trade/KA/Endo/Sironix' (safe default)
     *
     * IB and AS users do NOT get their own form — they share the Frontline /
     * Sales-Leader forms, with the correct one selected via this method.
     */
    @TestVisible
    private static String deriveFormType(String roleType, String teamTypeMultiselect) {
        if (roleType != null && (
                roleType == 'FLM (First Line Manager)' ||
                roleType == 'SLM (Second Line Manager)' ||
                roleType == 'BU Head')) {
            return FORM_SALES_LEADER;
        }
        if (String.isNotBlank(teamTypeMultiselect)) {
            for (String t : teamTypeMultiselect.split(';')) {
                String trimmed = t.trim();
                if (trimmed == 'Dom-Tender Team' ||
                    trimmed == 'Sironix-DOM Tender' ||
                    trimmed == 'Tender' ||
                    trimmed == 'Sironix_Tender') {
                    return FORM_FRONTLINE_TENDER;
                }
            }
        }
        return FORM_FRONTLINE_TRADE;
    }

    public static void createMonthlySessions(List<Coaching_Cycle__c> newCycles) {
        List<Coaching_Session__c> sessionsToCreate = new List<Coaching_Session__c>();
        for (Coaching_Cycle__c c : newCycles) {
            if (c.Cycle_Start_Date__c == null) continue;
            Date monthStart = Date.newInstance(c.Cycle_Start_Date__c.year(),
                                                c.Cycle_Start_Date__c.month(), 1);
            for (Integer i = 0; i < 6; i++) {
                Date coachingMonth = monthStart.addMonths(i);
                Date windowOpen = coachingMonth;
                Date nextMonthStart = coachingMonth.addMonths(1);
                Date submissionDeadline = WorkingDayUtil.nthWorkingDayOfMonth(nextMonthStart, 3);

                sessionsToCreate.add(new Coaching_Session__c(
                    Coaching_Cycle__c       = c.Id,
                    Session_Type__c         = SESSION_TYPES[i],
                    Sequence__c             = i + 1,
                    Coaching_Month__c       = coachingMonth,
                    Window_Open_Date__c     = windowOpen,
                    Submission_Deadline__c  = submissionDeadline,
                    Status__c               = 'Not Started'
                ));
            }
        }
        if (sessionsToCreate.isEmpty()) return;
        insert sessionsToCreate;

        // Seed rating rows per session via the existing invocable seeder.
        List<LDRatingSeeder.Request> seederRequests = new List<LDRatingSeeder.Request>();
        for (Coaching_Session__c s : sessionsToCreate) {
            LDRatingSeeder.Request r = new LDRatingSeeder.Request();
            r.sessionId = s.Id;
            seederRequests.add(r);
        }
        LDRatingSeeder.seedRatings(seederRequests);
    }
}
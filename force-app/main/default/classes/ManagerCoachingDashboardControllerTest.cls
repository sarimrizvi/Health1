/**
 * ManagerCoachingDashboardControllerTest — S4-LDC-03.
 *
 * Exercises getDirectReportsSummary() which takes no parameters and uses
 * UserInfo.getUserId() server-side. To simulate two users (manager + rep),
 * the test class provisions a test manager + rep User pair, then switches
 * the running user via System.runAs.
 */
@IsTest
private class ManagerCoachingDashboardControllerTest {

    private static User makeTestUser(String uniqueSuffix) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            FirstName  = 'Test',
            LastName   = 'User ' + uniqueSuffix,
            Email      = 'test+' + uniqueSuffix + '@healthium.invalid',
            Username   = 'test+' + uniqueSuffix + '@healthium.invalid.' + System.currentTimeMillis(),
            Alias      = uniqueSuffix.left(8),
            ProfileId  = p.Id,
            TimeZoneSidKey      = 'America/Los_Angeles',
            LocaleSidKey        = 'en_US',
            EmailEncodingKey    = 'UTF-8',
            LanguageLocaleKey   = 'en_US'
        );
        insert u;
        return u;
    }

    @IsTest
    static void testEmptyWhenManagerHasNoReports() {
        User manager = makeTestUser('mgr1');

        List<RepCoachingSummaryDTO> result;
        System.runAs(manager) {
            Test.startTest();
            result = ManagerCoachingDashboardController.getDirectReportsSummary();
            Test.stopTest();
        }

        System.assertEquals(0, result.size(), 'Manager with zero reports should see an empty list');
    }

    @IsTest
    static void testReturnsSummaryForDirectReports() {
        User manager = makeTestUser('mgr2');
        User rep     = makeTestUser('rep2');
        // Set User.ManagerId so the Coach_Must_Be_Users_Manager VR passes when
        // we set Coach_User__c on the cycle below.
        rep.ManagerId = manager.Id;
        update rep;

        // Master data must exist outside runAs (manager profile may not have create perm).
        Competency_Master__c comp = new Competency_Master__c(
            Name = 'Dashboard Test Comp', Form_Type__c = 'Frontline — Tender',
            Display_Order__c = 1, Is_Active__c = true
        );
        insert comp;
        Sub_Competency_Master__c sub1 = new Sub_Competency_Master__c(
            Competency__c = comp.Id, Display_Order__c = 1,
            Is_Active__c = true, Description__c = 'Sub 1'
        );
        Sub_Competency_Master__c sub2 = new Sub_Competency_Master__c(
            Competency__c = comp.Id, Display_Order__c = 2,
            Is_Active__c = true, Description__c = 'Sub 2'
        );
        insert new List<Sub_Competency_Master__c>{ sub1, sub2 };

        Rep_Profile__c rp;
        Coaching_Cycle__c cc;
        Coaching_Session__c session;
        System.runAs(manager) {
            rp = new Rep_Profile__c(
                Rep__c = rep.Id,
                L1_Manager__c = manager.Id,
                Role_Type__c = 'Frontline Rep',
                HQ_Location__c = 'Bangalore'
            );
            insert rp;

            cc = new Coaching_Cycle__c(
                Rep_Profile__c = rp.Id,
                Coachee_User__c = rep.Id,
                Coach_User__c = manager.Id,
                Cycle_Start_Date__c = Date.today().toStartOfMonth(),
                Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
                Status__c = 'Open',
                Session_Completed__c = false,
                Form_Type__c = 'Frontline — Tender'
            );
            insert cc;

            // Cycle trigger auto-creates 6 monthly sessions; pick the first.
            session = [
                SELECT Id FROM Coaching_Session__c
                WHERE Coaching_Cycle__c = :cc.Id
                ORDER BY Sequence__c ASC LIMIT 1
            ];

            insert new List<Coaching_Rating__c>{
                new Coaching_Rating__c(Coaching_Session__c = session.Id, Sub_Competency__c = sub1.Id,
                    Self_Rating__c = '2', Reviewer_Rating__c = '2'),
                new Coaching_Rating__c(Coaching_Session__c = session.Id, Sub_Competency__c = sub2.Id,
                    Self_Rating__c = '4', Reviewer_Rating__c = '4')
            };
        }

        List<RepCoachingSummaryDTO> result;
        System.runAs(manager) {
            Test.startTest();
            result = ManagerCoachingDashboardController.getDirectReportsSummary();
            Test.stopTest();
        }

        System.assertEquals(1, result.size(), 'One direct report expected');
        RepCoachingSummaryDTO d = result[0];
        System.assertEquals(rp.Id, d.repProfileId);
        System.assertEquals('Frontline Rep', d.roleType);
        System.assertEquals('Bangalore', d.hqLocation);
        System.assertEquals('Open', d.latestCycleStatus);
        // ratingCount includes any rows seeded by LD_CreateRatingsOnSession flow on session insert,
        // plus our 2 explicit ratings. Just assert at least our 2 are present.
        System.assert(d.ratingCount >= 2, 'Should count at least the 2 explicit rating rows; got: ' + d.ratingCount);
        System.assertEquals(3, d.selfScoreAvg, 'Self avg: (2 + 4) / 2 = 3');
        System.assertEquals(3, d.coachScoreAvg, 'Coach avg: (2 + 4) / 2 = 3');
        System.assertEquals(3, d.combinedScoreAvg, 'Combined: (3 + 3) / 2 = 3');
    }

    @IsTest
    static void testHandlesRepProfileWithNoCycles() {
        User manager = makeTestUser('mgr3');
        User rep     = makeTestUser('rep3');

        System.runAs(manager) {
            insert new Rep_Profile__c(
                Rep__c = rep.Id,
                L1_Manager__c = manager.Id,
                Role_Type__c = 'Frontline Rep'
            );
        }

        List<RepCoachingSummaryDTO> result;
        System.runAs(manager) {
            Test.startTest();
            result = ManagerCoachingDashboardController.getDirectReportsSummary();
            Test.stopTest();
        }

        System.assertEquals(1, result.size());
        System.assertEquals(null, result[0].latestCycleStatus, 'No cycles yet → cycle fields null');
        System.assertEquals(0, result[0].ratingCount, 'Zero ratings');
    }

    @IsTest
    static void testGetYearlyCyclesEmptyForNoReports() {
        User manager = makeTestUser('mgr4');
        List<ManagerCoachingDashboardController.YearGroupDTO> out;
        System.runAs(manager) {
            Test.startTest();
            out = ManagerCoachingDashboardController.getYearlyCycles(null);
            Test.stopTest();
        }
        System.assertEquals(0, out.size(), 'Manager with no reports → empty yearly view');
    }

    @IsTest
    static void testGetYearlyCyclesReturnsGroupedCycles() {
        User manager = makeTestUser('mgr5');
        User rep     = makeTestUser('rep5');
        rep.ManagerId = manager.Id;
        update rep;

        Competency_Master__c comp = new Competency_Master__c(
            Name = 'Yearly Test Comp', Form_Type__c = 'Frontline — Tender',
            Display_Order__c = 1, Is_Active__c = true
        );
        insert comp;
        Sub_Competency_Master__c sub1 = new Sub_Competency_Master__c(
            Competency__c = comp.Id, Display_Order__c = 1,
            Is_Active__c = true, Description__c = 'Sub 1'
        );
        insert sub1;

        Rep_Profile__c rp;
        Coaching_Cycle__c cc;
        Coaching_Session__c session;
        System.runAs(manager) {
            rp = new Rep_Profile__c(
                Rep__c = rep.Id, L1_Manager__c = manager.Id,
                Role_Type__c = 'Frontline Rep', HQ_Location__c = 'Bangalore'
            );
            insert rp;

            cc = new Coaching_Cycle__c(
                Rep_Profile__c = rp.Id,
                Coachee_User__c = rep.Id,
                Coach_User__c = manager.Id,
                Cycle_Start_Date__c = Date.today().toStartOfMonth(),
                Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
                Status__c = 'Open', Session_Completed__c = false,
                Form_Type__c = 'Frontline — Tender'
            );
            insert cc;

            session = [
                SELECT Id FROM Coaching_Session__c
                WHERE Coaching_Cycle__c = :cc.Id
                ORDER BY Sequence__c ASC LIMIT 1
            ];
            insert new Coaching_Rating__c(
                Coaching_Session__c = session.Id, Sub_Competency__c = sub1.Id,
                Self_Rating__c = '3', Reviewer_Rating__c = '3'
            );
        }

        List<ManagerCoachingDashboardController.YearGroupDTO> outAll;
        List<ManagerCoachingDashboardController.YearGroupDTO> outScoped;
        System.runAs(manager) {
            Test.startTest();
            outAll = ManagerCoachingDashboardController.getYearlyCycles(null);
            outScoped = ManagerCoachingDashboardController.getYearlyCycles(rp.Id);
            Test.stopTest();
        }

        System.assertEquals(1, outAll.size(), 'One year bucket expected');
        System.assertEquals(1, outAll[0].totalCycles);
        System.assertEquals(Date.today().year(), outAll[0].year);
        System.assertEquals(1, outAll[0].cycles.size());
        System.assertEquals(cc.Id, outAll[0].cycles[0].id);

        System.assertEquals(1, outScoped.size(),
            'Single-rep scoping should also return one bucket');
    }
}
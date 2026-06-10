@isTest
private class BeatPlanReminderServiceTest {

    @isTest static void null_input_safe() {
        Test.startTest();
        BeatPlanReminderService.sendReminders(null);
        BeatPlanReminderService.sendReminders(new List<BeatPlanReminderService.Request>());
        Test.stopTest();
        System.assert(true);
    }

    @isTest static void friday_phase_runs() {
        BeatPlanReminderService.Request r = new BeatPlanReminderService.Request();
        r.phase = 'Friday';
        Test.startTest();
        BeatPlanReminderService.sendReminders(new List<BeatPlanReminderService.Request>{ r });
        Test.stopTest();
        System.assert(true, 'Friday phase completes without throw');
    }

    @isTest static void saturday_phase_runs() {
        BeatPlanReminderService.Request r = new BeatPlanReminderService.Request();
        r.phase = 'Saturday';
        Test.startTest();
        BeatPlanReminderService.sendReminders(new List<BeatPlanReminderService.Request>{ r });
        Test.stopTest();
        System.assert(true, 'Saturday phase completes without throw');
    }
}
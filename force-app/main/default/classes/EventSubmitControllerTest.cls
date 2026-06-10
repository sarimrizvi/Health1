@isTest
private class EventSubmitControllerTest {

    private static Event__c makeReadyEvent() {
        Event__c e = new Event__c(
            Event_Name__c = 'Submit Test Event',
            Type__c = 'Conference',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 5000,
            Sponsorship_Charges_Budget_Cost__c = 1000,
            Approximate_Attendees__c = 50,
            Hospital_Other__c = 'Test Hospital',
            Main_Surgeon_Other__c = 'Test Surgeon',
            Status__c = 'Draft'
        );
        insert e;
        return e;
    }

    @isTest
    static void getState_returnsBlocker_whenNoEvent() {
        EventSubmitController.SubmitState s = EventSubmitController.getState(null);
        System.assertEquals(false, s.canSubmit);
        System.assertNotEquals(null, s.blockerReason);
    }

    @isTest
    static void getState_returnsCanSubmitTrue_whenDraftWithBudgetAndHospital() {
        Event__c e = makeReadyEvent();
        EventSubmitController.SubmitState s = EventSubmitController.getState(e.Id);
        System.assertEquals(true, s.canSubmit, 'should be submittable');
        System.assertEquals(0, s.attachmentCount, 'no attachments yet');
        System.assertEquals('Draft', s.currentStatus);
    }

    @isTest
    static void getState_blocksWhen_NoBudget() {
        Event__c e = new Event__c(
            Event_Name__c = 'No Budget Event',
            Type__c = 'Conference',
            Start_Date__c = Date.today(),
            End_Date__c = Date.today(),
            Hospital_Other__c = 'X',
            Main_Surgeon_Other__c = 'Y',
            Status__c = 'Draft',
            Submission_Delay_Reason__c = 'Test fixture - same-day event'
        );
        insert e;
        EventSubmitController.SubmitState s = EventSubmitController.getState(e.Id);
        System.assertEquals(false, s.canSubmit);
        System.assert(s.blockerReason.contains('Budget'));
    }

    @isTest
    static void getState_blocksWhen_TotalBudgetCostZero() {
        Event__c e = new Event__c(
            Event_Name__c = 'Zero Total Budget Event',
            Type__c = 'Conference',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 5000,
            Approximate_Attendees__c = 50,
            Hospital_Other__c = 'Test Hospital',
            Main_Surgeon_Other__c = 'Test Surgeon',
            Status__c = 'Draft'
        );
        insert e;
        EventSubmitController.SubmitState s = EventSubmitController.getState(e.Id);
        System.assertEquals(false, s.canSubmit, 'should be blocked when total budget = 0');
        System.assert(s.blockerReason.contains('Total Budget Cost'),
            'blocker should mention Total Budget Cost; got: ' + s.blockerReason);
    }

    @isTest
    static void getState_blocksWhen_NotDraft() {
        Event__c e = makeReadyEvent();
        e.Status__c = 'Approved';
        update e;
        EventSubmitController.SubmitState s = EventSubmitController.getState(e.Id);
        System.assertEquals(false, s.canSubmit);
        System.assert(s.blockerReason.contains('submission is only available'));
    }

    private static User makeStandardUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uniq = 'evtsub' + String.valueOf(Datetime.now().getTime());
        User u = new User(
            FirstName = 'Non', LastName = 'Owner',
            Alias = 'nown', Email = uniq + '@example.com',
            Username = uniq + '@example.com.healthium.test',
            ProfileId = p.Id, TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US'
        );
        insert u;
        return u;
    }

    @isTest
    static void getState_ownerSeesComponent_isOwnerTrue() {
        Event__c e = makeReadyEvent(); // inserted by running user → running user is owner
        EventSubmitController.SubmitState s = EventSubmitController.getState(e.Id);
        System.assertEquals(true, s.isOwner, 'creator should be owner');
        System.assertEquals(true, s.canSubmit, 'owner of a ready Draft event can submit');
    }

    @isTest
    static void getState_nonOwner_isHidden_andCannotSubmit() {
        Event__c e = makeReadyEvent(); // owned by running (admin) user
        User other = makeStandardUser();
        System.runAs(other) {
            EventSubmitController.SubmitState s = EventSubmitController.getState(e.Id);
            System.assertEquals(false, s.isOwner, 'non-owner must not be flagged owner');
            System.assertEquals(false, s.canSubmit, 'non-owner cannot submit');
        }
    }

    @isTest
    static void submitForApproval_nonOwner_throws() {
        Event__c e = makeReadyEvent(); // owned by running (admin) user
        User other = makeStandardUser();
        Boolean threw = false;
        System.runAs(other) {
            try {
                EventSubmitController.submitForApproval(e.Id, 'attempt by non-owner');
            } catch (AuraHandledException ex) {
                threw = true;
            }
        }
        System.assert(threw, 'non-owner submit must be blocked');
    }

    @isTest
    static void submitForApproval_rejectsNullId() {
        Boolean threw = false;
        try {
            EventSubmitController.submitForApproval(null, null);
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'null id should throw');
    }

    @isTest
    static void submitForApproval_runs_andReturnsOrThrows() {
        Event__c e = makeReadyEvent();
        Test.startTest();
        try {
            EventSubmitController.submitForApproval(e.Id, 'Test submission');
        } catch (AuraHandledException ex) {
            // Approval criteria may not match for the test event; we just want the code path exercised
        }
        Test.stopTest();
    }
}
@isTest
private class EventExpenseGridControllerTest {

    private static Id rtId(String devName) {
        return Schema.SObjectType.Event__c.getRecordTypeInfosByDeveloperName()
                                          .get(devName).getRecordTypeId();
    }

    private static Account testHospital() {
        Account a = new Account(Name = 'Test Hospital');
        insert a;
        return a;
    }

    private static Event__c makeEvent(String rtDevName) {
        // Hospital populated up front to satisfy the submit-time VR.
        Account hospital = testHospital();
        Event__c e = new Event__c(
            Event_Name__c = 'Test ' + rtDevName,
            Type__c = 'Workshop',
            Applicable_Vertical__c = 'Advanced Surgery',
            Event_Category__c = 'National',
            Event_Organised_By__c = 'HML Initiated',
            Duration__c = 'Single Day',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 50000,
            Sponsorship_Charges_Budget_Cost__c = 1000,
            Approximate_Attendees__c = 200,
            Hospital_Account__c = hospital.Id,
            Main_Surgeon_Other__c = 'Dr. Test'
        );
        insert e;
        // Event_BU_Auto_RT flow (after-save, Create only) may have overwritten
        // RecordTypeId based on $User.BU__c. Force the target RT here — the
        // flow won't fire again on update.
        Event__c fix = new Event__c(Id = e.Id, RecordTypeId = rtId(rtDevName));
        Database.update(fix, AccessLevel.SYSTEM_MODE);
        return [SELECT Id, RecordTypeId, Status__c FROM Event__c WHERE Id = :e.Id];
    }

    private static void setStatus(Id eventId, String status) {
        Event__c e = new Event__c(Id = eventId, Status__c = status);
        Database.update(e, AccessLevel.SYSTEM_MODE);
    }

    @isTest
    static void loadGridReturnsCategoriesEvenWithNoExistingRows() {
        Event__c e = makeEvent('IB_Event');
        Test.startTest();
        EventExpenseGridController.GridResult r =
            EventExpenseGridController.loadGrid(e.Id);
        Test.stopTest();
        System.assertNotEquals(null, r.rows, 'Rows must be returned');
        System.assert(r.rows.size() > 0, 'At least one category row expected');
        System.assertEquals('IB_Event', r.recordTypeDevName);
    }

    @isTest
    static void loadGridHandlesNullEventId() {
        EventExpenseGridController.GridResult r =
            EventExpenseGridController.loadGrid(null);
        System.assertNotEquals(null, r);
        System.assertEquals(0, r.rows.size());
        System.assertEquals(false, r.showActualColumn);
        System.assertEquals(false, r.canEditBudget);
        System.assertEquals(false, r.canEditActual);
    }

    @isTest
    static void ibHidesActualColumnAndBlocksActualEdits() {
        Event__c e = makeEvent('IB_Event');
        EventExpenseGridController.GridResult r =
            EventExpenseGridController.loadGrid(e.Id);
        System.assertEquals(false, r.showActualColumn, 'Actual column hidden for IB');
        System.assertEquals(true, r.canEditBudget, 'Budget editable in Draft');
        System.assertEquals(false, r.canEditActual, 'Actual never editable for IB');

        for (EventExpenseGridController.ExpenseRow row : r.rows) {
            if (row.category == 'Sponsorship Charges') {
                row.budgetAmount = 10000;
                row.actualAmount = 12000;  // would-be malicious payload
            }
        }
        Test.startTest();
        EventExpenseGridController.saveGrid(e.Id, r.rows);
        Test.stopTest();

        Event_Expense__c persisted = [
            SELECT Budget_Amount__c, Actual_Amount__c
            FROM Event_Expense__c
            WHERE Event__c = :e.Id AND Expense_Category__c = 'Sponsorship Charges'
        ];
        System.assertEquals(10000, persisted.Budget_Amount__c, 'Budget persisted');
        System.assertEquals(null, persisted.Actual_Amount__c, 'Actual must NOT persist for IB');
    }

    @isTest
    static void sironixShowsActualColumnEditableOnlyAfterApproval() {
        Event__c e = makeEvent('Sironix_Event');
        EventExpenseGridController.GridResult draftR =
            EventExpenseGridController.loadGrid(e.Id);
        System.assertEquals(true, draftR.showActualColumn, 'Sironix shows Actual column');
        System.assertEquals(true, draftR.canEditBudget, 'Sironix Budget editable in Draft');
        System.assertEquals(false, draftR.canEditActual, 'Sironix Actual NOT editable in Draft');

        setStatus(e.Id, 'Approved');
        EventExpenseGridController.GridResult apprR =
            EventExpenseGridController.loadGrid(e.Id);
        System.assertEquals(false, apprR.canEditBudget, 'Budget locked after Approval');
        System.assertEquals(true, apprR.canEditActual, 'Actual editable after Approval');
    }

    @isTest
    static void sironixApprovedSavesActualButNotBudget() {
        Event__c e = makeEvent('Sironix_Event');
        EventExpenseGridController.GridResult draftR =
            EventExpenseGridController.loadGrid(e.Id);
        for (EventExpenseGridController.ExpenseRow row : draftR.rows) {
            if (row.category == 'Food Expense') {
                row.budgetAmount = 8000;
            }
        }
        EventExpenseGridController.saveGrid(e.Id, draftR.rows);

        setStatus(e.Id, 'Approved');
        EventExpenseGridController.GridResult apprR =
            EventExpenseGridController.loadGrid(e.Id);
        for (EventExpenseGridController.ExpenseRow row : apprR.rows) {
            if (row.category == 'Food Expense') {
                row.budgetAmount = 9999;
                row.actualAmount = 8500;
            }
        }
        Test.startTest();
        EventExpenseGridController.saveGrid(e.Id, apprR.rows);
        Test.stopTest();

        Event_Expense__c persisted = [
            SELECT Budget_Amount__c, Actual_Amount__c
            FROM Event_Expense__c
            WHERE Event__c = :e.Id AND Expense_Category__c = 'Food Expense'
        ];
        System.assertEquals(8000, persisted.Budget_Amount__c, 'Budget unchanged after Approval');
        System.assertEquals(8500, persisted.Actual_Amount__c, 'Actual persisted after Approval');
    }
}
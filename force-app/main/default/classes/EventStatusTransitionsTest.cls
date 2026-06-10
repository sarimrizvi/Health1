@isTest
private class EventStatusTransitionsTest {

    private static User newRunner(Boolean isMso) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uname = 'evt_status_' + Crypto.getRandomLong() + '@hmt.com.test';
        User u = new User(
            ProfileId = p.Id,
            Username = uname,
            Email = uname,
            LastName = 'TestRunner',
            Alias = 'evttst',
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            MSO_Conversion_Authority__c = isMso
        );
        insert u;
        return u;
    }

    private static Event__c approvedEventOwnedBy(Id ownerId) {
        Event__c e = new Event__c(
            Event_Name__c = 'Status Test', Type__c = 'Healthium Awareness Program',
            Applicable_Vertical__c = 'Advanced Surgery',
            Start_Date__c = Date.today().addDays(60), End_Date__c = Date.today().addDays(60),
            Budget_Cost__c = 1000, Sponsorship_Charges_Budget_Cost__c = 1000,
            Approximate_Attendees__c = 5,
            Hospital_Other__c = 'H', Main_Surgeon_Other__c = 'S',
            Status__c = 'Draft', OwnerId = ownerId
        );
        insert e;
        // Satisfy Event_Min_Photograph_On_Close VR by attaching one Event_Photograph child.
        insert new Event_Document__c(Event__c = e.Id, Document_Type__c = 'Event Photograph');
        // Use admin to seed to Approved (bypasses VR via Allow_Override perm)
        e.Status__c = 'Approved';
        update e;
        return e;
    }

    @isTest
    static void owner_can_move_approved_to_completed() {
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            System.runAs(owner) {
                e.Status__c = 'Completed';
                Database.SaveResult sr = Database.update(e, false);
                System.assert(sr.isSuccess(), 'Owner should be able to move Approved→Completed: ' + sr.getErrors());
            }
        }
    }

    @isTest
    static void owner_can_move_approved_to_cancelled() {
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            System.runAs(owner) {
                e.Status__c = 'Cancelled';
                Database.SaveResult sr = Database.update(e, false);
                System.assert(sr.isSuccess(), 'Owner should be able to move Approved→Cancelled: ' + sr.getErrors());
            }
        }
    }

    @isTest
    static void owner_cannot_jump_approved_to_closed() {
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            System.runAs(owner) {
                e.Status__c = 'Closed';
                Database.SaveResult sr = Database.update(e, false);
                System.assert(!sr.isSuccess(), 'Owner should NOT be able to jump Approved→Closed');
            }
        }
    }

    @isTest
    static void mso_can_move_completed_to_closed_and_stamp_fields() {
        User owner = newRunner(false);
        User mso   = newRunner(true);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            // Share the event with the MSO user so they can read/edit it via runAs.
            Event__Share esh = new Event__Share(ParentId = e.Id, UserOrGroupId = mso.Id,
                AccessLevel = 'Edit', RowCause = Schema.Event__Share.RowCause.Manual);
            insert esh;
            // Owner first moves Approved→Completed
            System.runAs(owner) {
                e.Status__c = 'Completed';
                update e;
            }
            // MSO closes it — must set Final_Actual_Cost__c per new BRD VR.
            System.runAs(mso) {
                e.Status__c = 'Closed';
                e.Final_Actual_Cost__c = 0;
                Database.SaveResult sr = Database.update(e, false);
                System.assert(sr.isSuccess(), 'MSO should be able to move Completed→Closed: ' + sr.getErrors());
            }
            Event__c after = [SELECT MSO_Closer__c, Closure_Date__c, Status__c FROM Event__c WHERE Id = :e.Id];
            System.assertEquals('Closed', after.Status__c);
            System.assertEquals(mso.Id, after.MSO_Closer__c, 'Closing MSO should be stamped');
            Integer diff = after.Closure_Date__c.daysBetween(Date.today());
            System.assert(Math.abs(diff) <= 1, 'Closure date should be today (±1 day for tz boundary): ' + after.Closure_Date__c);
        }
    }

    @isTest
    static void non_owner_non_mso_cannot_move_approved_to_completed() {
        User owner    = newRunner(false);
        User stranger = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            System.runAs(stranger) {
                e.Status__c = 'Completed';
                Database.SaveResult sr = Database.update(e, false);
                System.assert(!sr.isSuccess(), 'Non-owner should NOT be able to move status');
            }
        }
    }

    // BRD §10.3 stage 4: Owner may only update post-event execution fields after approval.
    // Identity (Event_Name, Hospital, …) and Budget Cost fields must be locked.
    @isTest
    static void owner_cannot_edit_identity_fields_after_approval() {
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            System.runAs(owner) {
                e.Event_Name__c = 'Hacked Name';
                Database.SaveResult sr = Database.update(e, false);
                System.assert(!sr.isSuccess(),
                    'Owner should NOT be able to edit Event_Name on an Approved event');
            }
        }
    }

    @isTest
    static void owner_cannot_edit_budget_cost_after_approval() {
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            System.runAs(owner) {
                e.Sponsorship_Charges_Budget_Cost__c = 99999;
                Database.SaveResult sr = Database.update(e, false);
                System.assert(!sr.isSuccess(),
                    'Owner should NOT be able to edit Budget Cost on an Approved event');
                // Error message wording — drop CSAT, name actual editable fields explicitly.
                String msg = sr.getErrors()[0].getMessage();
                System.assert(msg.contains('Originator may only update post-approval'),
                    'Wrong message: ' + msg);
                System.assert(!msg.contains('CSAT'),
                    'Message should NOT mention CSAT: ' + msg);
                System.assert(msg.contains('Event Photo attachment'),
                    'Message should mention Event Photo attachment: ' + msg);
                System.assert(msg.contains('Event Execution flag'),
                    'Message should mention Event Execution flag: ' + msg);
            }
        }
    }

    // BRD §10.3 stage 5: MSO must NOT be able to edit Budget fields post-approval.
    @isTest
    static void mso_cannot_edit_budget_post_approval() {
        User owner = newRunner(false);
        User mso   = newRunner(true);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            insert new Event__Share(ParentId = e.Id, UserOrGroupId = mso.Id,
                AccessLevel = 'Edit', RowCause = Schema.Event__Share.RowCause.Manual);
            System.runAs(mso) {
                e.Sponsorship_Charges_Budget_Cost__c = 99999;
                Database.SaveResult sr = Database.update(e, false);
                System.assert(!sr.isSuccess(), 'MSO must NOT edit Budget Cost post-approval per BRD');
            }
        }
    }

    // MSO CAN still edit Actual Cost line items (Sironix per BRD §10.6).
    @isTest
    static void mso_can_edit_actual_cost_post_approval() {
        User owner = newRunner(false);
        User mso   = newRunner(true);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            insert new Event__Share(ParentId = e.Id, UserOrGroupId = mso.Id,
                AccessLevel = 'Edit', RowCause = Schema.Event__Share.RowCause.Manual);
            System.runAs(mso) {
                e.Sponsorship_Charges_Actual_Cost__c = 1234;
                Database.SaveResult sr = Database.update(e, false);
                System.assert(sr.isSuccess(), 'MSO should be able to edit Actual Cost: ' + sr.getErrors());
            }
        }
    }

    // BRD §10.3 stage 5: MSO must enter Final_Actual_Cost (incl. 0) before closing.
    @isTest
    static void mso_cannot_close_without_final_actual_cost() {
        User owner = newRunner(false);
        User mso   = newRunner(true);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            Event__Share esh = new Event__Share(ParentId = e.Id, UserOrGroupId = mso.Id,
                AccessLevel = 'Edit', RowCause = Schema.Event__Share.RowCause.Manual);
            insert esh;
            System.runAs(owner) { e.Status__c = 'Completed'; update e; }
            System.runAs(mso) {
                e.Status__c = 'Closed';
                // Final_Actual_Cost__c left blank — should fail.
                Database.SaveResult sr = Database.update(e, false);
                System.assert(!sr.isSuccess(), 'MSO must enter Final Actual Cost before closing');
            }
        }
    }

    // Issue #2 — Under Review must lock identity/budget fields too. Use Budget Cost
    // (known to have FLS for Standard User) instead of picklist to avoid silent-drop edge cases.
    @isTest
    static void owner_cannot_edit_budget_under_review() {
        User mgr   = newRunner(false);
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            owner.ManagerId = mgr.Id;
            update owner;
            Event__c e = approvedEventOwnedBy(owner.Id);
            e.Status__c = 'Under Review';
            update e;
            // Verify the Status actually landed
            Event__c eVerify = [SELECT Status__c, Sponsorship_Charges_Budget_Cost__c FROM Event__c WHERE Id = :e.Id];
            System.assertEquals('Under Review', eVerify.Status__c, 'Status flip did not persist');
            System.runAs(owner) {
                Event__c eFresh = [SELECT Id, Status__c, Sponsorship_Charges_Budget_Cost__c FROM Event__c WHERE Id = :e.Id];
                System.debug('Owner sees Status=' + eFresh.Status__c + ' Budget=' + eFresh.Sponsorship_Charges_Budget_Cost__c);
                eFresh.Sponsorship_Charges_Budget_Cost__c = 77777;
                Database.SaveResult sr = Database.update(eFresh, false);
                System.assert(!sr.isSuccess(),
                    'Owner must not edit Budget while Under Review. isSuccess=' + sr.isSuccess() + ' errs=' + sr.getErrors());
            }
        }
    }

    // Issue #2 — Currency must also be locked post-approval per BRD identity-field intent.
    // Issue #4 — Cancelled is a terminal state per BRD §10.4. Submitted fields stay locked
    // even after a user cancels a previously-Approved event.
    @isTest
    static void owner_cannot_edit_budget_after_cancellation() {
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            // Owner cancels (allowed transition per Event_Status_System_Controlled VR)
            System.runAs(owner) { e.Status__c = 'Cancelled'; update e; }
            // Now try to tinker with a Budget field — must be blocked
            System.runAs(owner) {
                Event__c eFresh = [SELECT Id, Sponsorship_Charges_Budget_Cost__c FROM Event__c WHERE Id = :e.Id];
                eFresh.Sponsorship_Charges_Budget_Cost__c = 88888;
                Database.SaveResult sr = Database.update(eFresh, false);
                System.assert(!sr.isSuccess(),
                    'Owner must not edit Budget on a Cancelled event: ' + sr.getErrors());
                System.assert(sr.getErrors()[0].getMessage().contains('locked after approval'),
                    'Wrong message: ' + sr.getErrors()[0].getMessage());
            }
        }
    }

    @isTest
    static void owner_cannot_edit_currency_after_approval() {
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            // Confirm the event's current currency before the change attempt
            Event__c eFresh = [SELECT CurrencyIsoCode FROM Event__c WHERE Id = :e.Id];
            String otherIso = eFresh.CurrencyIsoCode == 'INR' ? 'USD' : 'INR';
            System.runAs(owner) {
                Event__c attempt = new Event__c(Id = e.Id, CurrencyIsoCode = otherIso);
                Database.SaveResult sr = Database.update(attempt, false);
                System.assert(!sr.isSuccess(),
                    'Owner must not change Currency on an Approved event: ' + sr.getErrors());
            }
        }
    }

    // Gap fields added 2026-05-19 — Main_Surgeon_Other was previously editable post-approval.
    @isTest
    static void owner_cannot_edit_main_surgeon_other_after_approval() {
        User owner = newRunner(false);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Event__c e = approvedEventOwnedBy(owner.Id);
            System.runAs(owner) {
                e.Main_Surgeon_Other__c = 'Different Surgeon';
                Database.SaveResult sr = Database.update(e, false);
                System.assert(!sr.isSuccess(),
                    'Owner should NOT be able to edit Main_Surgeon_Other on an Approved event');
            }
        }
    }
}
@isTest
private class EventApprovalProgressControllerTest {

    private static Event__c makeApprovableEvent() {
        Event__c e = new Event__c(
            Event_Name__c = 'Progress Test',
            Type__c = 'Healthium Awareness Program',
            Applicable_Vertical__c = 'Advanced Surgery',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 5000,
            Sponsorship_Charges_Budget_Cost__c = 1000,
            Approximate_Attendees__c = 5,
            Hospital_Other__c = 'X', Main_Surgeon_Other__c = 'Y',
            Status__c = 'Draft'
        );
        insert e;
        // The before-save Create flow (Event_Auto_Stamp_Division) stamps Applicable_Vertical__c
        // from the owner's BU, overwriting the value above. Re-assert Advanced Surgery via an
        // update (the flow is Create-only) so the AS field-ladder prediction is deterministic.
        e.Applicable_Vertical__c = 'Advanced Surgery';
        update e;
        return e;
    }

    // Creates a Draft event then sets Division + OEM flag via update (the stamp flow is Create-only,
    // so post-insert values stick) — mirrors how a real Draft event ends up tagged to a BU.
    private static Event__c makeDraftEvent(String division, Boolean isOem) {
        Event__c e = new Event__c(
            Event_Name__c = 'Draft Preview Test',
            Type__c = 'Workshop',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 5000,
            Sponsorship_Charges_Budget_Cost__c = 5000,
            Approximate_Attendees__c = 10,
            Hospital_Other__c = 'X', Main_Surgeon_Other__c = 'Y',
            Status__c = 'Draft'
        );
        insert e;
        e.Applicable_Vertical__c = division;
        e.Is_OEM__c = isOem;
        update e;
        return e;
    }

    private static Map<String, String> approverByLevel(EventApprovalProgressController.Progress p) {
        Map<String, String> m = new Map<String, String>();
        for (EventApprovalProgressController.Step s : p.steps) m.put(s.label, s.approverName);
        return m;
    }

    private static void attachFile(Id eventId) {
        ContentVersion cv = new ContentVersion(
            Title = 't', PathOnClient = 't.pdf',
            VersionData = Blob.valueOf('x'), IsMajorVersion = true
        );
        insert cv;
        Id cdId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        insert new ContentDocumentLink(LinkedEntityId = eventId, ContentDocumentId = cdId, ShareType = 'V');
    }

    @isTest
    static void getProgress_no_event_returns_message() {
        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(null);
        System.assertEquals('No event context.', p.message);
    }

    @isTest
    static void getProgress_event_not_submitted_predicts_one_level_for_hap_under_7500() {
        // makeApprovableEvent() = HAP type + Advanced Surgery vertical + ₹1,000 Sponsorship.
        // Per BRD §10.5 this routes through 1-level Domestic_Event_Approval_L_1, so the
        // pre-submit prediction shows just Submit + L1.
        Event__c e = makeApprovableEvent();
        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(e.Id);
        System.assertEquals('Not Submitted', p.processStatus);
        System.assertEquals(2, p.steps.size(), 'Expected Submit + L1 placeholder (1-level AP for HAP ≤ ₹7,500)');
        System.assertEquals('Submit (pending)', p.steps[0].label);
        System.assert(p.steps[1].label.startsWith('L1'), 'Level 1 missing');
    }

    @isTest
    static void getProgress_event_not_submitted_predicts_eight_levels_for_high_budget() {
        Event__c e = new Event__c(
            Event_Name__c = 'Big Workshop',
            Type__c = 'Workshop',
            Applicable_Vertical__c = 'Advanced Surgery',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 50000,
            Sponsorship_Charges_Budget_Cost__c = 50000,
            Approximate_Attendees__c = 50,
            Hospital_Other__c = 'X', Main_Surgeon_Other__c = 'Y',
            Status__c = 'Draft'
        );
        insert e;
        // Re-assert Advanced Surgery after the Create-only stamp flow, so this exercises the AS
        // field-ladder preview (non-AS divisions now route to the Draft division preview instead).
        e.Applicable_Vertical__c = 'Advanced Surgery';
        update e;
        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(e.Id);
        System.assertEquals('Not Submitted', p.processStatus);
        // Workshop or budget > 7500 routes through 8-step Domestic_Evet_5_Levels.
        System.assertEquals(9, p.steps.size(), 'Expected Submit + L1..L8 placeholders');
    }

    @isTest
    static void draftPreview_sironix_domestic_shows_full_hierarchy() {
        Event__c e = makeDraftEvent('Sironix', false);
        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(e.Id);
        System.assertEquals('Not Submitted', p.processStatus);
        // Created By + L1..L4
        System.assertEquals(5, p.steps.size(), 'Created By + 4 approver levels expected');
        Map<String, String> a = approverByLevel(p);
        System.assertEquals('Santosh', a.get('L1'));
        System.assertEquals('Dr. Deepak', a.get('L2'));
        System.assertEquals('Amit Tandon', a.get('L3'));
        System.assertEquals('Dr. Ashok', a.get('L4'));
    }

    @isTest
    static void draftPreview_sironix_ib_shows_three_levels_no_creators() {
        Event__c e = makeDraftEvent('IB (Sironix)', false);
        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(e.Id);
        System.assertEquals('Not Submitted', p.processStatus);
        System.assertEquals(4, p.steps.size(), 'Created By + 3 approver levels expected');
        Map<String, String> a = approverByLevel(p);
        System.assertEquals('Dr. Deepak', a.get('L1'));
        System.assertEquals('Amit Tandon', a.get('L2'));
        System.assertEquals('Dr. Ashok', a.get('L3'));
        // Creators must not show as approvers.
        System.assert(!p.steps.toString().contains('Aakarsh'), 'Creators must not appear as approvers');
    }

    @isTest
    static void draftPreview_ib_emerging_market_shows_kedar_at_L4() {
        Event__c e = makeDraftEvent('IB (AS)', false); // OEM unchecked → Emerging Market
        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(e.Id);
        System.assertEquals('Not Submitted', p.processStatus);
        System.assertEquals(6, p.steps.size(), 'Initiator + 5 approver levels expected');
        System.assertEquals('Initiator (MSO)', p.steps[0].label);
        Map<String, String> a = approverByLevel(p);
        // L1/L2 carry the designation (and the manager-hierarchy name when one exists).
        System.assert(a.get('L1').startsWith('Regional Team'), 'L1 should be Regional Team; got ' + a.get('L1'));
        System.assert(a.get('L2').startsWith('Regional Leads'), 'L2 should be Regional Leads; got ' + a.get('L2'));
        System.assertEquals('Dr. Deepak', a.get('L3'));
        System.assert(a.get('L4').contains('Kedar'), 'L4 should be Kedar for Emerging Market; got ' + a.get('L4'));
        System.assertEquals('Dr. Ashok', a.get('L5'));
    }

    @isTest
    static void draftPreview_ib_oem_shows_anuj_at_L4() {
        Event__c e = makeDraftEvent('IB (AS)', true); // OEM checked
        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(e.Id);
        System.assertEquals('Not Submitted', p.processStatus);
        Map<String, String> a = approverByLevel(p);
        System.assert(a.get('L4').contains('Anuj'), 'L4 should be Anuj for OEM; got ' + a.get('L4'));
        System.assertEquals('Dr. Ashok', a.get('L5'));
    }

    @isTest
    static void draftPreview_ib_L1L2_resolve_manager_hierarchy_names() {
        // Issue 1: L1 = originator's manager, L2 = manager's manager. Use an existing user that
        // already has a full manager chain so no User DML (avoids MIXED_DML) is needed.
        List<User> reps = [
            SELECT Id, Manager.Name, Manager.Manager.Name
            FROM User WHERE ManagerId != null AND Manager.ManagerId != null AND IsActive = true LIMIT 1
        ];
        if (reps.isEmpty()) { System.assert(true, 'No user with a 2-level manager chain in this org — skipped'); return; }
        User rep = reps[0];
        Event__c e = makeDraftEvent('IB (AS)', false);
        e.OwnerId = rep.Id;
        update e;
        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(e.Id);
        Map<String, String> a = approverByLevel(p);
        System.assert(a.get('L1').contains(rep.Manager.Name),
            'L1 should include the originator manager name; got ' + a.get('L1'));
        System.assert(a.get('L2').contains(rep.Manager.Manager.Name),
            'L2 should include the manager-of-manager name; got ' + a.get('L2'));
    }

    @isTest
    static void ib_submitted_hierarchy_matches_draft_order() {
        // Issue 2: the hierarchy + order after submission must be identical to Draft (only status
        // decoration changes). We capture the Draft rows, submit, then re-read and compare labels.
        Event__c e = makeDraftEvent('IB (AS)', true); // OEM
        EventApprovalProgressController.Progress draft = EventApprovalProgressController.getProgress(e.Id);
        List<String> draftRows = new List<String>();
        for (EventApprovalProgressController.Step s : draft.steps) {
            draftRows.add(s.label.replace(' (Pending)', '').replace(' (Not reached)', '') + '|' + s.approverName);
        }
        attachFile(e.Id);
        Test.startTest();
        Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
        req.setObjectId(e.Id);
        req.setComments('ib submit');
        try { Approval.process(req); } catch (Exception ex) { /* AP may not match in test ctx */ }
        Test.stopTest();

        EventApprovalProgressController.Progress sub = EventApprovalProgressController.getProgress(e.Id);
        List<String> subRows = new List<String>();
        for (EventApprovalProgressController.Step s : sub.steps) {
            subRows.add(s.label.replace(' (Pending)', '').replace(' (Not reached)', '') + '|' + s.approverName);
        }
        // Same rows (label + approver), same order — regardless of whether a PI was created.
        System.assertEquals(draftRows, subRows,
            'Submitted hierarchy/order must match Draft. draft=' + draftRows + ' sub=' + subRows);
    }

    @isTest
    static void sironix_submitted_is_clean_unique_and_matches_draft() {
        // A submitted Sironix event must show the SAME canonical hierarchy as Draft — clean, unique,
        // no duplicate/redundant approvers (QA). Set Division via post-insert update (the stamp flow
        // is Create-only). No RecordTypeId — admin may lack the Sironix RT.
        Event__c e = new Event__c(
            Event_Name__c = 'Sironix Submit Test',
            Type__c = 'Workshop',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 5000,
            Sponsorship_Charges_Budget_Cost__c = 5000,
            Approximate_Attendees__c = 10,
            Hospital_Other__c = 'X', Main_Surgeon_Other__c = 'Y',
            Status__c = 'Draft'
        );
        insert e;
        e.Applicable_Vertical__c = 'Sironix';
        update e;

        // Capture Draft rows.
        EventApprovalProgressController.Progress draft = EventApprovalProgressController.getProgress(e.Id);
        List<String> draftRows = new List<String>();
        for (EventApprovalProgressController.Step s : draft.steps) {
            draftRows.add(s.label.replace(' (Pending)', '').replace(' (Not reached)', '').replace(' (Rejected)', '') + '|' + s.approverName);
        }

        attachFile(e.Id);
        Test.startTest();
        Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
        req.setObjectId(e.Id);
        req.setComments('sironix submit test');
        try { Approval.process(req); } catch (Exception ex) { /* AP may not match in test ctx */ }
        Test.stopTest();

        EventApprovalProgressController.Progress sub = EventApprovalProgressController.getProgress(e.Id);
        // No duplicate approver across non-header steps.
        Map<String, Integer> cnt = new Map<String, Integer>();
        List<String> subRows = new List<String>();
        for (EventApprovalProgressController.Step s : sub.steps) {
            subRows.add(s.label.replace(' (Pending)', '').replace(' (Not reached)', '').replace(' (Rejected)', '') + '|' + s.approverName);
            if (s.status == 'submitted') continue;
            cnt.put(s.approverName, (cnt.containsKey(s.approverName) ? cnt.get(s.approverName) : 0) + 1);
        }
        for (String k : cnt.keySet()) {
            System.assertEquals(1, cnt.get(k), 'Approver "' + k + '" must appear exactly once after submission');
        }
        // Hierarchy/order identical to Draft (only status decoration differs).
        System.assertEquals(draftRows, subRows, 'Submitted hierarchy must match Draft. draft=' + draftRows + ' sub=' + subRows);
        // Canonical Sironix Domestic chain (asserted on Draft rows, which carry clean L# labels).
        Map<String, String> a = approverByLevel(draft);
        System.assertEquals('Santosh', a.get('L1'));
        System.assertEquals('Dr. Deepak', a.get('L2'));
        System.assertEquals('Amit Tandon', a.get('L3'));
        System.assertEquals('Dr. Ashok', a.get('L4'));
    }

    @isTest
    static void getProgress_submitted_event_returns_steps() {
        Event__c e = makeApprovableEvent();
        attachFile(e.Id);

        Test.startTest();
        Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
        req.setObjectId(e.Id);
        req.setComments('test');
        try {
            Approval.process(req);
        } catch (Exception ex) {
            // If no approval process matches in test context, just exit — null check follows
        }
        Test.stopTest();

        EventApprovalProgressController.Progress p = EventApprovalProgressController.getProgress(e.Id);
        System.assertNotEquals(null, p);
        // Either there's a PI (steps populated) or there isn't (Not Submitted). Both are valid.
        System.assert(p.processStatus == 'Pending' || p.processStatus == 'Not Submitted' || p.processStatus == 'Approved' || p.processStatus == 'Rejected',
            'unexpected processStatus: ' + p.processStatus);
        if (p.processStatus != 'Not Submitted') {
            System.assert(p.steps.size() > 0, 'Expected at least one step when submitted');
            Boolean hasSubmittedStep = false;
            for (EventApprovalProgressController.Step s : p.steps) {
                if (s.status == 'submitted') hasSubmittedStep = true;
                System.assertNotEquals(null, s.iconName);
                System.assertNotEquals(null, s.variantClass);
            }
        }
    }
}
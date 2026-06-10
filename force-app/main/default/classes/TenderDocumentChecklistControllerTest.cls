/**
 * TenderDocumentChecklistControllerTest
 *
 * Verifies the document-checklist matching logic introduced by slice
 * S2-OPP-04. Tests create a real Opportunity, attach Files via
 * ContentVersion + ContentDocumentLink, and assert the controller
 * returns the expected per-type uploaded/missing state.
 *
 * Coverage:
 *   - Empty Opportunity (no files) -> all 5 types missing
 *   - NIT match -> NIT row uploaded, others missing
 *   - Award letter match -> Award row uploaded, others missing
 *   - Multiple matches -> all matched rows uploaded
 *   - Null input -> empty result
 *   - Match helper edge cases (blank title, blank tokens)
 */
@IsTest
private class TenderDocumentChecklistControllerTest {

    private static Account makeAccount() {
        Account a = new Account(Name = 'TDC Acct ' + Math.mod(Crypto.getRandomInteger(), 100000));
        insert a;
        return a;
    }

    private static Opportunity makeOpp(Id acctId) {
        Opportunity o = new Opportunity(
            Name      = 'TDC Opp ' + Math.mod(Crypto.getRandomInteger(), 100000),
            AccountId = acctId,
            CloseDate = Date.today().addDays(30),
            StageName = 'Lead Generation'
        );
        insert o;
        return o;
    }

    private static void attachFile(Id linkedId, String title) {
        ContentVersion cv = new ContentVersion(
            Title         = title,
            PathOnClient  = title + '.pdf',
            VersionData   = Blob.valueOf('dummy'),
            IsMajorVersion = true
        );
        insert cv;
        ContentVersion saved = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id];
        insert new ContentDocumentLink(
            LinkedEntityId    = linkedId,
            ContentDocumentId = saved.ContentDocumentId,
            ShareType         = 'V'
        );
    }

    @IsTest
    static void testEmptyOpportunityShowsAllMissing() {
        Opportunity o = makeOpp(makeAccount().Id);

        Test.startTest();
        List<TenderDocumentChecklistController.ChecklistItem> items =
            TenderDocumentChecklistController.getChecklist(o.Id);
        Test.stopTest();

        System.assertEquals(5, items.size(), 'Catalogue must return 5 entries');
        for (TenderDocumentChecklistController.ChecklistItem i : items) {
            System.assertEquals(false, i.uploaded, i.documentType + ' should be missing on an empty opportunity');
            System.assertEquals(0, i.matchedFiles.size(), i.documentType + ' must have no matched files');
        }
    }

    @IsTest
    static void testNitMatchOnly() {
        Opportunity o = makeOpp(makeAccount().Id);
        attachFile(o.Id, 'NIT 2026 South Region');

        Test.startTest();
        List<TenderDocumentChecklistController.ChecklistItem> items =
            TenderDocumentChecklistController.getChecklist(o.Id);
        Test.stopTest();

        Map<String, TenderDocumentChecklistController.ChecklistItem> byType =
            new Map<String, TenderDocumentChecklistController.ChecklistItem>();
        for (TenderDocumentChecklistController.ChecklistItem i : items) {
            byType.put(i.documentType, i);
        }
        System.assertEquals(true,  byType.get('NIT / Tender Notice').uploaded, 'NIT row should be uploaded');
        System.assertEquals(false, byType.get('Award Letter').uploaded,        'Award Letter should still be missing');
        System.assertEquals(false, byType.get('Technical Bid').uploaded,       'Technical Bid should still be missing');
        System.assertEquals(1,     byType.get('NIT / Tender Notice').matchedFiles.size(),
                            'NIT should have exactly one matched file');
    }

    @IsTest
    static void testAwardLetterMatch() {
        Opportunity o = makeOpp(makeAccount().Id);
        attachFile(o.Id, 'Award Letter Final Signed');

        Test.startTest();
        List<TenderDocumentChecklistController.ChecklistItem> items =
            TenderDocumentChecklistController.getChecklist(o.Id);
        Test.stopTest();

        Map<String, TenderDocumentChecklistController.ChecklistItem> byType =
            new Map<String, TenderDocumentChecklistController.ChecklistItem>();
        for (TenderDocumentChecklistController.ChecklistItem i : items) {
            byType.put(i.documentType, i);
        }
        System.assertEquals(true, byType.get('Award Letter').uploaded, 'Award Letter row should be uploaded');
        System.assertEquals('Won (RC Value Won)', byType.get('Award Letter').requiredAtStage, 'Gating stage should be Won (RC Value Won) per BRD §11.2.2.1 — reconciled in S2-OPP-01a');
    }

    @IsTest
    static void testMultipleMatches() {
        Opportunity o = makeOpp(makeAccount().Id);
        attachFile(o.Id, 'NIT_BatchA');
        attachFile(o.Id, 'Technical Bid Submitted');
        attachFile(o.Id, 'Contract Agreement v3');

        Test.startTest();
        List<TenderDocumentChecklistController.ChecklistItem> items =
            TenderDocumentChecklistController.getChecklist(o.Id);
        Test.stopTest();

        Map<String, TenderDocumentChecklistController.ChecklistItem> byType =
            new Map<String, TenderDocumentChecklistController.ChecklistItem>();
        for (TenderDocumentChecklistController.ChecklistItem i : items) {
            byType.put(i.documentType, i);
        }
        System.assertEquals(true,  byType.get('NIT / Tender Notice').uploaded);
        System.assertEquals(true,  byType.get('Technical Bid').uploaded);
        System.assertEquals(true,  byType.get('Contract Agreement').uploaded);
        System.assertEquals(false, byType.get('Financial Bid').uploaded);
        System.assertEquals(false, byType.get('Award Letter').uploaded);
    }

    @IsTest
    static void testNullInputReturnsEmpty() {
        Test.startTest();
        List<TenderDocumentChecklistController.ChecklistItem> items =
            TenderDocumentChecklistController.getChecklist(null);
        Test.stopTest();
        System.assertEquals(0, items.size(), 'Null Id must return an empty list');
    }

    @IsTest
    static void testMatchHelperEdgeCases() {
        Test.startTest();
        Boolean blankTitle  = TenderDocumentChecklistController.matches('', new List<String>{ 'NIT' });
        Boolean nullTokens  = TenderDocumentChecklistController.matches('Some Title', null);
        Boolean nullToken   = TenderDocumentChecklistController.matches('Award Letter', new List<String>{ null });
        Boolean realMatch   = TenderDocumentChecklistController.matches('award letter v2', new List<String>{ 'AWARD' });
        Test.stopTest();

        System.assertEquals(false, blankTitle, 'Blank title must not match');
        System.assertEquals(false, nullTokens, 'Null tokens list must not match');
        System.assertEquals(false, nullToken,  'Null token entry must not match');
        System.assertEquals(true,  realMatch,  'Case-insensitive match must work');
    }
}
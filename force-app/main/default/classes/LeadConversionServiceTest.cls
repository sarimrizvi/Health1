/**
 * LeadConversionServiceTest
 *
 * Verifies MSO-gated lead conversion. Slice S2-LMQ-04.
 *
 * Coverage:
 *   - Null/empty input -> empty result list
 *   - Authorized MSO user can convert (success path)
 *   - Non-MSO user gets per-row authorization failure (no exception)
 *   - Convert with existing Lead.Account__c links to existing Account
 *     (no duplicate created)
 *   - Bulk convert (multiple leads)
 *   - Helper methods: hasMsoAuthority, resolveConvertedStatus
 *
 * User creation pattern: @testSetup creates one MSO user and one
 * non-MSO user as the running test user. Test methods then use
 * `System.runAs` to switch context for the convert call.
 */
@IsTest
private class LeadConversionServiceTest {

    @TestSetup
    static void setupUsers() {
        Profile std = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        // MSO test user runs on System Administrator so the IB_Opportunity
        // record type re-typing step (S2-LMQ-04a) is permitted. In prod,
        // MSO-converting profiles must have the IB_Opportunity RT assigned
        // — see admin-handover-checklist.md under "Profiles — RT access".
        Profile sysAdmin = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1];

        User msoUser = new User(
            FirstName = 'MSO',
            LastName  = 'Tester',
            Username  = 'mso.tester.s2lmq04@healthium.invalid.test',
            Email     = 'mso.tester@healthium.invalid',
            Alias     = 'msot',
            TimeZoneSidKey    = 'Asia/Kolkata',
            LocaleSidKey      = 'en_IN',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId         = sysAdmin.Id,
            MSO_Conversion_Authority__c = true
        );
        User repUser = new User(
            FirstName = 'Rep',
            LastName  = 'Tester',
            Username  = 'rep.tester.s2lmq04@healthium.invalid.test',
            Email     = 'rep.tester@healthium.invalid',
            Alias     = 'rept',
            TimeZoneSidKey    = 'Asia/Kolkata',
            LocaleSidKey      = 'en_IN',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId         = std.Id,
            MSO_Conversion_Authority__c = false
        );
        insert new List<User>{ msoUser, repUser };
    }

    private static User getUser(Boolean mso) {
        return [
            SELECT Id, MSO_Conversion_Authority__c
            FROM User
            WHERE Username LIKE :(mso ? 'mso.tester%' : 'rep.tester%')
            LIMIT 1
        ];
    }

    private static Lead makeLead(String suffix) {
        Lead l = new Lead(
            FirstName = 'Conv',
            LastName  = 'Lead ' + suffix,
            Company   = 'ConvCo ' + suffix,
            // Contact_Requires_Email_Or_Phone VR (S1-CDM-02) fires on the
            // Contact produced by LeadConvert — supply an email so the VR
            // passes and the conversion proceeds.
            Email     = 'lead.' + suffix.toLowerCase() + '@healthium.invalid'
        );
        insert l;
        return l;
    }

    @IsTest
    static void testNullAndEmptyInputs() {
        Test.startTest();
        List<LeadConversionService.ConvertResult> nullResult =
            LeadConversionService.convertLeadAsMso(null);
        List<LeadConversionService.ConvertResult> emptyResult =
            LeadConversionService.convertLeadAsMso(new List<Id>());
        Test.stopTest();

        System.assertEquals(0, nullResult.size(),  'Null input must return empty list');
        System.assertEquals(0, emptyResult.size(), 'Empty input must return empty list');
    }

    @IsTest
    static void testNonMsoUserGetsAuthFailure() {
        User rep = getUser(false);
        Lead l = makeLead('NoAuth');

        Test.startTest();
        System.runAs(rep) {
            List<LeadConversionService.ConvertResult> results =
                LeadConversionService.convertLeadAsMso(new List<Id>{ l.Id });
            System.assertEquals(1, results.size(), 'One result expected');
            System.assertEquals(false, results[0].success, 'Non-MSO must fail');
            System.assert(
                results[0].message.contains('Unauthorized'),
                'Failure message must mention authorization. Actual: ' + results[0].message
            );
        }
        Test.stopTest();
    }

    @IsTest
    static void testMsoUserConvertsSuccessfully() {
        User mso = getUser(true);
        Lead l = makeLead('Auth');

        Test.startTest();
        System.runAs(mso) {
            List<LeadConversionService.ConvertResult> results =
                LeadConversionService.convertLeadAsMso(new List<Id>{ l.Id });
            System.assertEquals(1, results.size(), 'One result expected');
            System.assertEquals(true, results[0].success, 'MSO conversion must succeed: ' + results[0].message);
            System.assertNotEquals(null, results[0].accountId,     'Account Id must be returned');
            System.assertNotEquals(null, results[0].contactId,     'Contact Id must be returned');
            System.assertNotEquals(null, results[0].opportunityId, 'Opportunity Id must be returned');
        }
        Test.stopTest();

        // Verify the conversion actually persisted
        Lead reloaded = [SELECT Id, IsConverted FROM Lead WHERE Id = :l.Id];
        System.assertEquals(true, reloaded.IsConverted, 'Lead must be marked converted');
    }

    @IsTest
    static void testExistingAccountLink() {
        User mso = getUser(true);
        Account existing = new Account(Name = 'Existing Customer');
        insert existing;

        Lead l = new Lead(
            FirstName = 'Conv',
            LastName  = 'Existing',
            Company   = 'ConvCo Existing',
            Email     = 'existing.lead@healthium.invalid',
            Account__c = existing.Id
        );
        insert l;

        Test.startTest();
        System.runAs(mso) {
            List<LeadConversionService.ConvertResult> results =
                LeadConversionService.convertLeadAsMso(new List<Id>{ l.Id });
            System.assertEquals(1, results.size());
            System.assertEquals(true, results[0].success, results[0].message);
            System.assertEquals(
                existing.Id,
                results[0].accountId,
                'Conversion must link to the existing Account from Lead.Account__c'
            );
        }
        Test.stopTest();
    }

    @IsTest
    static void testBulkConvert() {
        User mso = getUser(true);
        List<Lead> leads = new List<Lead>();
        for (Integer i = 0; i < 5; i++) {
            leads.add(new Lead(
                FirstName = 'Bulk',
                LastName  = 'Lead ' + i,
                Company   = 'BulkCo ' + i,
                Email     = 'bulk.' + i + '@healthium.invalid'
            ));
        }
        insert leads;

        List<Id> leadIds = new List<Id>();
        for (Lead l : leads) {
            leadIds.add(l.Id);
        }

        Test.startTest();
        System.runAs(mso) {
            List<LeadConversionService.ConvertResult> results =
                LeadConversionService.convertLeadAsMso(leadIds);
            System.assertEquals(5, results.size(), 'Result count must match input count');
            Integer good = 0;
            for (LeadConversionService.ConvertResult r : results) {
                if (r.success) good++;
            }
            System.assertEquals(5, good, 'All 5 leads should convert under MSO authority');
        }
        Test.stopTest();
    }

    @IsTest
    static void testIbLeadRoutesToIbOpportunity() {
        User mso = getUser(true);
        // Lead with Theme__c set → treated as IB-tagged; Opportunity created
        // by the convert call should be re-record-typed to IB_Opportunity.
        Lead ibLead = new Lead(
            FirstName = 'IBConv',
            LastName  = 'IBLead',
            Company   = 'IBConvCo',
            Email     = 'ib.lead@healthium.invalid',
            Theme__c  = 'Dental'
        );
        insert ibLead;

        // Non-IB lead for contrast — no Theme__c, Opportunity keeps default RT.
        Lead standardLead = makeLead('Standard');

        Id ibRtId = Schema.SObjectType.Opportunity
            .getRecordTypeInfosByDeveloperName()
            .get('IB_Opportunity')
            .getRecordTypeId();

        Id ibOppId = null;
        Id standardOppId = null;

        Test.startTest();
        System.runAs(mso) {
            List<LeadConversionService.ConvertResult> results =
                LeadConversionService.convertLeadAsMso(
                    new List<Id>{ ibLead.Id, standardLead.Id }
                );
            System.assertEquals(2, results.size());
            for (LeadConversionService.ConvertResult r : results) {
                System.assertEquals(true, r.success, 'Both conversions must succeed: ' + r.message);
                if (r.leadId == ibLead.Id)       ibOppId       = r.opportunityId;
                if (r.leadId == standardLead.Id) standardOppId = r.opportunityId;
            }
        }
        Test.stopTest();

        System.assertNotEquals(null, ibOppId,       'IB conversion must return an opportunityId');
        System.assertNotEquals(null, standardOppId, 'Standard conversion must return an opportunityId');

        Map<Id, Opportunity> oppsById = new Map<Id, Opportunity>([
            SELECT Id, RecordTypeId
            FROM Opportunity
            WHERE Id IN :(new List<Id>{ ibOppId, standardOppId })
        ]);
        System.assertEquals(ibRtId, oppsById.get(ibOppId).RecordTypeId,
            'IB-tagged Lead must produce an Opportunity with IB_Opportunity record type');
        System.assertNotEquals(ibRtId, oppsById.get(standardOppId).RecordTypeId,
            'Non-IB Lead must keep the org default record type (not IB_Opportunity)');
    }

    @IsTest
    static void testHelperMethods() {
        User mso = getUser(true);
        User rep = getUser(false);

        Boolean msoAuth;
        Boolean repAuth;
        String  status;

        Test.startTest();
        System.runAs(mso) {
            msoAuth = LeadConversionService.hasMsoAuthority();
        }
        System.runAs(rep) {
            repAuth = LeadConversionService.hasMsoAuthority();
        }
        status = LeadConversionService.resolveConvertedStatus();
        Test.stopTest();

        System.assertEquals(true,  msoAuth, 'MSO user authority check must return true');
        System.assertEquals(false, repAuth, 'Non-MSO user authority check must return false');
        System.assertNotEquals(null, status, 'Org must have a converted status configured (S2-LMQ-01 deployed Converted)');
    }

    /**
     * S2-LMQ-21 — Lead.Primary_Campaign__c carries to Opportunity.CampaignId
     * on conversion (IB-LEA-004 AC4, BA confirmed 2026-04-23).
     */
    @IsTest
    static void testPrimaryCampaignCarriesToOpportunity() {
        User mso = getUser(true);
        Campaign c = new Campaign(Name = 'S2LMQ21 Campaign', IsActive = true);
        insert c;

        Lead l = new Lead(
            FirstName = 'Conv',
            LastName  = 'Campaign Carry',
            Company   = 'CampaignCo',
            Email     = 'campaign.carry@healthium.invalid',
            Primary_Campaign__c = c.Id
        );
        insert l;

        Id oppId;
        Test.startTest();
        System.runAs(mso) {
            List<LeadConversionService.ConvertResult> results =
                LeadConversionService.convertLeadAsMso(new List<Id>{ l.Id });
            System.assertEquals(1, results.size(), 'One result expected');
            System.assertEquals(true, results[0].success, 'Convert must succeed: ' + results[0].message);
            oppId = results[0].opportunityId;
        }
        Test.stopTest();

        Opportunity opp = [SELECT Id, CampaignId FROM Opportunity WHERE Id = :oppId];
        System.assertEquals(c.Id, opp.CampaignId,
            'Opportunity.CampaignId must match Lead.Primary_Campaign__c after conversion');
    }
}
@isTest
private class AccountTeamMemberTriggerHandlerTest {

    @isTest static void admin_can_insert_default_role_FLM() {
        Account a = new Account(Name='ATM Probe');
        insert a;
        User u = [SELECT Id FROM User WHERE IsActive=true AND Profile.Name='System Administrator' AND Id != :UserInfo.getUserId() LIMIT 1];
        AccountTeamMember m = new AccountTeamMember(AccountId=a.Id, UserId=u.Id);
        Test.startTest();
        insert m;
        Test.stopTest();
        AccountTeamMember after = [SELECT TeamMemberRole FROM AccountTeamMember WHERE Id=:m.Id];
        System.assertEquals('FLM', after.TeamMemberRole, 'TeamMemberRole must default to FLM');
    }

    @isTest static void admin_can_delete() {
        Account a = new Account(Name='ATM Probe Delete');
        insert a;
        User u = [SELECT Id FROM User WHERE IsActive=true AND Profile.Name='System Administrator' AND Id != :UserInfo.getUserId() LIMIT 1];
        AccountTeamMember m = new AccountTeamMember(AccountId=a.Id, UserId=u.Id, TeamMemberRole='FLM');
        insert m;
        Test.startTest();
        delete m;
        Test.stopTest();
    }

    @isTest static void admin_can_update() {
        Account a = new Account(Name='ATM Probe Update');
        insert a;
        User u = [SELECT Id FROM User WHERE IsActive=true AND Profile.Name='System Administrator' AND Id != :UserInfo.getUserId() LIMIT 1];
        AccountTeamMember m = new AccountTeamMember(AccountId=a.Id, UserId=u.Id, TeamMemberRole='FLM');
        insert m;
        m.TeamMemberRole = 'SLM';
        Test.startTest();
        update m;
        Test.stopTest();
    }

    @isTest static void admin_can_set_explicit_role() {
        Account a = new Account(Name='ATM Probe2');
        insert a;
        User u = [SELECT Id FROM User WHERE IsActive=true AND Profile.Name='System Administrator' AND Id != :UserInfo.getUserId() LIMIT 1];
        AccountTeamMember m = new AccountTeamMember(AccountId=a.Id, UserId=u.Id, TeamMemberRole='SLM');
        Test.startTest();
        insert m;
        Test.stopTest();
        AccountTeamMember after = [SELECT TeamMemberRole FROM AccountTeamMember WHERE Id=:m.Id];
        System.assertEquals('SLM', after.TeamMemberRole);
    }

    @isTest static void non_admin_non_mso_user_is_blocked() {
        Profile stdP = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        User nonPriv = new User(
            FirstName='Atm', LastName='NonPriv', Email='atm.nonpriv@x.com',
            Username='atm.nonpriv@x.com.invalid', Alias='atmnp',
            ProfileId=stdP.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true
        );
        insert nonPriv;
        Account a = new Account(Name='ATM Probe3');
        insert a;
        Test.startTest();
        Boolean blocked = false;
        System.runAs(nonPriv) {
            try {
                insert new AccountTeamMember(AccountId=a.Id, UserId=nonPriv.Id, TeamMemberRole='FLM');
            } catch (DmlException ex) {
                blocked = ex.getMessage().contains('Only MSO');
            }
        }
        Test.stopTest();
        System.assert(blocked, 'Non-MSO non-admin user must be blocked from inserting ATM');
    }

    @isTest static void mso_user_can_insert() {
        Profile stdP = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        User msoU = new User(
            FirstName='Atm', LastName='Mso', Email='atm.mso@x.com',
            Username='atm.mso@x.com.invalid', Alias='atmmso',
            ProfileId=stdP.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true,
            MSO_Conversion_Authority__c=true
        );
        insert msoU;

        Account a = new Account(Name='ATM Probe4');
        insert a;
        insert new AccountShare(AccountId=a.Id, UserOrGroupId=msoU.Id, AccountAccessLevel='Edit', OpportunityAccessLevel='None', CaseAccessLevel='None');
        Test.startTest();
        AccountTeamMember inserted;
        System.runAs(msoU) {
            inserted = new AccountTeamMember(AccountId=a.Id, UserId=msoU.Id, TeamMemberRole='MSO');
            insert inserted;
        }
        Test.stopTest();
        System.assertNotEquals(null, inserted.Id, 'MSO user must be able to insert');
    }
}
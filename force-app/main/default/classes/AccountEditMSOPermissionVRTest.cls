/**
 * AccountEditMSOPermissionVRTest
 *
 * QA Tracker Account #2 (FP6E) — Account create/edit restricted to MSO.
 *
 * The validation rule `Account_Edit_Requires_MSO_Permission` blocks any
 * Account insert or update unless the running user has the
 * `Manage_Account_Records` custom permission OR is on the `System
 * Administrator` profile (admins / automation runs).
 *
 * Strategy: spin up a non-admin Standard User via TestDataFactory, runAs that
 * user, attempt an insert and assert the VR fires. Then assign
 * `PS_MSO_Conversion` (which grants `Manage_Account_Records`) and re-attempt
 * to prove the bypass path works.
 */
@IsTest
private class AccountEditMSOPermissionVRTest {

    @IsTest
    static void blocks_non_mso_user_from_inserting_account() {
        User u = TestDataFactory.createUser();

        Test.startTest();
        DmlException caught = null;
        System.runAs(u) {
            try {
                insert new Account(Name = 'Blocked Account');
            } catch (DmlException ex) {
                caught = ex;
            }
        }
        Test.stopTest();

        System.assertNotEquals(
            null,
            caught,
            'Non-MSO user without Manage_Account_Records should be blocked by the VR'
        );
        System.assert(
            caught.getMessage().contains('Only the MSO team'),
            'Expected MSO-only error. Actual: ' + caught.getMessage()
        );
    }

    @IsTest
    static void allows_mso_user_to_insert_account() {
        User u = TestDataFactory.createUser();
        PermissionSet ps = [
            SELECT Id FROM PermissionSet WHERE Name = 'PS_MSO_Conversion' LIMIT 1
        ];
        // PSA insert is a setup-object DML; isolate it via runAs to avoid
        // MIXED_DML_OPERATION versus any non-setup DML (Rep_Profile__c)
        // implicitly executed by TestDataFactory.createUser().
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert new PermissionSetAssignment(
                AssigneeId = u.Id,
                PermissionSetId = ps.Id
            );
        }

        Test.startTest();
        Account a = new Account(Name = 'MSO Created Account');
        System.runAs(u) {
            insert a;
        }
        Test.stopTest();

        System.assertNotEquals(null, a.Id, 'MSO user should be able to insert Account');
    }

    @IsTest
    static void admin_can_insert_via_profile_bypass() {
        // Default test running user is the running System Administrator, who is
        // bypassed by the $Profile.Name check in the VR. Insert should succeed
        // without needing the Manage_Account_Records custom permission.
        Test.startTest();
        Account a = new Account(Name = 'Admin Bypass Account');
        insert a;
        Test.stopTest();

        System.assertNotEquals(null, a.Id, 'System Administrator profile should bypass the VR');
    }
}
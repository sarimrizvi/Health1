/**
 * AccountAutoAddTeamMemberFlowTest
 *
 * Verifies the after-update flow
 * `Account_Auto_Add_Team_Member_On_Owner_Change` (QA Tracker Account #3 / FP6E).
 * When an Account's OwnerId changes, the flow must insert an
 * AccountTeamMember row for the new owner with TeamMemberRole = "Sales Rep",
 * skipping when one already exists.
 */
@IsTest
private class AccountAutoAddTeamMemberFlowTest {

    @IsTest
    static void inserts_team_member_when_owner_changes() {
        User rep = TestDataFactory.createUser();
        Account a = TestDataFactory.createAccount(new Map<String, Object>{
            'Name' => 'Team Member Flow Test'
        });

        Test.startTest();
        a.OwnerId = rep.Id;
        update a;
        Test.stopTest();

        List<AccountTeamMember> teamRows = [
            SELECT Id, UserId, TeamMemberRole
            FROM AccountTeamMember
            WHERE AccountId = :a.Id AND UserId = :rep.Id
        ];
        System.assertEquals(
            1,
            teamRows.size(),
            'Owner change must insert exactly one AccountTeamMember for the new owner'
        );
        System.assertEquals('Sales Rep', teamRows[0].TeamMemberRole,
            'TeamMemberRole must be Sales Rep per QA Tracker Account #3');
    }

    @IsTest
    static void is_idempotent_when_team_member_already_present() {
        User rep = TestDataFactory.createUser();
        Account a = TestDataFactory.createAccount(new Map<String, Object>{
            'Name' => 'Idempotent Team Member Test'
        });

        // Seed the AccountTeamMember row up-front so the flow's lookup finds it.
        insert new AccountTeamMember(
            AccountId = a.Id,
            UserId = rep.Id,
            TeamMemberRole = 'Sales Rep'
        );

        Test.startTest();
        a.OwnerId = rep.Id;
        update a;
        Test.stopTest();

        Integer teamCount = [
            SELECT count()
            FROM AccountTeamMember
            WHERE AccountId = :a.Id AND UserId = :rep.Id
        ];
        System.assertEquals(
            1,
            teamCount,
            'Flow must not create a duplicate AccountTeamMember when one already exists'
        );
    }
}
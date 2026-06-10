/**
 * VisitFeedbackTest
 *
 * Coverage for the Visit_Feedback__c child object introduced for
 * QA Tracker Visit #3 ("Visit and participant feedback pending").
 *
 * Scenarios:
 *  - Happy path: insert a parent Visit__c plus three feedback rows
 *    (positive / neutral / negative-with-comment); assert all three
 *    persist and that the before-save flow defaults Captured_At__c
 *    and Captured_By__c when blank.
 *  - Validation rule: inserting a Negative feedback with blank Comments
 *    must throw a DmlException that mentions the Comments field.
 */
@isTest
private class VisitFeedbackTest {

    /**
     * Builds and inserts a Visit__c using TestDataFactory-provided
     * Account + Contact, then returns the inserted Visit.
     */
    private static Visit__c createVisit() {
        Account acct = TestDataFactory.createAccount();
        Contact con = TestDataFactory.createContact(
            new Map<String, Object>{ 'AccountId' => acct.Id }
        );
        Visit__c v = new Visit__c(
            Account__c = acct.Id,
            Contact__c = con.Id,
            Planned_Visit_Date__c = Date.today()
        );
        insert v;
        return v;
    }

    @isTest
    static void insertsThreeFeedbackRowsAcrossSentiments() {
        Visit__c v = createVisit();

        Visit_Feedback__c fbPositive = new Visit_Feedback__c(
            Visit__c = v.Id,
            Participant_Type__c = 'Doctor',
            Rating__c = '5',
            Sentiment__c = 'Positive'
        );
        Visit_Feedback__c fbNeutral = new Visit_Feedback__c(
            Visit__c = v.Id,
            Participant_Type__c = 'Nurse',
            Rating__c = '3',
            Sentiment__c = 'Neutral'
        );
        Visit_Feedback__c fbNegative = new Visit_Feedback__c(
            Visit__c = v.Id,
            Participant_Type__c = 'Procurement',
            Rating__c = '1',
            Sentiment__c = 'Negative',
            Comments__c = 'Pricing felt too high vs competitor; revisit quote.'
        );

        Test.startTest();
        insert new List<Visit_Feedback__c>{ fbPositive, fbNeutral, fbNegative };
        Test.stopTest();

        List<Visit_Feedback__c> stored = [
            SELECT Id, Sentiment__c, Captured_At__c, Captured_By__c
            FROM Visit_Feedback__c
            WHERE Visit__c = :v.Id
        ];
        System.assertEquals(3, stored.size(), 'Expected 3 feedback rows on the parent Visit');

        for (Visit_Feedback__c fb : stored) {
            System.assertNotEquals(null, fb.Captured_At__c,
                'Before-save flow should default Captured_At__c when blank');
            System.assertEquals(UserInfo.getUserId(), fb.Captured_By__c,
                'Before-save flow should default Captured_By__c to the running user');
        }
    }

    @isTest
    static void validationRuleBlocksNegativeWithoutComments() {
        Visit__c v = createVisit();

        Visit_Feedback__c bad = new Visit_Feedback__c(
            Visit__c = v.Id,
            Participant_Type__c = 'Doctor',
            Rating__c = '2',
            Sentiment__c = 'Negative'
            // Comments__c intentionally blank
        );

        Boolean threw = false;
        String message = '';
        Test.startTest();
        try {
            insert bad;
        } catch (DmlException e) {
            threw = true;
            message = e.getMessage();
        }
        Test.stopTest();

        System.assertEquals(true, threw,
            'Comments_Required_If_Negative VR must block insert when Comments is blank');
        System.assert(message.contains('Comments'),
            'Validation error message should reference the Comments field. Got: ' + message);
    }
}
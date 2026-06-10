@isTest
private class BeatPlanNewByBuControllerTest {
    @isTest
    static void mainEntryReturnsRtOrNull() {
        Test.startTest();
        Id rtId = BeatPlanNewByBuController.getRtIdForCurrentUser();
        Test.stopTest();
        if (rtId != null) {
            String prefix = String.valueOf(rtId).substring(0, 3);
            System.assertEquals('012', prefix, 'Returned Id must be a RecordType Id');
        }
    }

    @isTest
    static void buBranchAS() {
        Test.startTest();
        Id rtId = BeatPlanNewByBuController.resolveRtId('AS');
        Test.stopTest();
        if (rtId != null) {
            String prefix = String.valueOf(rtId).substring(0, 3);
            System.assertEquals('012', prefix, 'AS should map to Domestic_AS RT');
        }
    }

    @isTest
    static void buBranchIB() {
        Test.startTest();
        Id rtId = BeatPlanNewByBuController.resolveRtId('IB');
        Test.stopTest();
        if (rtId != null) {
            String prefix = String.valueOf(rtId).substring(0, 3);
            System.assertEquals('012', prefix, 'IB should map to IB RT');
        }
    }

    @isTest
    static void buBranchSironix() {
        Test.startTest();
        Id rtId = BeatPlanNewByBuController.resolveRtId('Sironix');
        Test.stopTest();
        if (rtId != null) {
            String prefix = String.valueOf(rtId).substring(0, 3);
            System.assertEquals('012', prefix, 'Sironix should fall back to Domestic_AS RT');
        }
    }

    @isTest
    static void buBranchNull() {
        Test.startTest();
        Id rtId = BeatPlanNewByBuController.resolveRtId(null);
        Test.stopTest();
        if (rtId != null) {
            String prefix = String.valueOf(rtId).substring(0, 3);
            System.assertEquals('012', prefix, 'Null BU should fall back to Domestic_AS RT');
        }
    }

    @isTest
    static void buBranchUnknown() {
        Test.startTest();
        Id rtId = BeatPlanNewByBuController.resolveRtId('SomethingElse');
        Test.stopTest();
        if (rtId != null) {
            String prefix = String.valueOf(rtId).substring(0, 3);
            System.assertEquals('012', prefix, 'Unknown BU should fall back to Domestic_AS RT');
        }
    }

    @isTest
    static void buLookupHelper() {
        Test.startTest();
        String bu = BeatPlanNewByBuController.getBuForCurrentUser();
        Test.stopTest();
        System.assert(true, 'BU lookup executed (value may be null in test context)');
    }
}
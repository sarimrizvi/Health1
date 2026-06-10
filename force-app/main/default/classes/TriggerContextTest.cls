@isTest
private class TriggerContextTest {

    @isTest
    static void testSetAndHasExecutedPositive() {
        TriggerContext.reset();
        TriggerContext.setExecuted('Account.beforeUpdate');
        System.assertEquals(true, TriggerContext.hasExecuted('Account.beforeUpdate'),
            'Key set via setExecuted should be found by hasExecuted');
    }

    @isTest
    static void testHasExecutedNegativeNeverSet() {
        TriggerContext.reset();
        System.assertEquals(false, TriggerContext.hasExecuted('Contact.afterInsert'),
            'Key never set should return false from hasExecuted');
    }

    @isTest
    static void testResetClearsAllKeys() {
        TriggerContext.reset();
        TriggerContext.setExecuted('Account.beforeUpdate');
        TriggerContext.setExecuted('Contact.afterInsert');
        TriggerContext.setExecuted('Opportunity.beforeDelete');
        TriggerContext.reset();
        System.assertEquals(0, TriggerContext.size(),
            'reset() should clear all keys; size should be 0');
        System.assertEquals(false, TriggerContext.hasExecuted('Account.beforeUpdate'),
            'Previously set key should not be found after full reset');
    }

    @isTest
    static void testResetSingleKeyPreservesOthers() {
        TriggerContext.reset();
        TriggerContext.setExecuted('Account.beforeUpdate');
        TriggerContext.setExecuted('Contact.afterInsert');
        TriggerContext.reset('Account.beforeUpdate');
        System.assertEquals(false, TriggerContext.hasExecuted('Account.beforeUpdate'),
            'Removed key should no longer be present');
        System.assertEquals(true, TriggerContext.hasExecuted('Contact.afterInsert'),
            'Other key should still be present after single-key reset');
        System.assertEquals(1, TriggerContext.size(),
            'Size should be 1 after removing one of two keys');
    }

    @isTest
    static void testNullKeyHandling() {
        TriggerContext.reset();
        // setExecuted(null) must be a no-op
        TriggerContext.setExecuted(null);
        System.assertEquals(0, TriggerContext.size(),
            'setExecuted(null) should not add any key');
        // hasExecuted(null) must return false, not throw
        System.assertEquals(false, TriggerContext.hasExecuted(null),
            'hasExecuted(null) should return false');
        // reset(null) must be a no-op
        TriggerContext.setExecuted('Account.beforeUpdate');
        TriggerContext.reset(null);
        System.assertEquals(1, TriggerContext.size(),
            'reset(null) should not remove any existing key');
    }

    @isTest
    static void testBulkSet1000Keys() {
        TriggerContext.reset();
        for (Integer i = 0; i < 1000; i++) {
            TriggerContext.setExecuted('Key.' + i);
        }
        System.assertEquals(1000, TriggerContext.size(),
            'After setting 1000 distinct keys, size() should equal 1000');
        // Verify a sample to confirm no LimitException occurred and values are accessible
        System.assertEquals(true, TriggerContext.hasExecuted('Key.0'),
            'First key of bulk set should be present');
        System.assertEquals(true, TriggerContext.hasExecuted('Key.999'),
            'Last key of bulk set should be present');
        TriggerContext.reset();
    }

    @isTest
    static void testMultipleKeysCoexist() {
        TriggerContext.reset();
        String key1 = 'Account.beforeUpdate';
        String key2 = 'Contact.afterInsert';
        String key3 = 'Opportunity.beforeDelete';
        TriggerContext.setExecuted(key1);
        TriggerContext.setExecuted(key2);
        TriggerContext.setExecuted(key3);
        System.assertEquals(true, TriggerContext.hasExecuted(key1), 'key1 should be present');
        System.assertEquals(true, TriggerContext.hasExecuted(key2), 'key2 should be present');
        System.assertEquals(true, TriggerContext.hasExecuted(key3), 'key3 should be present');
        System.assertEquals(false, TriggerContext.hasExecuted('Lead.afterUpdate'),
            'Unset key should not be found alongside other set keys');
    }

    @isTest
    static void testSizeMethod() {
        TriggerContext.reset();
        System.assertEquals(0, TriggerContext.size(), 'Initial size should be 0 after reset');
        TriggerContext.setExecuted('Key.A');
        System.assertEquals(1, TriggerContext.size(), 'Size should be 1 after one setExecuted');
        TriggerContext.setExecuted('Key.B');
        System.assertEquals(2, TriggerContext.size(), 'Size should be 2 after two setExecuted');
        // Setting the same key again should not increase size
        TriggerContext.setExecuted('Key.A');
        System.assertEquals(2, TriggerContext.size(),
            'Size should remain 2 when duplicate key is set');
        TriggerContext.reset('Key.A');
        System.assertEquals(1, TriggerContext.size(), 'Size should be 1 after removing one key');
        TriggerContext.reset();
        System.assertEquals(0, TriggerContext.size(), 'Size should be 0 after full reset');
    }
}
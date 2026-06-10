/**
 * TriggerContext provides a lightweight, transaction-scoped recursion guard for
 * Salesforce trigger handlers. It tracks a set of string keys that represent
 * handler executions already completed within the current transaction, preventing
 * duplicate processing when triggers fire multiple times (e.g., from workflow
 * field updates or cascading DML). Callers register a key after processing and
 * check before processing to short-circuit re-entrant execution.
 *
 * Example usage:
 *   if (TriggerContext.hasExecuted('Account.beforeUpdate')) return;
 *   TriggerContext.setExecuted('Account.beforeUpdate');
 *   // ... handler logic ...
 */
public inherited sharing class TriggerContext {

    private static Set<String> EXECUTED_KEYS = new Set<String>();

    /**
     * Marks the given key as executed for this transaction.
     * Null keys are silently ignored (no-op).
     *
     * @param key A unique string identifying the handler execution (e.g., 'Account.beforeUpdate').
     */
    public static void setExecuted(String key) {
        if (key == null) {
            return;
        }
        EXECUTED_KEYS.add(key);
    }

    /**
     * Returns true if the given key has already been marked as executed.
     * Null keys return false without throwing.
     *
     * @param key The handler execution key to check.
     * @return True if the key was previously set; false otherwise, including if key is null.
     */
    public static Boolean hasExecuted(String key) {
        if (key == null) {
            return false;
        }
        return EXECUTED_KEYS.contains(key);
    }

    /**
     * Clears ALL executed keys. Use this as a test seam or to fully reset
     * recursion state between logical units within a transaction.
     */
    public static void reset() {
        EXECUTED_KEYS.clear();
    }

    /**
     * Removes ONLY the specified key from the executed set, preserving all other keys.
     * Null keys are silently ignored (no-op).
     *
     * @param key The specific handler execution key to remove.
     */
    public static void reset(String key) {
        if (key == null) {
            return;
        }
        EXECUTED_KEYS.remove(key);
    }

    /**
     * Returns the count of keys currently marked as executed.
     *
     * @return Integer count of executed keys.
     */
    public static Integer size() {
        return EXECUTED_KEYS.size();
    }
}
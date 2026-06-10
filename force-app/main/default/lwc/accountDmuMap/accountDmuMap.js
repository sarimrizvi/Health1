/**
 * AccountDmuMap
 *
 * Decision-Making-Unit view for an Account. Reads
 * AccountContactRelation rows with Hospital_Role__c populated, groups
 * them by that role, and renders one tile per role with the Contacts
 * underneath. Closes ACT-002 AC78.
 *
 * The Apex method is cacheable — the DMU rarely changes mid-visit, and
 * the widget sits on the Account record page where users expect
 * near-instant rendering.
 */
import { LightningElement, api, wire } from 'lwc';
import getDmuForAccount from '@salesforce/apex/AccountDmuController.getDmuForAccount';

export default class AccountDmuMap extends LightningElement {
    @api recordId;

    members = [];
    errorMessage = '';

    @wire(getDmuForAccount, { accountId: '$recordId' })
    wiredDmu({ data, error }) {
        if (data) {
            this.members = data;
            this.errorMessage = '';
        } else if (error) {
            this.members = [];
            this.errorMessage = error.body && error.body.message
                ? error.body.message
                : 'Could not load DMU.';
        }
    }

    get hasMembers() {
        return Array.isArray(this.members) && this.members.length > 0;
    }

    /**
     * Shape the flat list into role-keyed groups. Each group is
     * { role, count, members[] } — drives the template render.
     */
    get groups() {
        if (!this.hasMembers) return [];
        const byRole = new Map();
        for (const m of this.members) {
            const r = m.hospitalRole || '(unassigned)';
            if (!byRole.has(r)) byRole.set(r, []);
            byRole.get(r).push(m);
        }
        return Array.from(byRole.entries()).map(([role, ms]) => ({
            role,
            count: ms.length,
            members: ms
        }));
    }
}
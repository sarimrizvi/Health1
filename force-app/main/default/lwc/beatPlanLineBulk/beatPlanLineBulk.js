import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import createLines from '@salesforce/apex/BeatPlanLineBulkController.createLines';

const FIELDS = [
    'Planned_Visit_Date__c',
    'Account__c',
    'Contact__c',
    'Lead__c',
    'Visit_Type__c',
    'Joint_Visit_Planned__c',
    'Visit_Objective_Primary__c'
];

export default class BeatPlanLineBulk extends LightningElement {
    @api recordId;

    rows = [];
    saving = false;
    _uid = 0;

    get hasRows() {
        return this.rows.length > 0;
    }

    addRow() {
        this._uid += 1;
        this.rows = [...this.rows, { uid: `r-${this._uid}`, displayIndex: this.rows.length + 1 }];
    }

    removeRow(event) {
        const i = parseInt(event.currentTarget.dataset.row, 10);
        const next = [...this.rows];
        next.splice(i, 1);
        this.rows = next.map((r, idx) => ({ ...r, displayIndex: idx + 1 }));
    }

    async saveAll() {
        if (!this.recordId) {
            this.toast('Error', 'Open this from a Beat Plan record page.', 'error');
            return;
        }

        const forms = this.template.querySelectorAll('lightning-record-edit-form');
        const payload = [];
        const errors = [];

        forms.forEach((form, idx) => {
            const row = {};
            form.querySelectorAll('lightning-input-field').forEach(f => {
                if (FIELDS.includes(f.fieldName)) {
                    row[f.fieldName] = f.value ?? null;
                }
            });

            const lineNum = idx + 1;
            if (!row.Planned_Visit_Date__c) {
                errors.push(`Line ${lineNum}: Planned Visit Date is required.`);
            }
            if (!row.Contact__c && !row.Lead__c) {
                errors.push(`Line ${lineNum}: Contact or Lead is required.`);
            }
            payload.push(row);
        });

        if (errors.length > 0) {
            this.toast('Fix these before saving', errors.join('\n'), 'warning', 'sticky');
            return;
        }
        if (payload.length === 0) {
            this.toast('Nothing to save', 'Add at least one row first.', 'warning');
            return;
        }

        this.saving = true;
        try {
            const resp = await createLines({ beatPlanId: this.recordId, rows: payload });
            if (resp && resp.allOk) {
                this.toast('Saved', `${resp.successCount} beat plan line(s) created.`, 'success');
                this.rows = [];
                this.dispatchEvent(new CustomEvent('linescreated', { detail: { count: resp.successCount } }));
            } else {
                const lines = (resp?.rows || [])
                    .filter(r => !r.ok)
                    .map(r => `Line ${r.index + 1}: ${r.error}`);
                const msg = lines.length
                    ? lines.join('\n')
                    : 'Save failed but no per-row errors returned.';
                this.toast('Save failed — no rows saved', msg, 'error', 'sticky');
            }
        } catch (e) {
            this.toast('Save failed', this.errorMessage(e), 'error', 'sticky');
        } finally {
            this.saving = false;
        }
    }

    toast(title, message, variant, mode) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant, mode: mode || 'dismissable' }));
    }

    errorMessage(e) {
        if (e?.body?.fieldErrors) {
            const all = Object.values(e.body.fieldErrors).flat().map(x => x.message).join('; ');
            if (all) return all;
        }
        if (e?.body?.pageErrors?.length) {
            return e.body.pageErrors.map(x => x.message).join('; ');
        }
        return e?.body?.message || e?.message || 'Unknown error';
    }
}
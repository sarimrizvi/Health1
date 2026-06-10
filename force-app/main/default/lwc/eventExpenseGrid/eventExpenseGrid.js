import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import loadGrid from '@salesforce/apex/EventExpenseGridController.loadGrid';
import saveGrid from '@salesforce/apex/EventExpenseGridController.saveGrid';

export default class EventExpenseGrid extends LightningElement {
    @api recordId;

    rows = [];
    attachmentCount = 0;
    canEditBudget = false;
    canEditActual = false;
    showActualColumn = false;
    recordTypeDevName;
    error;
    saving = false;
    wiredResult;

    @wire(loadGrid, { eventId: '$recordId' })
    handleLoad(result) {
        this.wiredResult = result;
        const { data, error } = result;
        if (data) {
            this.rows = (data.rows || []).map((r, idx) => ({
                key: `r-${idx}`,
                expenseId: r.expenseId,
                category: r.category,
                budgetAmount: r.budgetAmount,
                actualAmount: r.actualAmount,
                description: r.description
            }));
            this.attachmentCount = data.attachmentCount || 0;
            this.canEditBudget = Boolean(data.canEditBudget);
            this.canEditActual = Boolean(data.canEditActual);
            this.showActualColumn = Boolean(data.showActualColumn);
            this.recordTypeDevName = data.recordTypeDevName;
            this.error = undefined;
        } else if (error) {
            this.error = error?.body?.message || error?.message || 'Failed to load expenses';
        }
    }

    handleFieldChange(event) {
        const idx = Number(event.target.dataset.idx);
        const field = event.target.dataset.field;
        const value = event.target.value;
        const updated = [...this.rows];
        updated[idx] = {
            ...updated[idx],
            [field]: field === 'description' ? value : (value === '' ? null : Number(value))
        };
        this.rows = updated;
    }

    async handleSave() {
        this.saving = true;
        try {
            const payload = this.rows.map(r => ({
                expenseId: r.expenseId,
                category: r.category,
                budgetAmount: r.budgetAmount,
                actualAmount: r.actualAmount,
                description: r.description
            }));
            await saveGrid({ eventId: this.recordId, rows: payload });
            this.dispatchEvent(new ShowToastEvent({
                title: 'Expenses saved',
                message: 'All expense rows have been saved.',
                variant: 'success'
            }));
            await refreshApex(this.wiredResult);
        } catch (e) {
            const msg = e?.body?.message || e?.message || 'Save failed';
            this.dispatchEvent(new ShowToastEvent({
                title: 'Save failed',
                message: msg,
                variant: 'error'
            }));
        } finally {
            this.saving = false;
        }
    }

    get hasNoAttachments() {
        return this.attachmentCount === 0;
    }

    get totalBudget() {
        return this.rows.reduce((sum, r) => sum + (Number(r.budgetAmount) || 0), 0);
    }

    get totalActual() {
        return this.rows.reduce((sum, r) => sum + (Number(r.actualAmount) || 0), 0);
    }

    get budgetDisabled() {
        return !this.canEditBudget;
    }

    get actualDisabled() {
        return !this.canEditActual;
    }

    get descriptionDisabled() {
        return !(this.canEditBudget || this.canEditActual);
    }

    get saveDisabled() {
        return this.saving || (!this.canEditBudget && !this.canEditActual);
    }

    get readOnlyMessage() {
        if (this.canEditBudget || this.canEditActual) return null;
        if (this.showActualColumn) {
            return 'Expenses are read-only. Budget is editable while status is Draft; Actual becomes editable once the event is Approved.';
        }
        return 'Expenses are read-only. Budget is editable only while status is Draft.';
    }
}
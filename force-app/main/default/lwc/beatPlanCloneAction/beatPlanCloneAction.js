import { LightningElement, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import cloneWithData from '@salesforce/apex/BeatPlanCloneController.cloneWithData';

export default class BeatPlanCloneAction extends NavigationMixin(LightningElement) {
    @api recordId;
    chosenDate = '';
    isLoading = false;

    handleDateChange(event) {
        this.chosenDate = event.target.value;
    }

    get cloneDisabled() {
        return this.isLoading || !this.chosenDate;
    }

    async handleClone() {
        if (!this.chosenDate) return;
        this.isLoading = true;
        try {
            const newId = await cloneWithData({
                sourcePlanId: this.recordId,
                newWeekStart: this.chosenDate
            });
            this.dispatchEvent(new ShowToastEvent({
                title: 'Cloned',
                message: 'New draft Beat Plan created. Opening…',
                variant: 'success'
            }));
            this.dispatchEvent(new CloseActionScreenEvent());
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: { recordId: newId, objectApiName: 'Beat_Plan__c', actionName: 'view' }
            });
        } catch (err) {
            const msg = (err && err.body && err.body.message) || err.message || 'Clone failed.';
            this.dispatchEvent(new ShowToastEvent({ title: 'Clone failed', message: msg, variant: 'error' }));
            this.isLoading = false;
        }
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }
}
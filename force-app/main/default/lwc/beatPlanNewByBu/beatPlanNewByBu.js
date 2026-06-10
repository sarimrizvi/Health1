import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { CloseActionScreenEvent } from 'lightning/actions';
import getRtForCurrentUser from '@salesforce/apex/BeatPlanNewByBuController.getRtIdForCurrentUser';

export default class BeatPlanNewByBu extends NavigationMixin(LightningElement) {
    navigated = false;

    @wire(getRtForCurrentUser)
    wiredRt({ data, error }) {
        if (this.navigated) return;
        if (data) {
            this.navigated = true;
            this[NavigationMixin.Navigate]({
                type: 'standard__objectPage',
                attributes: {
                    objectApiName: 'Beat_Plan__c',
                    actionName: 'new'
                },
                state: {
                    recordTypeId: data,
                    useRecordTypeCheck: '1',
                    nooverride: '1'
                }
            });
            this.dispatchEvent(new CloseActionScreenEvent());
        } else if (error) {
            this.navigated = true;
            this[NavigationMixin.Navigate]({
                type: 'standard__objectPage',
                attributes: {
                    objectApiName: 'Beat_Plan__c',
                    actionName: 'new'
                }
            });
            this.dispatchEvent(new CloseActionScreenEvent());
        }
    }
}
import { LightningElement, api } from 'lwc';

export default class EventFilesSaveFirstHint extends LightningElement {
    @api recordId;
    get isSaved() {
        return Boolean(this.recordId);
    }
}
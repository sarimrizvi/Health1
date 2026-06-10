import { LightningElement } from 'lwc';

export default class CoachingRatingScaleCard extends LightningElement {
    levels = [
        {
            key: 'D1',
            value: 1,
            label: 'Basic',
            competence: 'Some competence',
            cue: 'Demonstrates basic level of competencies and needs training & frequent direction.',
            style: 'slds-theme_error'
        },
        {
            key: 'D2',
            value: 2,
            label: 'Intermediate',
            competence: 'Low to some competence',
            cue: 'Inconsistent demonstration of this competency and needs frequent coaching dialogue to improve.',
            style: 'slds-theme_warning'
        },
        {
            key: 'D3',
            value: 3,
            label: 'Advanced',
            competence: 'Moderate to high competence',
            cue: 'Able to demonstrate this competency in most situations; needs support in difficult & complex business situations.',
            style: 'slds-theme_info'
        },
        {
            key: 'D4',
            value: 4,
            label: 'Role Model',
            competence: 'Highly competent',
            cue: 'Demonstrates this competency consistently in all business situations and needs minimal direction.',
            style: 'slds-theme_success'
        }
    ];
}
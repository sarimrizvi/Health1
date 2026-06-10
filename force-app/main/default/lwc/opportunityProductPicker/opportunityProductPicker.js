/**
 * OpportunityProductPicker
 *
 * Cascading product picker for the IB Opportunity record page (IB-OPP-003).
 *
 * UX:
 *   1. User selects Vertical (default = 'IB')
 *   2. Division dropdown loads from Apex (filtered to that Vertical)
 *   3. Category dropdown loads from Apex (filtered to Vertical+Division)
 *   4. Product dropdown loads matching SKUs (with ProductCode, MRP)
 *   5. User enters Quantity + Unit Price → clicks Add
 *   6. Apex creates the OpportunityLineItem and stamps SKU_Code/SKU_Name on Opp
 *
 * Designed to live on the IB Opportunity record page. Visibility is
 * managed at the FlexiPage level (per-RT visibility rule).
 *
 * Wires that need fresh queries on user input use refreshApex pattern
 * via wired functions; the dropdowns themselves use imperative Apex
 * (because they depend on user-changed state, not record state).
 */
import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDivisions from '@salesforce/apex/ProductPickerController.getDivisions';
import getCategories from '@salesforce/apex/ProductPickerController.getCategories';
import getProducts from '@salesforce/apex/ProductPickerController.getProducts';
import addProductToOpportunity from '@salesforce/apex/ProductPickerController.addProductToOpportunity';

const VERTICAL_OPTIONS = [
    { label: 'IB',          value: 'IB' },
    { label: 'Domestic AS', value: 'Domestic AS' },
    { label: 'Sironix',     value: 'Sironix' }
];

export default class OpportunityProductPicker extends LightningElement {
    @api recordId;

    verticalOptions = VERTICAL_OPTIONS;
    selectedVertical = 'IB';
    selectedDivision = '';
    selectedCategory = '';
    selectedProductId = '';

    divisionOptions = [];
    categoryOptions = [];
    productOptions = [];

    quantity;
    unitPrice;
    isAdding = false;

    connectedCallback() {
        this.loadDivisions();
    }

    handleVerticalChange(event) {
        this.selectedVertical = event.detail.value;
        this.selectedDivision = '';
        this.selectedCategory = '';
        this.selectedProductId = '';
        this.divisionOptions = [];
        this.categoryOptions = [];
        this.productOptions = [];
        this.loadDivisions();
    }

    handleDivisionChange(event) {
        this.selectedDivision = event.detail.value;
        this.selectedCategory = '';
        this.selectedProductId = '';
        this.categoryOptions = [];
        this.productOptions = [];
        this.loadCategories();
    }

    handleCategoryChange(event) {
        this.selectedCategory = event.detail.value;
        this.selectedProductId = '';
        this.productOptions = [];
        this.loadProducts();
    }

    handleProductChange(event) {
        this.selectedProductId = event.detail.value;
    }

    handleQuantityChange(event) {
        this.quantity = parseFloat(event.detail.value);
    }

    handleUnitPriceChange(event) {
        this.unitPrice = parseFloat(event.detail.value);
    }

    async loadDivisions() {
        try {
            const result = await getDivisions({ vertical: this.selectedVertical });
            this.divisionOptions = result.map((v) => ({ label: v, value: v }));
        } catch (e) {
            this.toastError('Could not load divisions', e);
        }
    }

    async loadCategories() {
        try {
            const result = await getCategories({
                vertical: this.selectedVertical,
                division: this.selectedDivision
            });
            this.categoryOptions = result.map((v) => ({ label: v, value: v }));
        } catch (e) {
            this.toastError('Could not load categories', e);
        }
    }

    async loadProducts() {
        try {
            const result = await getProducts({
                vertical: this.selectedVertical,
                division: this.selectedDivision,
                category: this.selectedCategory
            });
            this.productOptions = result.map((p) => ({
                label: `${p.name} (${p.productCode || '—'})`,
                value: p.id
            }));
        } catch (e) {
            this.toastError('Could not load products', e);
        }
    }

    get canAdd() {
        return (
            this.recordId &&
            this.selectedProductId &&
            this.quantity > 0 &&
            this.unitPrice >= 0 &&
            !this.isAdding
        );
    }

    get addDisabled() {
        return !this.canAdd;
    }

    get divisionDisabled() {
        return !this.selectedVertical;
    }

    async handleAdd() {
        if (!this.canAdd) return;
        this.isAdding = true;
        try {
            const oliId = await addProductToOpportunity({
                opportunityId: this.recordId,
                productId: this.selectedProductId,
                quantity: this.quantity,
                unitPrice: this.unitPrice
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Product added',
                    message: `Line item ${oliId} created on this Opportunity.`,
                    variant: 'success'
                })
            );
            this.selectedProductId = '';
            this.quantity = undefined;
            this.unitPrice = undefined;
        } catch (e) {
            this.toastError('Could not add product', e);
        } finally {
            this.isAdding = false;
        }
    }

    toastError(title, e) {
        const msg = e && e.body && e.body.message ? e.body.message : 'Unknown error';
        this.dispatchEvent(
            new ShowToastEvent({
                title,
                message: msg,
                variant: 'error'
            })
        );
    }
}
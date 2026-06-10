import { LightningElement, track } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getEventsInRange from '@salesforce/apex/EventsCalendarController.getEventsInRange';

const MONTH_NAMES = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
];
const WEEKDAY_NAMES = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

export default class EventsCalendar extends NavigationMixin(LightningElement) {
    @track viewYear;
    @track viewMonth; // 0-indexed
    @track weeks = [];
    @track loading = false;
    @track errorMessage;

    connectedCallback() {
        const now = new Date();
        this.viewYear = now.getFullYear();
        this.viewMonth = now.getMonth();
        this.refresh();
    }

    get monthLabel() {
        return `${MONTH_NAMES[this.viewMonth]} ${this.viewYear}`;
    }

    get weekdayNames() {
        return WEEKDAY_NAMES.map(n => ({ key: n, label: n }));
    }

    prevMonth() {
        const d = new Date(this.viewYear, this.viewMonth - 1, 1);
        this.viewYear = d.getFullYear();
        this.viewMonth = d.getMonth();
        this.refresh();
    }

    nextMonth() {
        const d = new Date(this.viewYear, this.viewMonth + 1, 1);
        this.viewYear = d.getFullYear();
        this.viewMonth = d.getMonth();
        this.refresh();
    }

    today() {
        const now = new Date();
        this.viewYear = now.getFullYear();
        this.viewMonth = now.getMonth();
        this.refresh();
    }

    async refresh() {
        this.loading = true;
        this.errorMessage = undefined;
        try {
            // Grid spans from the Sunday before the 1st to the Saturday after the last day.
            const firstOfMonth = new Date(this.viewYear, this.viewMonth, 1);
            const gridStart = new Date(firstOfMonth);
            gridStart.setDate(gridStart.getDate() - gridStart.getDay());
            const lastOfMonth = new Date(this.viewYear, this.viewMonth + 1, 0);
            const gridEnd = new Date(lastOfMonth);
            gridEnd.setDate(gridEnd.getDate() + (6 - gridEnd.getDay()));

            const events = await getEventsInRange({
                startDate: this.toIsoDate(gridStart),
                endDate: this.toIsoDate(gridEnd)
            });

            this.weeks = this.buildGrid(gridStart, gridEnd, events);
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Failed to load events';
        } finally {
            this.loading = false;
        }
    }

    buildGrid(gridStart, gridEnd, events) {
        const todayIso = this.toIsoDate(new Date());
        const eventsByDay = new Map();
        for (const ev of events || []) {
            const start = ev.startDate;
            const end = ev.endDate || ev.startDate;
            let cursor = new Date(start + 'T00:00:00');
            const endDt = new Date(end + 'T00:00:00');
            while (cursor <= endDt) {
                const key = this.toIsoDate(cursor);
                if (!eventsByDay.has(key)) eventsByDay.set(key, []);
                eventsByDay.get(key).push(ev);
                cursor.setDate(cursor.getDate() + 1);
            }
        }

        const weeks = [];
        let current = [];
        let cursor = new Date(gridStart);
        while (cursor <= gridEnd) {
            const iso = this.toIsoDate(cursor);
            const inMonth = cursor.getMonth() === this.viewMonth;
            const dayEvents = (eventsByDay.get(iso) || []).map(e => ({
                id: e.id,
                name: e.name,
                badgeClass: this.badgeClassFor(e)
            }));
            current.push({
                iso,
                day: cursor.getDate(),
                isToday: iso === todayIso,
                inMonth,
                cellClass: 'cal-cell' + (inMonth ? '' : ' cal-cell_dim') + (iso === todayIso ? ' cal-cell_today' : ''),
                events: dayEvents,
                hasEvents: dayEvents.length > 0
            });
            if (current.length === 7) {
                weeks.push({ key: iso, days: current });
                current = [];
            }
            cursor.setDate(cursor.getDate() + 1);
        }
        return weeks;
    }

    badgeClassFor(ev) {
        switch (ev.status) {
            case 'Approved':
                return 'slds-badge slds-theme_success';
            case 'Under Review':
                return 'slds-badge slds-theme_warning';
            case 'Cancelled':
                return 'slds-badge slds-theme_inverse';
            case 'Completed':
                return 'slds-badge slds-theme_info';
            default:
                return 'slds-badge';
        }
    }

    toIsoDate(d) {
        const y = d.getFullYear();
        const m = String(d.getMonth() + 1).padStart(2, '0');
        const day = String(d.getDate()).padStart(2, '0');
        return `${y}-${m}-${day}`;
    }

    handleEventClick(event) {
        const recordId = event.currentTarget.dataset.id;
        if (!recordId) return;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId,
                objectApiName: 'Event__c',
                actionName: 'view'
            }
        });
    }
}
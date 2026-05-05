import { LightningElement, track } from 'lwc';

export default class KpiStats extends LightningElement {

    @track avgApproval = 0;
    @track claimsToday = 0;
    @track aiValidation = 0;
    @track pendingClaims = 0;

    connectedCallback() {
        this.animate('avgApproval', 2.4);
        this.animate('claimsToday', 1243);
        this.animate('aiValidation', 78);
        this.animate('pendingClaims', 91);
    }

    animate(field, target) {
        let current = 0;
        const step = target / 25;

        const timer = setInterval(() => {
            current += step;
            if (current >= target) {
                this[field] = target;
                clearInterval(timer);
            } else {
                this[field] = Math.floor(current);
            }
        }, 40);
    }
}
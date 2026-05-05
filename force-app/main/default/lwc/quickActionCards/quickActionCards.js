import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';

export default class QuickActionCards extends NavigationMixin(LightningElement) {

    handleSubmitClaim() {
        console.log('Submit Claim clicked');
        // later: navigate to Flow / Claim creation page
    }

    handleViewClaims() {
        console.log('View Claims clicked');
        // later: navigate to Claims list view
    }

    handleUploadEvidence() {
        console.log('Upload Evidence clicked');
        // later: navigate to Upload component
    }

    handleAskAI() {
        console.log('Ask Agentforce clicked');
        // later: open Agentforce / Einstein / Chat panel
    }
}
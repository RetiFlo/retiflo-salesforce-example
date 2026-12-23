import { api } from "lwc";
import LightningModal from "lightning/modal";

/**
 * Asks which Salesforce client a RetiFlo client (one the firm added in the
 * RetiFlo app) should be linked to. Closes with the chosen CRM id, or with
 * nothing when cancelled.
 */
export default class RetifloLinkModal extends LightningModal {
  /** The RetiFlo client's name, for the heading. */
  @api clientName;
  /** The Salesforce clients that could be linked: { label, value } with value the CRM id, best match first. */
  @api candidates = [];

  chosen;

  get heading() {
    return `Link ${this.clientName || "RetiFlo client"} to a Salesforce client`;
  }

  get hasCandidates() {
    return this.candidates.length > 0;
  }

  get linkDisabled() {
    return !this.chosen;
  }

  handleChoice(event) {
    this.chosen = event.detail.value;
  }

  handleLink() {
    this.close(this.chosen);
  }

  handleCancel() {
    this.close();
  }
}

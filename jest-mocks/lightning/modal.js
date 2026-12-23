/**
 * Stand-in for lightning/modal in Jest, which has no stub of its own.
 * close(value) is observable as a "close" event whose detail is the value.
 */
import { LightningElement, api } from "lwc";

export default class LightningModal extends LightningElement {
  static open = jest.fn();
  @api size;
  @api label;
  @api description;
  @api disableClose;

  close(value) {
    this.dispatchEvent(new CustomEvent("close", { detail: value }));
  }
}

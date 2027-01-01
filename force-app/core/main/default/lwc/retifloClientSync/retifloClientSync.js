import { LightningElement } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getSources from "@salesforce/apex/RetiFloSyncController.getSources";
import getRows from "@salesforce/apex/RetiFloSyncController.getRows";
import testConnection from "@salesforce/apex/RetiFloSyncController.testConnection";
import createClient from "@salesforce/apex/RetiFloSyncController.createClient";
import refreshPage from "@salesforce/apex/RetiFloSyncController.refreshPage";
import finishRefresh from "@salesforce/apex/RetiFloSyncController.finishRefresh";
import refreshOne from "@salesforce/apex/RetiFloSyncController.refreshOne";
import sendInvitation from "@salesforce/apex/RetiFloSyncController.sendInvitation";
import withdraw from "@salesforce/apex/RetiFloSyncController.withdraw";
import link from "@salesforce/apex/RetiFloSyncController.link";
import LightningConfirm from "lightning/confirm";
import RetifloDiffModal from "c/retifloDiffModal";
import RetifloLinkModal from "c/retifloLinkModal";
import { filingLabel, statusLabel } from "c/retifloFormat";

const ALL_SOURCES = "All";

const MODES = [
  { label: "Held: record only, invite later", value: "created" },
  { label: "Hands-off: advisor works the plan", value: "hands_off" },
  { label: "Invite: email the client now", value: "invite" }
];

const COLUMNS = [
  { label: "Client", fieldName: "name" },
  {
    label: "Record",
    fieldName: "recordUrl",
    type: "url",
    initialWidth: 90,
    typeAttributes: { label: "Open", target: "_blank" }
  },
  { label: "Model", fieldName: "sourceLabel", initialWidth: 130 },
  { label: "Email", fieldName: "email" },
  { label: "State", fieldName: "state", initialWidth: 75 },
  { label: "Date of birth", fieldName: "dateOfBirth", type: "date-local", initialWidth: 125 },
  { label: "Partner", fieldName: "partnerName" },
  { label: "Filing status", fieldName: "filingLabel" },
  { label: "Advisor", fieldName: "advisorLabel", wrapText: true },
  { label: "RetiFlo status", fieldName: "statusLabel", initialWidth: 140 },
  { label: "Sync", fieldName: "syncLabel", initialWidth: 150 },
  {
    label: "Issues and last result",
    fieldName: "note",
    wrapText: true,
    cellAttributes: { class: { fieldName: "noteClass" } }
  }
];

// The longest wait RetiFlo may ask for that a batch sits through before giving up on a row.
const MAX_WAIT_SECONDS = 90;
// Codes after which trying the remaining rows is pointless.
const STOP_CODES = ["daily_create_limit_reached", "credential_invalid", "credential_missing", "firm_inactive", "scope_missing"];

function wait(milliseconds) {
  if (milliseconds <= 0) {
    return Promise.resolve();
  }
  return new Promise((resolve) => {
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    setTimeout(resolve, milliseconds);
  });
}

function newKey(externalId) {
  const random =
    window.crypto && window.crypto.randomUUID
      ? window.crypto.randomUUID()
      : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}-${Math.random().toString(36).slice(2)}`;
  return `sf-${externalId}-${random}`.slice(0, 128);
}

function errorText(error) {
  return error?.body?.message || error?.message || "Something went wrong.";
}

function describeOutcome(outcome, done = "Created") {
  if (outcome.success) {
    const parts = [];
    if (outcome.replay) {
      parts.push("Already created (replay)");
    } else {
      parts.push(outcome.result === "reopened" ? "Reopened" : done);
    }
    parts.push(`RetiFlo status: ${statusLabel(outcome.status)}`);
    (outcome.warnings || []).forEach((warning) => parts.push(`warning ${warning}`));
    return parts.join("; ");
  }
  const field = outcome.field ? ` (${outcome.field})` : "";
  return `${outcome.code}${field}: ${outcome.message}`;
}

// Statuses in which the person has not yet accepted, so a withdrawal is possible.
/**
 * In "all" mode every advisor of the firm can open every client, so a client's
 * advisor is the assignment on record, not the only advisor with access.
 */
function advisorAccessNote(advisorAccess) {
  if (advisorAccess === "all") {
    return " Advisor access: every advisor of the firm can open every client.";
  }
  if (advisorAccess === "assigned") {
    return " Advisor access: only the advisors assigned to a client can open it.";
  }
  return "";
}

const WITHDRAWABLE = ["created", "invited", "expired"];
// Statuses in which an invitation (or, for a hands-off client, an invitation to claim) can be sent.
const INVITABLE = ["created", "invited", "expired", "provisioned"];

export default class RetifloClientSync extends LightningElement {
  columns = [...COLUMNS, { type: "action", typeAttributes: { rowActions: this.rowActions.bind(this) } }];
  modeOptions = MODES;
  sourceOptions = [{ label: "All models", value: ALL_SOURCES }];
  sourceName = ALL_SOURCES;
  mode = "created";
  skipChecks = false;

  rows = [];
  selectedKeys = [];
  results = {};
  connection;
  loadError;

  busy = false;
  progressLabel = "";
  progressDone = 0;
  progressTotal = 0;

  connectedCallback() {
    this.loadSources();
    this.loadRows();
  }

  // ---------- derived state ----------

  get hasRows() {
    return this.rows.length > 0;
  }

  get showEmpty() {
    return !this.hasRows && !this.busy && !this.loadError;
  }

  get selectedRows() {
    return this.rows.filter((row) => this.selectedKeys.includes(row.key));
  }

  get creatableSelected() {
    return this.selectedRows.filter((row) => row.externalId && !row.inRetiFlo);
  }

  get createDisabled() {
    return this.busy || this.creatableSelected.length === 0;
  }

  get createLabel() {
    const count = this.creatableSelected.length;
    return count > 0 ? `Create ${count} in RetiFlo` : "Create in RetiFlo";
  }

  get progressPercent() {
    return this.progressTotal > 0 ? Math.round((this.progressDone / this.progressTotal) * 100) : 0;
  }

  get showProgressBar() {
    return this.busy && this.progressTotal > 0;
  }

  get summary() {
    const inRetiFlo = this.rows.filter((row) => row.inRetiFlo).length;
    const different = this.rows.filter((row) => row.syncState === "Differences").length;
    const flagged = this.rows.filter((row) => row.issues).length;
    return `${this.rows.length} listed, ${inRetiFlo} in RetiFlo, ${different} with differences, ${flagged} with issues`;
  }

  get connectionOk() {
    return this.connection && this.connection.success;
  }

  get connectionFailed() {
    return this.connection && !this.connection.success;
  }

  get connectionText() {
    const c = this.connection;
    if (!c) {
      return "";
    }
    if (!c.success) {
      return `Connection failed: ${c.code}: ${c.message}`;
    }
    return (
      `Connected to ${c.firmName} with key "${c.credentialName}" (${(c.scopes || []).join(", ") || "no scopes"}). ` +
      `Limits: ${c.requestsPerMinute} calls a minute, ${c.createsPerDay} creates a day.` +
      advisorAccessNote(c.advisorAccess)
    );
  }

  /**
   * RetiFlo returns this time only to the key that was rotated out, so its
   * presence means the key Salesforce holds is the one about to stop.
   */
  get rotationWarning() {
    const c = this.connection;
    if (!c || !c.success || !c.rotatesAt) {
      return "";
    }
    const when = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" }).format(new Date(c.rotatesAt));
    return (
      `The key Salesforce holds was rotated in RetiFlo and stops working on ${when}. ` +
      "Enter the new key in Setup before then."
    );
  }

  // ---------- loading ----------

  async loadSources() {
    try {
      const sources = await getSources();
      this.sourceOptions = [
        { label: "All models", value: ALL_SOURCES },
        ...sources.map((source) => ({ label: source.label, value: source.name }))
      ];
    } catch (error) {
      this.loadError = errorText(error);
    }
  }

  async loadRows() {
    try {
      const rows = await getRows({ sourceName: this.sourceName });
      this.rows = rows.map((row) => this.decorate(row));
      this.loadError = undefined;
    } catch (error) {
      this.rows = [];
      this.loadError = errorText(error);
    }
  }

  decorate(row) {
    const result = this.results[row.key];
    const sync = row.syncState
      ? row.syncState + (row.differenceCount ? ` (${row.differenceCount})` : "")
      : "";
    return {
      ...row,
      filingLabel: filingLabel(row.filingStatus),
      advisorLabel: row.advisorEmail ? row.advisorEmail + (row.advisorFromOwner ? " (record owner)" : "") : "",
      statusLabel: row.inRetiFlo ? statusLabel(row.retifloStatus) : "Not in RetiFlo",
      syncLabel: sync,
      note: result ? result.text : row.issues,
      noteClass: result ? (result.ok ? "slds-text-color_success" : "slds-text-color_error") : "slds-text-color_weak"
    };
  }

  // ---------- handlers ----------

  handleSourceChange(event) {
    this.sourceName = event.detail.value;
    this.selectedKeys = [];
    this.loadRows();
  }

  handleModeChange(event) {
    this.mode = event.detail.value;
  }

  handleSkipChecksChange(event) {
    this.skipChecks = event.target.checked;
  }

  handleSelection(event) {
    this.selectedKeys = event.detail.selectedRows.map((row) => row.key);
  }

  /** Reads the list again as Salesforce holds it now, and clears the results of earlier actions. */
  async handleReload() {
    this.start("Reading the list…", 0);
    this.results = {};
    try {
      await this.loadRows();
    } finally {
      this.finish();
    }
  }

  async handleTestConnection() {
    this.start("Testing the connection…", 0);
    try {
      await this.checkConnection();
    } finally {
      this.finish();
    }
  }

  async handleRefresh() {
    this.start("Reading clients from RetiFlo…", 0);
    this.results = {};
    try {
      let cursor = null;
      let startedAt = null;
      let total = 0;
      do {
        // Pages are read one at a time on purpose: each needs the cursor the one before returned.
        // eslint-disable-next-line no-await-in-loop
        const page = await refreshPage({ cursor, refreshStartedAt: startedAt });
        if (!page.success) {
          // Not finishing leaves every copy as it was: nothing is marked Gone on a partial read.
          this.toast("Refresh stopped", describeOutcome(page), "error");
          return;
        }
        total += page.count;
        startedAt = page.refreshStartedAt;
        cursor = page.nextCursor;
        this.progressLabel = `Reading clients from RetiFlo… ${total} so far`;
      } while (cursor);
      const finished = await finishRefresh({ refreshStartedAt: startedAt });
      if (!finished.success) {
        this.toast("Refresh incomplete", describeOutcome(finished), "error");
        return;
      }
      const gone = finished.count ? `; ${finished.count} no longer listed by RetiFlo` : "";
      this.toast("Refreshed from RetiFlo", `${total} clients read${gone}.`, "success");
    } catch (error) {
      this.toast("Refresh failed", errorText(error), "error");
    } finally {
      await this.loadRows();
      this.finish();
    }
  }

  async handleCreate() {
    const targets = this.creatableSelected;
    if (targets.length === 0) {
      return;
    }
    this.start(`Creating 0 of ${targets.length}…`, targets.length);
    // The last column shows the results of the latest action only; rows it did not touch show their current issues.
    this.results = {};
    let created = 0;
    let failed = 0;
    let stoppedBy;
    try {
      // A failed connection test stops the batch before any create is spent.
      if (!(await this.checkConnection())) {
        return;
      }
      const perMinute = this.connection.requestsPerMinute;
      const gap = perMinute > 0 ? Math.ceil(60000 / perMinute) : 0;
      for (const row of targets) {
        // One create at a time, paced to the key's per-minute limit.
        // eslint-disable-next-line no-await-in-loop
        const outcome = await this.createOne(row);
        this.results = { ...this.results, [row.key]: { ok: outcome.success, text: describeOutcome(outcome) } };
        if (outcome.success) {
          created += 1;
        } else {
          failed += 1;
        }
        this.progressDone += 1;
        this.progressLabel = `Creating ${this.progressDone} of ${targets.length}…`;
        if (!outcome.success && STOP_CODES.includes(outcome.code)) {
          stoppedBy = outcome.code;
          break;
        }
        if (this.progressDone < targets.length) {
          // eslint-disable-next-line no-await-in-loop
          await wait(gap);
        }
      }
      const skipped = targets.length - created - failed;
      const text =
        `${created} created, ${failed} not created` + (stoppedBy ? `, ${skipped} not tried (stopped by ${stoppedBy})` : "") + ".";
      this.toast("Create in RetiFlo", text, failed === 0 ? "success" : "warning");
    } catch (error) {
      this.toast("Create failed", errorText(error), "error");
    } finally {
      this.selectedKeys = [];
      await this.loadRows();
      this.finish();
    }
  }

  // ---------- row actions ----------

  /** Offers each row only what RetiFlo would accept for a client in its state. */
  rowActions(row, done) {
    const actions = [];
    if (row.externalId && row.inRetiFlo) {
      actions.push({ label: "Compare and apply…", name: "compare" });
      actions.push({ label: "Read again from RetiFlo", name: "refresh" });
      if (INVITABLE.includes(row.retifloStatus)) {
        // "Again" only when one was sent: a hands-off client may never have been invited.
        actions.push({ label: row.invitationSentAt ? "Send invitation again…" : "Send invitation…", name: "invite" });
      }
      if (WITHDRAWABLE.includes(row.retifloStatus)) {
        actions.push({ label: "Withdraw…", name: "withdraw" });
      }
    } else if (row.inRetiFlo) {
      actions.push({ label: "Link to a Salesforce client…", name: "link" });
    }
    if (actions.length === 0) {
      actions.push({ label: "Not in RetiFlo yet: select the row and use Create", name: "none", disabled: true });
    }
    done(actions);
  }

  async handleRowAction(event) {
    const row = event.detail.row;
    if (this.busy) {
      // A batch or another row's action is still running.
      return;
    }
    switch (event.detail.action.name) {
      case "compare":
        await this.compare(row);
        break;
      case "refresh":
        await this.runOnRow(row, "Reading from RetiFlo…", () => refreshOne({ externalId: row.externalId }), "Read");
        break;
      case "invite":
        await this.invite(row);
        break;
      case "withdraw":
        await this.withdrawRow(row);
        break;
      case "link":
        await this.linkRow(row);
        break;
      default:
    }
  }

  async compare(row) {
    const result = await RetifloDiffModal.open({
      size: "medium",
      description: "Compare this client's details in Salesforce and RetiFlo and choose which to keep",
      externalId: row.externalId,
      clientName: row.name,
      status: row.retifloStatus,
      syncState: row.syncState,
      identityEditable: row.identityEditable
    });
    // The dialog reads the client from RetiFlo when it opens, so the list is reloaded either way.
    this.results = result && result.changed ? { [row.key]: { ok: true, text: "Choices applied" } } : {};
    await this.loadRows();
  }

  async invite(row) {
    const confirmed = await LightningConfirm.open({
      label: "Send invitation",
      message: `RetiFlo will email an invitation to ${row.email || row.name}. Any earlier invitation link stops working.`,
      theme: "warning"
    });
    if (confirmed) {
      await this.runOnRow(row, "Sending the invitation…", () => sendInvitation({ externalId: row.externalId }), "Invitation sent");
    }
  }

  async withdrawRow(row) {
    const confirmed = await LightningConfirm.open({
      label: "Withdraw from RetiFlo",
      message: `${row.name} will be removed from RetiFlo and any invitation cancelled. The Salesforce record is not changed.`,
      theme: "warning"
    });
    if (confirmed) {
      await this.runOnRow(row, "Withdrawing…", () => withdraw({ externalId: row.externalId }), "Withdrawn");
    }
  }

  async linkRow(row) {
    const email = (row.email || "").toLowerCase();
    const candidates = this.rows
      .filter((candidate) => candidate.externalId && !candidate.inRetiFlo)
      .map((candidate) => {
        const matches = email && (candidate.email || "").toLowerCase() === email;
        return {
          matches,
          value: candidate.externalId,
          label: `${candidate.name}${candidate.email ? ` (${candidate.email})` : ""}${matches ? ": same email" : ""}`
        };
      })
      .sort((a, b) => Number(b.matches) - Number(a.matches))
      .map(({ label, value }) => ({ label, value }));
    const externalId = await RetifloLinkModal.open({
      size: "small",
      description: "Choose the Salesforce client this RetiFlo client is",
      clientName: row.name,
      candidates
    });
    if (externalId) {
      await this.runOnRow(row, "Linking…", () => link({ clientId: row.clientId, externalId }), "Linked", externalId);
    }
  }

  /** Runs one call for one row, notes its result against the row, and reloads the list. */
  async runOnRow(row, label, call, done, resultKey) {
    this.start(label, 0);
    try {
      const outcome = await call();
      const text = describeOutcome(outcome, done);
      this.results = { [resultKey || row.key]: { ok: outcome.success, text } };
      this.toast(outcome.success ? done : "RetiFlo refused", `${row.name}: ${text}`, outcome.success ? "success" : "error");
    } catch (error) {
      this.toast("Something went wrong", errorText(error), "error");
    } finally {
      await this.loadRows();
      this.finish();
    }
  }

  // ---------- helpers ----------

  /** Creates one client, sitting through one rate-limit wait or one lost connection with the same key. */
  async createOne(row) {
    const request = {
      externalId: row.externalId,
      mode: this.mode,
      idempotencyKey: newKey(row.externalId),
      skipChecks: this.skipChecks
    };
    let outcome = await createClient(request);
    const waitSeconds = outcome.retryAfterSeconds || 0;
    const rateLimited = outcome.code === "rate_limited" && waitSeconds <= MAX_WAIT_SECONDS;
    if (!outcome.success && (rateLimited || outcome.code === "transport_error")) {
      this.progressLabel = rateLimited
        ? `RetiFlo asked to wait ${waitSeconds} seconds…`
        : "RetiFlo could not be reached; trying once more…";
      await wait(rateLimited ? waitSeconds * 1000 : 2000);
      // The same key: if the first attempt did reach RetiFlo, this returns its result instead of a second client.
      outcome = await createClient(request);
    }
    return outcome;
  }

  async checkConnection() {
    try {
      this.connection = await testConnection();
    } catch (error) {
      this.connection = { success: false, code: "unexpected_error", message: errorText(error) };
    }
    if (!this.connection.success) {
      this.toast("RetiFlo connection failed", `${this.connection.code}: ${this.connection.message}`, "error");
    }
    return this.connection.success;
  }

  start(label, total) {
    this.busy = true;
    this.progressLabel = label;
    this.progressDone = 0;
    this.progressTotal = total;
  }

  finish() {
    this.busy = false;
    this.progressLabel = "";
    this.progressTotal = 0;
  }

  toast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant, mode: variant === "success" ? "dismissible" : "sticky" }));
  }
}

import { api } from "lwc";
import LightningModal from "lightning/modal";
import refreshOne from "@salesforce/apex/RetiFloSyncController.refreshOne";
import getDifferences from "@salesforce/apex/RetiFloSyncController.getDifferences";
import pushToRetiFlo from "@salesforce/apex/RetiFloSyncController.pushToRetiFlo";
import pullToSalesforce from "@salesforce/apex/RetiFloSyncController.pullToSalesforce";
import { statusLabel, valueLabel } from "c/retifloFormat";

const KEEP = "keep";
const USE_SALESFORCE = "salesforce";
const USE_RETIFLO = "retiflo";

const EMAIL = "primary.email";
const ADVISOR = "advisorEmail";

// Adds who the partner is to a "Yes", so a person sees what a choice would create or remove.
function withDetail(shown, detail) {
  return detail ? `${shown}: ${detail}` : shown;
}

// RetiFlo takes the primary person whole and the partner whole in a change, so a
// choice is made per group, not per field. "identity" groups can be sent to
// RetiFlo only until the person accepts or claims; the advisor can change later too.
const GROUPS = [
  {
    key: "primary",
    label: "Primary person",
    identity: true,
    fields: ["primary.firstName", "primary.lastName", EMAIL, "primary.dateOfBirth", "primary.state"]
  },
  {
    key: "partner",
    label: "Partner",
    identity: true,
    fields: ["hasPartner", "partner.firstName", "partner.lastName", "partner.dateOfBirth"]
  },
  { key: "filing", label: "Filing status", identity: true, fields: ["filingStatus"] },
  { key: "advisor", label: "Advisor", identity: false, fields: [ADVISOR] }
];

// Statuses in which RetiFlo still lets the CRM change a client's identity.
const STATUSES_IDENTITY_EDITABLE = ["created", "invited", "expired", "provisioned"];
// Statuses with an open invitation or claim link that a change of email voids.
const STATUSES_WITH_OPEN_LINK = ["invited", "provisioned"];
// The sync state of a client whose details RetiFlo no longer returns.
const NOT_COMPARABLE = "Not comparable";

function errorText(error) {
  return error?.body?.message || error?.message || "Something went wrong.";
}

function describeFailure(outcome) {
  const field = outcome.field ? ` (${outcome.field})` : "";
  return `${outcome.code}${field}: ${outcome.message}`;
}

export default class RetifloDiffModal extends LightningModal {
  /** The CRM id of the client. */
  @api externalId;
  /** The client's name, for the heading. */
  @api clientName;
  /** The client's status in RetiFlo when the dialog opened. */
  @api status;
  /** True while RetiFlo still lets the CRM change the client's identity. */
  @api identityEditable;
  /** The client's sync state when the dialog opened. */
  @api syncState;

  loading = true;
  applying = false;
  notice;
  failures = [];
  groups = [];
  choices = {};
  changed = false;
  /** The status RetiFlo returned when the dialog read the client; undefined when that read failed. */
  currentStatus;
  /** The sync state after the dialog read the client; undefined when that read failed. */
  currentSyncState;
  /** True when the comparison itself could not be loaded, so nothing is known about the two sides. */
  loadFailed = false;

  connectedCallback() {
    this.load(true);
  }

  // ---------- derived state ----------

  get heading() {
    return `Compare ${this.clientName || "client"}`;
  }

  get hasGroups() {
    return this.groups.length > 0;
  }

  /** True when there is nothing to compare, which is not the same as the two sides agreeing. */
  get showNotComparable() {
    return !this.loading && !this.loadFailed && (this.currentSyncState || this.syncState) === NOT_COMPARABLE;
  }

  get notComparableText() {
    const status = this.currentStatus || this.status;
    return (
      "RetiFlo no longer returns this client's details" +
      (status ? ` (RetiFlo status: ${statusLabel(status)})` : "") +
      ", so there is nothing to compare."
    );
  }

  get showInSync() {
    return !this.loading && !this.loadFailed && !this.showNotComparable && !this.hasGroups;
  }

  get hasFailures() {
    return this.failures.length > 0;
  }

  /** Decided on what RetiFlo says now when it could be read, else on what the list knew. */
  get canChangeIdentity() {
    return this.currentStatus ? STATUSES_IDENTITY_EDITABLE.includes(this.currentStatus) : Boolean(this.identityEditable);
  }

  get applyDisabled() {
    return this.loading || this.applying || !this.groups.some((group) => group.choice !== KEEP);
  }

  // ---------- loading ----------

  /** Reads the client from RetiFlo first (when asked), so the comparison is against what RetiFlo holds now. */
  async load(refreshFirst) {
    this.loading = true;
    try {
      if (refreshFirst) {
        const refreshed = await refreshOne({ externalId: this.externalId });
        if (refreshed.success) {
          this.currentStatus = refreshed.status;
          this.currentSyncState = refreshed.syncState;
        } else {
          this.notice = `Could not read the client from RetiFlo (${describeFailure(refreshed)}). Showing the last copy read.`;
        }
      }
      const differences = await getDifferences({ externalId: this.externalId });
      this.groups = this.buildGroups(differences);
      this.loadFailed = false;
    } catch (error) {
      this.notice = `The comparison could not be loaded: ${errorText(error)}`;
      this.loadFailed = true;
      this.groups = [];
    } finally {
      this.loading = false;
    }
  }

  buildGroups(differences) {
    return GROUPS.map((group) => {
      const rows = differences
        .filter((difference) => group.fields.includes(difference.field))
        .map((difference) => ({
          ...difference,
          salesforceShown: withDetail(valueLabel(difference.field, difference.salesforceValue), difference.salesforceDetail),
          retifloShown: withDetail(valueLabel(difference.field, difference.retifloValue), difference.retifloDetail)
        }));
      if (rows.length === 0) {
        return null;
      }
      const choice = this.choices[group.key] || KEEP;
      const canPush = this.canPush(group, rows);
      const options = [{ label: "Leave as they are", value: KEEP }];
      if (canPush.allowed) {
        options.push({ label: "Salesforce is right: send to RetiFlo", value: USE_SALESFORCE });
      }
      options.push({ label: "RetiFlo is right: write to Salesforce", value: USE_RETIFLO });
      return {
        key: group.key,
        label: group.label,
        rows,
        options,
        choice: options.some((option) => option.value === choice) ? choice : KEEP,
        pushNote: canPush.allowed ? undefined : canPush.reason,
        warning: this.warningFor(group, rows, choice)
      };
    }).filter((group) => group !== null);
  }

  canPush(group, rows) {
    if (group.identity && !this.canChangeIdentity) {
      return {
        allowed: false,
        reason: "RetiFlo cannot be changed here: the client has accepted, so these details are theirs."
      };
    }
    if (group.key === "advisor" && !rows[0].salesforceValue) {
      return { allowed: false, reason: "Salesforce has no advisor email to send." };
    }
    return { allowed: true };
  }

  warningFor(group, rows, choice) {
    const emailDiffers = rows.some((row) => row.field === EMAIL);
    if (group.key === "primary" && choice === USE_SALESFORCE && emailDiffers && STATUSES_WITH_OPEN_LINK.includes(this.currentStatus || this.status)) {
      return "Changing the email cancels the open invitation link. Send the invitation again afterwards.";
    }
    if (group.key === "primary" && choice === USE_SALESFORCE) {
      return "RetiFlo takes the primary person whole: all five details are sent as Salesforce holds them.";
    }
    if (group.key === "partner" && choice === USE_SALESFORCE) {
      return "RetiFlo takes the partner whole: the partner is sent as Salesforce holds them.";
    }
    return undefined;
  }

  // ---------- handlers ----------

  handleChoice(event) {
    const key = event.target.dataset.group;
    this.choices = { ...this.choices, [key]: event.detail.value };
    this.groups = this.groups.map((group) => {
      if (group.key !== key) {
        return group;
      }
      const definition = GROUPS.find((candidate) => candidate.key === key);
      return { ...group, choice: event.detail.value, warning: this.warningFor(definition, group.rows, event.detail.value) };
    });
  }

  async handleApply() {
    const toRetiFlo = [];
    const toSalesforce = [];
    this.groups.forEach((group) => {
      const fields = group.rows.map((row) => row.field);
      if (group.choice === USE_SALESFORCE) {
        toRetiFlo.push(...fields);
      } else if (group.choice === USE_RETIFLO) {
        toSalesforce.push(...fields);
      }
    });
    if (toRetiFlo.length === 0 && toSalesforce.length === 0) {
      return;
    }
    this.applying = true;
    this.failures = [];
    try {
      // Two separate calls: the first calls RetiFlo, the second only writes to Salesforce.
      if (toRetiFlo.length > 0) {
        const pushed = await pushToRetiFlo({ externalId: this.externalId, fields: toRetiFlo });
        this.note(pushed, "Sending to RetiFlo failed");
      }
      if (toSalesforce.length > 0) {
        const pulled = await pullToSalesforce({ externalId: this.externalId, fields: toSalesforce });
        this.note(pulled, "Writing to Salesforce failed");
      }
    } catch (error) {
      this.failures = [...this.failures, errorText(error)];
    } finally {
      this.applying = false;
    }
    if (this.failures.length === 0) {
      this.close({ changed: true });
      return;
    }
    // Something was refused: stay open, show why, and show what still differs.
    this.choices = {};
    await this.load(false);
  }

  note(outcome, prefix) {
    if (outcome.success) {
      this.changed = true;
    } else {
      this.failures = [...this.failures, `${prefix}: ${describeFailure(outcome)}`];
    }
  }

  handleCancel() {
    this.close({ changed: this.changed });
  }
}

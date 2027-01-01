import { createElement } from "lwc";
import RetifloDiffModal from "c/retifloDiffModal";
import refreshOne from "@salesforce/apex/RetiFloSyncController.refreshOne";
import getDifferences from "@salesforce/apex/RetiFloSyncController.getDifferences";
import pushToRetiFlo from "@salesforce/apex/RetiFloSyncController.pushToRetiFlo";
import pullToSalesforce from "@salesforce/apex/RetiFloSyncController.pullToSalesforce";

jest.mock("@salesforce/apex/RetiFloSyncController.refreshOne", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.getDifferences", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.pushToRetiFlo", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.pullToSalesforce", () => ({ default: jest.fn() }), { virtual: true });

const FIRST_NAME = { field: "primary.firstName", label: "First name", salesforceValue: "Chris", retifloValue: "Christopher" };
const EMAIL = { field: "primary.email", label: "Email", salesforceValue: "new@example.com", retifloValue: "old@example.com" };
const FILING = { field: "filingStatus", label: "Filing status", salesforceValue: "single", retifloValue: "head_of_household" };
const ADVISOR_BLANK = { field: "advisorEmail", label: "Advisor email", salesforceValue: "", retifloValue: "jay@smithassoc.example" };

async function flush() {
  for (let i = 0; i < 12; i++) {
    // eslint-disable-next-line no-await-in-loop
    await Promise.resolve();
  }
}

async function open(props = {}) {
  const element = createElement("c-retiflo-diff-modal", { is: RetifloDiffModal });
  Object.assign(element, { externalId: "003A", clientName: "Chris Andrews", status: "invited", identityEditable: true }, props);
  element.closed = [];
  element.addEventListener("close", (event) => element.closed.push(event.detail));
  document.body.appendChild(element);
  await flush();
  return element;
}

const find = (element, id) => element.shadowRoot.querySelector(`[data-id="${id}"]`);
const radio = (element, group) => element.shadowRoot.querySelector(`lightning-radio-group[data-group="${group}"]`);
const optionValues = (element, group) => radio(element, group).options.map((option) => option.value);

async function choose(element, group, value) {
  radio(element, group).dispatchEvent(new CustomEvent("change", { detail: { value } }));
  await flush();
}

describe("c-retiflo-diff-modal", () => {
  beforeEach(() => {
    refreshOne.mockResolvedValue({ success: true, status: "invited" });
    getDifferences.mockResolvedValue([FIRST_NAME, EMAIL, FILING, ADVISOR_BLANK]);
  });

  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("reads the client from RetiFlo, then shows the differences grouped by what RetiFlo takes whole", async () => {
    const element = await open();

    expect(refreshOne).toHaveBeenCalledWith({ externalId: "003A" });
    expect(getDifferences).toHaveBeenCalledWith({ externalId: "003A" });
    const sections = [...element.shadowRoot.querySelectorAll("section")].map((section) => section.dataset.groupSection);
    expect(sections).toEqual(["primary", "filing", "advisor"]);
    const rows = [...element.shadowRoot.querySelectorAll("tr[data-field]")].map((row) => row.dataset.field);
    expect(rows).toEqual(["primary.firstName", "primary.email", "filingStatus", "advisorEmail"]);
    expect(element.shadowRoot.querySelector('tr[data-field="advisorEmail"] td').textContent).toBe("(blank)");
    expect(find(element, "apply").disabled).toBe(true);
  });

  it("says so when nothing differs", async () => {
    getDifferences.mockResolvedValue([]);
    const element = await open();

    expect(find(element, "in-sync")).not.toBeNull();
    expect(element.shadowRoot.querySelectorAll("section")).toHaveLength(0);
  });

  it("says there is nothing to compare, not that the two agree, when RetiFlo no longer returns the details", async () => {
    refreshOne.mockResolvedValue({ success: true, status: "ended", syncState: "Not comparable" });
    getDifferences.mockResolvedValue([]);
    const element = await open({ status: "active", syncState: "In sync" });

    expect(find(element, "in-sync")).toBeNull();
    expect(find(element, "not-comparable").textContent).toBe(
      "RetiFlo no longer returns this client's details (RetiFlo status: Ended), so there is nothing to compare."
    );
  });

  it("does not claim the two agree when the comparison cannot be loaded", async () => {
    getDifferences.mockRejectedValue({ body: { message: "No access" } });
    const element = await open();

    expect(find(element, "in-sync")).toBeNull();
    expect(find(element, "not-comparable")).toBeNull();
    expect(find(element, "notice").textContent).toBe("The comparison could not be loaded: No access");
  });

  it("shows filing statuses and yes or no in words", async () => {
    getDifferences.mockResolvedValue([
      { field: "hasPartner", label: "Has a partner", salesforceValue: "true", retifloValue: "false", salesforceDetail: "Layne Andrews, born 1970-02-03" },
      FILING
    ]);
    const element = await open();

    const cells = (field) => [...element.shadowRoot.querySelectorAll(`tr[data-field="${field}"] td`)].map((cell) => cell.textContent);
    expect(cells("hasPartner")).toEqual(["Yes: Layne Andrews, born 1970-02-03", "No"]);
    expect(cells("filingStatus")).toEqual(["Single", "Head of household"]);
  });

  it("offers both directions while RetiFlo can still be changed, except a blank advisor", async () => {
    const element = await open();

    expect(optionValues(element, "primary")).toEqual(["keep", "salesforce", "retiflo"]);
    expect(optionValues(element, "filing")).toEqual(["keep", "salesforce", "retiflo"]);
    expect(optionValues(element, "advisor")).toEqual(["keep", "retiflo"]);
  });

  it("offers only RetiFlo's values once the client has accepted", async () => {
    refreshOne.mockResolvedValue({ success: true, status: "active" });
    const element = await open({ identityEditable: true });

    expect(optionValues(element, "primary")).toEqual(["keep", "retiflo"]);
    expect(optionValues(element, "filing")).toEqual(["keep", "retiflo"]);
    expect(find(element, "push-note").textContent).toContain("the client has accepted");
  });

  it("falls back on what the list knew when RetiFlo cannot be read", async () => {
    refreshOne.mockResolvedValue({ success: false, code: "transport_error", message: "Read timed out" });
    const element = await open({ identityEditable: false });

    expect(find(element, "notice").textContent).toContain("transport_error: Read timed out");
    expect(optionValues(element, "primary")).toEqual(["keep", "retiflo"]);
  });

  it("warns that sending a new email cancels the open invitation", async () => {
    const element = await open();

    await choose(element, "primary", "salesforce");

    expect(find(element, "warning").textContent).toContain("cancels the open invitation link");
    expect(find(element, "apply").disabled).toBe(false);
  });

  it("sends chosen groups to RetiFlo and writes the others to Salesforce, then closes", async () => {
    pushToRetiFlo.mockResolvedValue({ success: true });
    pullToSalesforce.mockResolvedValue({ success: true });
    const element = await open();
    await choose(element, "primary", "salesforce");
    await choose(element, "advisor", "retiflo");

    find(element, "apply").click();
    await flush();

    expect(pushToRetiFlo).toHaveBeenCalledWith({ externalId: "003A", fields: ["primary.firstName", "primary.email"] });
    expect(pullToSalesforce).toHaveBeenCalledWith({ externalId: "003A", fields: ["advisorEmail"] });
    expect(element.closed).toEqual([{ changed: true }]);
  });

  it("makes no call for a group left as it is", async () => {
    pullToSalesforce.mockResolvedValue({ success: true });
    const element = await open();
    await choose(element, "filing", "retiflo");

    find(element, "apply").click();
    await flush();

    expect(pushToRetiFlo).not.toHaveBeenCalled();
    expect(pullToSalesforce).toHaveBeenCalledWith({ externalId: "003A", fields: ["filingStatus"] });
  });

  it("stays open and shows the refusal when RetiFlo refuses, still writing what it can to Salesforce", async () => {
    pushToRetiFlo.mockResolvedValue({ success: false, code: "client_owns_their_data", message: "The person has accepted." });
    pullToSalesforce.mockResolvedValue({ success: true });
    const element = await open();
    await choose(element, "primary", "salesforce");
    await choose(element, "filing", "retiflo");
    getDifferences.mockResolvedValue([FIRST_NAME, EMAIL]);

    find(element, "apply").click();
    await flush();
    await flush();

    expect(pullToSalesforce).toHaveBeenCalledTimes(1);
    expect(element.closed).toEqual([]);
    expect(find(element, "failures").textContent).toBe("Sending to RetiFlo failed: client_owns_their_data: The person has accepted.");
    expect(refreshOne).toHaveBeenCalledTimes(1);
    const sections = [...element.shadowRoot.querySelectorAll("section")].map((section) => section.dataset.groupSection);
    expect(sections).toEqual(["primary"]);

    find(element, "cancel").click();
    expect(element.closed).toEqual([{ changed: true }]);
  });

  it("reports nothing changed when closed without applying", async () => {
    const element = await open();

    find(element, "cancel").click();

    expect(element.closed).toEqual([{ changed: false }]);
  });
});

import { createElement } from "lwc";
import RetifloClientSync from "c/retifloClientSync";
import getSources from "@salesforce/apex/RetiFloSyncController.getSources";
import getRows from "@salesforce/apex/RetiFloSyncController.getRows";
import testConnection from "@salesforce/apex/RetiFloSyncController.testConnection";
import createClient from "@salesforce/apex/RetiFloSyncController.createClient";
import refreshPage from "@salesforce/apex/RetiFloSyncController.refreshPage";
import finishRefresh from "@salesforce/apex/RetiFloSyncController.finishRefresh";

jest.mock("@salesforce/apex/RetiFloSyncController.getSources", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.getRows", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.testConnection", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.createClient", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.refreshPage", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.finishRefresh", () => ({ default: jest.fn() }), { virtual: true });

const ROWS = [
  {
    key: "003A",
    externalId: "003A",
    name: "Dana Ortiz",
    sourceLabel: "Contacts",
    filingStatus: "single",
    advisorEmail: "ruby@example.com",
    advisorFromOwner: true,
    issues: "",
    inRetiFlo: false
  },
  {
    key: "003B",
    externalId: "003B",
    name: "Marcus Bell",
    advisorEmail: "john@example.com",
    sourceLabel: "Contacts",
    filingStatus: "married_filing_jointly",
    issues: "",
    inRetiFlo: true,
    retifloStatus: "invited",
    syncState: "Differences",
    differenceCount: 2
  },
  { key: "003C", externalId: "003C", name: "Nodob Missing", sourceLabel: "Contacts", issues: "The primary person needs a date of birth.", inRetiFlo: false },
  { key: "rf:abc", clientId: "abc", name: "App Client", inRetiFlo: true, retifloStatus: "active", syncState: "RetiFlo only" }
];

// No per-minute limit reported, so the batch does not pause between creates.
const CONNECTION = { success: true, firmName: "Smith Associates", credentialName: "Salesforce", scopes: ["clients:read", "clients:write"], requestsPerMinute: 0, createsPerDay: 500 };

async function flush() {
  for (let i = 0; i < 12; i++) {
    // eslint-disable-next-line no-await-in-loop
    await Promise.resolve();
  }
}

async function mount() {
  const element = createElement("c-retiflo-client-sync", { is: RetifloClientSync });
  document.body.appendChild(element);
  await flush();
  return element;
}

const find = (element, id) => element.shadowRoot.querySelector(`[data-id="${id}"]`);
const table = (element) => element.shadowRoot.querySelector("lightning-datatable");

async function select(element, keys) {
  const selectedRows = table(element).data.filter((row) => keys.includes(row.key));
  table(element).dispatchEvent(new CustomEvent("rowselection", { detail: { selectedRows } }));
  await flush();
}

describe("c-retiflo-client-sync", () => {
  let toasts;

  beforeEach(() => {
    getSources.mockResolvedValue([{ name: "Contact", label: "Contacts" }]);
    getRows.mockResolvedValue(ROWS);
    testConnection.mockResolvedValue(CONNECTION);
    toasts = [];
  });

  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  async function mountWithToasts() {
    const element = await mount();
    element.addEventListener("lightning__showtoast", (event) => toasts.push(event.detail));
    return element;
  }

  it("lists the clients with readable status, sync and issue text", async () => {
    const element = await mount();

    expect(getRows).toHaveBeenCalledWith({ sourceName: "All" });
    const data = table(element).data;
    expect(data).toHaveLength(4);
    expect(data[0].statusLabel).toBe("Not in RetiFlo");
    expect(data[1].statusLabel).toBe("Invited");
    expect(data[1].syncLabel).toBe("Differences (2)");
    expect(data[1].filingLabel).toBe("Married filing jointly");
    expect(data[0].advisorLabel).toBe("ruby@example.com (record owner)");
    expect(data[1].advisorLabel).toBe("john@example.com");
    expect(data[2].advisorLabel).toBe("");
    expect(data[2].note).toBe("The primary person needs a date of birth.");
    expect(find(element, "summary").textContent).toBe("4 listed, 2 in RetiFlo, 1 with differences, 1 with issues");
    expect(find(element, "source").options.map((option) => option.value)).toEqual(["All", "Contact"]);
  });

  it("shows an empty state when there are no clients", async () => {
    getRows.mockResolvedValue([]);
    const element = await mount();

    expect(table(element)).toBeNull();
    expect(find(element, "empty")).not.toBeNull();
  });

  it("shows the error when the list cannot be loaded", async () => {
    getRows.mockRejectedValue({ body: { message: "There is no active client source named \"Nope\"." } });
    const element = await mount();

    expect(find(element, "load-error").textContent).toContain("Nope");
    expect(find(element, "empty")).toBeNull();
  });

  it("reloads the list for the chosen client model", async () => {
    const element = await mount();

    find(element, "source").dispatchEvent(new CustomEvent("change", { detail: { value: "Contact" } }));
    await flush();

    expect(getRows).toHaveBeenLastCalledWith({ sourceName: "Contact" });
  });

  it("shows the firm and limits after a connection test", async () => {
    const element = await mount();

    find(element, "test-connection").click();
    await flush();

    expect(find(element, "connection").textContent).toContain("Connected to Smith Associates");
    expect(find(element, "connection").textContent).toContain("500 creates a day");
    expect(find(element, "connection").textContent).not.toContain("Advisor access");
    expect(find(element, "rotation-warning")).toBeNull();
  });

  it("warns when the key Salesforce holds was rotated and is about to stop", async () => {
    testConnection.mockResolvedValue({
      success: true,
      firmName: "Smith Associates",
      credentialName: "Salesforce",
      scopes: ["clients:read", "clients:write"],
      requestsPerMinute: 60,
      createsPerDay: 500,
      advisorAccess: "all",
      rotatesAt: "2026-12-31T15:00:00.000Z"
    });
    const element = await mount();

    find(element, "test-connection").click();
    await flush();

    expect(find(element, "connection").textContent).toContain("every advisor of the firm can open every client");
    const warning = find(element, "rotation-warning").textContent;
    expect(warning).toContain("The key Salesforce holds was rotated in RetiFlo and stops working on ");
    expect(warning).toContain("2026");
    expect(warning).toContain("Enter the new key in Setup");
  });

  it("shows the refusal when the connection test fails", async () => {
    testConnection.mockResolvedValue({ success: false, code: "credential_invalid", message: "Unknown credential." });
    const element = await mountWithToasts();

    find(element, "test-connection").click();
    await flush();

    expect(find(element, "connection").textContent).toBe("Connection failed: credential_invalid: Unknown credential.");
    expect(toasts[0].variant).toBe("error");
  });

  it("keeps Create disabled until a client not yet in RetiFlo is selected", async () => {
    const element = await mount();
    expect(find(element, "create").disabled).toBe(true);

    await select(element, ["003B", "rf:abc"]);
    expect(find(element, "create").disabled).toBe(true);

    await select(element, ["003A", "003B"]);
    expect(find(element, "create").disabled).toBe(false);
    expect(find(element, "create").label).toBe("Create 1 in RetiFlo");
  });

  it("creates only the selected clients that are not in RetiFlo, each with its own key", async () => {
    createClient
      .mockResolvedValueOnce({ success: true, status: "created", result: "created", warnings: [] })
      .mockResolvedValueOnce({ success: false, code: "salesforce_client_incomplete", message: "The primary person needs a date of birth." });
    const element = await mountWithToasts();
    await select(element, ["003A", "003B", "003C", "rf:abc"]);

    find(element, "mode").dispatchEvent(new CustomEvent("change", { detail: { value: "hands_off" } }));
    find(element, "create").click();
    await flush();
    await flush();

    expect(testConnection).toHaveBeenCalledTimes(1);
    expect(createClient).toHaveBeenCalledTimes(2);
    const [first, second] = createClient.mock.calls.map((call) => call[0]);
    expect(first).toMatchObject({ externalId: "003A", mode: "hands_off", skipChecks: false });
    expect(second).toMatchObject({ externalId: "003C", mode: "hands_off", skipChecks: false });
    expect(first.idempotencyKey).toMatch(/^sf-003A-/);
    expect(first.idempotencyKey).not.toBe(second.idempotencyKey);
    expect(first.idempotencyKey.length).toBeGreaterThanOrEqual(8);
    expect(first.idempotencyKey.length).toBeLessThanOrEqual(128);

    const data = table(element).data;
    expect(data[0].note).toBe("Created; RetiFlo status: Created (held)");
    expect(data[2].note).toBe("salesforce_client_incomplete: The primary person needs a date of birth.");
    expect(toasts[toasts.length - 1].message).toBe("1 created, 1 not created.");
    expect(toasts[toasts.length - 1].variant).toBe("warning");
    expect(getRows).toHaveBeenCalledTimes(2);
  });

  it("sends incomplete clients when asked to let RetiFlo validate", async () => {
    createClient.mockResolvedValue({ success: false, code: "field_required", field: "/primary/dateOfBirth", message: "dateOfBirth is required." });
    const element = await mount();
    await select(element, ["003C"]);

    const checkbox = find(element, "skip-checks");
    checkbox.checked = true;
    checkbox.dispatchEvent(new CustomEvent("change"));
    find(element, "create").click();
    await flush();
    await flush();

    expect(createClient.mock.calls[0][0].skipChecks).toBe(true);
    expect(table(element).data[2].note).toBe("field_required (/primary/dateOfBirth): dateOfBirth is required.");
  });

  it("spends no create when the connection test fails first", async () => {
    testConnection.mockResolvedValue({ success: false, code: "firm_inactive", message: "No subscription in force." });
    const element = await mountWithToasts();
    await select(element, ["003A"]);

    find(element, "create").click();
    await flush();
    await flush();

    expect(createClient).not.toHaveBeenCalled();
    expect(toasts[0].title).toBe("RetiFlo connection failed");
  });

  it("stops the batch when the daily create limit is reached", async () => {
    createClient.mockResolvedValue({ success: false, code: "daily_create_limit_reached", message: "Tomorrow.", retryAfterSeconds: 3600 });
    const element = await mountWithToasts();
    await select(element, ["003A", "003C"]);

    find(element, "create").click();
    await flush();
    await flush();

    expect(createClient).toHaveBeenCalledTimes(1);
    expect(toasts[toasts.length - 1].message).toBe("0 created, 1 not created, 1 not tried (stopped by daily_create_limit_reached).");
  });

  it("retries once with the same key when RetiFlo could not be reached", async () => {
    jest.useFakeTimers();
    try {
      createClient
        .mockResolvedValueOnce({ success: false, code: "transport_error", message: "Read timed out" })
        .mockResolvedValueOnce({ success: true, status: "created", replay: true, warnings: [] });
      const element = await mount();
      await select(element, ["003A"]);

      find(element, "create").click();
      await flush();
      jest.advanceTimersByTime(2000);
      await flush();
      await flush();

      expect(createClient).toHaveBeenCalledTimes(2);
      expect(createClient.mock.calls[1][0].idempotencyKey).toBe(createClient.mock.calls[0][0].idempotencyKey);
      expect(table(element).data[0].note).toBe("Already created (replay); RetiFlo status: Created (held)");
    } finally {
      jest.useRealTimers();
    }
  });

  it("reads every page, then finishes the refresh and reloads the list", async () => {
    refreshPage
      .mockResolvedValueOnce({ success: true, count: 200, nextCursor: "page2", refreshStartedAt: "2026-12-22T18:00:00.000Z" })
      .mockResolvedValueOnce({ success: true, count: 30, nextCursor: null, refreshStartedAt: "2026-12-22T18:00:00.000Z" });
    finishRefresh.mockResolvedValue({ success: true, count: 1 });
    const element = await mountWithToasts();

    find(element, "refresh").click();
    await flush();
    await flush();

    expect(refreshPage).toHaveBeenNthCalledWith(1, { cursor: null, refreshStartedAt: null });
    expect(refreshPage).toHaveBeenNthCalledWith(2, { cursor: "page2", refreshStartedAt: "2026-12-22T18:00:00.000Z" });
    expect(finishRefresh).toHaveBeenCalledWith({ refreshStartedAt: "2026-12-22T18:00:00.000Z" });
    expect(toasts[0].message).toBe("230 clients read; 1 no longer listed by RetiFlo.");
    expect(getRows).toHaveBeenCalledTimes(2);
  });

  it("does not finish the refresh when a page is refused", async () => {
    refreshPage
      .mockResolvedValueOnce({ success: true, count: 200, nextCursor: "page2", refreshStartedAt: "2026-12-22T18:00:00.000Z" })
      .mockResolvedValueOnce({ success: false, code: "rate_limited", message: "Slow down.", retryAfterSeconds: 12 });
    const element = await mountWithToasts();

    find(element, "refresh").click();
    await flush();
    await flush();

    expect(finishRefresh).not.toHaveBeenCalled();
    expect(toasts[0].title).toBe("Refresh stopped");
    expect(toasts[0].message).toBe("rate_limited: Slow down.");
  });
});

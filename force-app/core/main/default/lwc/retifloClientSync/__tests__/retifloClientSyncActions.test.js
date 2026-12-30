import { createElement } from "lwc";
import RetifloClientSync from "c/retifloClientSync";
import getSources from "@salesforce/apex/RetiFloSyncController.getSources";
import getRows from "@salesforce/apex/RetiFloSyncController.getRows";
import refreshOne from "@salesforce/apex/RetiFloSyncController.refreshOne";
import sendInvitation from "@salesforce/apex/RetiFloSyncController.sendInvitation";
import withdraw from "@salesforce/apex/RetiFloSyncController.withdraw";
import link from "@salesforce/apex/RetiFloSyncController.link";
import LightningConfirm from "lightning/confirm";
import RetifloDiffModal from "c/retifloDiffModal";
import RetifloLinkModal from "c/retifloLinkModal";

jest.mock("@salesforce/apex/RetiFloSyncController.getSources", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.getRows", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.refreshOne", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.sendInvitation", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.withdraw", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/RetiFloSyncController.link", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("lightning/confirm", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });
jest.mock("c/retifloDiffModal", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });
jest.mock("c/retifloLinkModal", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });

const NOT_CREATED = { key: "003A", externalId: "003A", name: "Dana Ortiz", email: "dana@example.com", inRetiFlo: false };
const HELD = { key: "003B", externalId: "003B", name: "Marcus Bell", email: "marcus@example.com", inRetiFlo: true, retifloStatus: "created", identityEditable: true };
const INVITED = { key: "003C", externalId: "003C", name: "Priya Nair", email: "priya@example.com", inRetiFlo: true, retifloStatus: "invited", identityEditable: true };
const ACTIVE = { key: "003D", externalId: "003D", name: "Walter Kowalski", inRetiFlo: true, retifloStatus: "active", identityEditable: false };
const HANDS_OFF = { key: "003E", externalId: "003E", name: "June Abbott", inRetiFlo: true, retifloStatus: "provisioned", identityEditable: true };
const APP_CLIENT = { key: "rf:abc", clientId: "abc", name: "Dana O.", email: "DANA@example.com", inRetiFlo: true, retifloStatus: "active", syncState: "RetiFlo only" };
const OTHER_UNCREATED = { key: "003F", externalId: "003F", name: "Hannah Lindqvist", email: "hannah@example.com", inRetiFlo: false };

async function flush() {
  for (let i = 0; i < 12; i++) {
    // eslint-disable-next-line no-await-in-loop
    await Promise.resolve();
  }
}

async function mount(toasts) {
  const element = createElement("c-retiflo-client-sync", { is: RetifloClientSync });
  element.addEventListener("lightning__showtoast", (event) => toasts.push(event.detail));
  document.body.appendChild(element);
  await flush();
  return element;
}

const table = (element) => element.shadowRoot.querySelector("lightning-datatable");

function actionsFor(element, row) {
  const columns = table(element).columns;
  const rowActions = columns[columns.length - 1].typeAttributes.rowActions;
  let offered;
  rowActions(row, (actions) => {
    offered = actions;
  });
  return offered.filter((action) => !action.disabled).map((action) => action.name);
}

async function act(element, name, row) {
  table(element).dispatchEvent(new CustomEvent("rowaction", { detail: { action: { name }, row } }));
  await flush();
  await flush();
}

describe("c-retiflo-client-sync row actions", () => {
  let toasts;

  beforeEach(() => {
    toasts = [];
    getSources.mockResolvedValue([]);
    getRows.mockResolvedValue([OTHER_UNCREATED, NOT_CREATED, HELD, INVITED, ACTIVE, HANDS_OFF, APP_CLIENT]);
  });

  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("offers each row only what RetiFlo accepts for a client in its state", async () => {
    const element = await mount(toasts);

    expect(actionsFor(element, NOT_CREATED)).toEqual([]);
    expect(actionsFor(element, HELD)).toEqual(["compare", "refresh", "invite", "withdraw"]);
    expect(actionsFor(element, INVITED)).toEqual(["compare", "refresh", "invite", "withdraw"]);
    expect(actionsFor(element, HANDS_OFF)).toEqual(["compare", "refresh", "invite"]);
    expect(actionsFor(element, ACTIVE)).toEqual(["compare", "refresh"]);
    expect(actionsFor(element, APP_CLIENT)).toEqual(["link"]);
  });

  it("offers to send an invitation again only to a client who was sent one", async () => {
    const element = await mount(toasts);
    const columns = table(element).columns;
    const inviteLabel = (row) => {
      let offered;
      columns[columns.length - 1].typeAttributes.rowActions(row, (actions) => {
        offered = actions;
      });
      return offered.find((action) => action.name === "invite").label;
    };

    expect(inviteLabel(HANDS_OFF)).toBe("Send invitation…");
    expect(inviteLabel({ ...HANDS_OFF, invitationSentAt: "2026-12-01T15:04:06.000Z" })).toBe("Send invitation again…");
    expect(inviteLabel({ ...INVITED, invitationSentAt: "2026-12-01T15:04:06.000Z" })).toBe("Send invitation again…");
  });

  it("shows the result of the latest action only, and clears it when the list is reloaded", async () => {
    refreshOne.mockResolvedValue({ success: true, status: "active" });
    const element = await mount(toasts);
    const note = (key) => table(element).data.find((row) => row.key === key).note;

    await act(element, "refresh", INVITED);
    await act(element, "refresh", HELD);
    expect(note("003C")).toBeUndefined();
    expect(note("003B")).toBe("Read; RetiFlo status: Active");

    element.shadowRoot.querySelector('[data-id="reload"]').click();
    await flush();
    expect(note("003B")).toBeUndefined();
    expect(getRows).toHaveBeenCalledTimes(4);
  });

  it("opens the compare dialog for the row and reloads the list afterwards", async () => {
    RetifloDiffModal.open.mockResolvedValue({ changed: true });
    const element = await mount(toasts);

    await act(element, "compare", INVITED);

    expect(RetifloDiffModal.open).toHaveBeenCalledWith(
      expect.objectContaining({ externalId: "003C", clientName: "Priya Nair", status: "invited", identityEditable: true })
    );
    expect(getRows).toHaveBeenCalledTimes(2);
    expect(table(element).data.find((row) => row.key === "003C").note).toBe("Choices applied");
  });

  it("reads one client again from RetiFlo", async () => {
    refreshOne.mockResolvedValue({ success: true, status: "active" });
    const element = await mount(toasts);

    await act(element, "refresh", INVITED);

    expect(refreshOne).toHaveBeenCalledWith({ externalId: "003C" });
    expect(table(element).data.find((row) => row.key === "003C").note).toBe("Read; RetiFlo status: Active");
  });

  it("sends an invitation only after it is confirmed", async () => {
    LightningConfirm.open.mockResolvedValueOnce(false).mockResolvedValueOnce(true);
    sendInvitation.mockResolvedValue({ success: true, status: "invited" });
    const element = await mount(toasts);

    await act(element, "invite", HELD);
    expect(sendInvitation).not.toHaveBeenCalled();

    await act(element, "invite", HELD);
    expect(LightningConfirm.open.mock.calls[1][0].message).toContain("marcus@example.com");
    expect(sendInvitation).toHaveBeenCalledWith({ externalId: "003B" });
    expect(toasts[0]).toMatchObject({ title: "Invitation sent", variant: "success" });
  });

  it("shows RetiFlo's refusal when a withdrawal is refused", async () => {
    LightningConfirm.open.mockResolvedValue(true);
    withdraw.mockResolvedValue({ success: false, code: "engagement_active", message: "End it in the app." });
    const element = await mount(toasts);

    await act(element, "withdraw", INVITED);

    expect(withdraw).toHaveBeenCalledWith({ externalId: "003C" });
    expect(toasts[0]).toMatchObject({ title: "RetiFlo refused", variant: "error", message: "Priya Nair: engagement_active: End it in the app." });
    expect(table(element).data.find((row) => row.key === "003C").note).toBe("engagement_active: End it in the app.");
  });

  it("does not withdraw when the confirmation is declined", async () => {
    LightningConfirm.open.mockResolvedValue(false);
    const element = await mount(toasts);

    await act(element, "withdraw", INVITED);

    expect(withdraw).not.toHaveBeenCalled();
  });

  it("offers uncreated Salesforce clients for linking, the one with the same email first", async () => {
    RetifloLinkModal.open.mockResolvedValue("003A");
    link.mockResolvedValue({ success: true, status: "active" });
    const element = await mount(toasts);

    await act(element, "link", APP_CLIENT);

    const candidates = RetifloLinkModal.open.mock.calls[0][0].candidates;
    expect(candidates).toEqual([
      { label: "Dana Ortiz (dana@example.com): same email", value: "003A" },
      { label: "Hannah Lindqvist (hannah@example.com)", value: "003F" }
    ]);
    expect(link).toHaveBeenCalledWith({ clientId: "abc", externalId: "003A" });
    expect(toasts[0]).toMatchObject({ title: "Linked", variant: "success" });
  });

  it("links nothing when the link dialog is cancelled", async () => {
    RetifloLinkModal.open.mockResolvedValue(undefined);
    const element = await mount(toasts);

    await act(element, "link", APP_CLIENT);

    expect(link).not.toHaveBeenCalled();
  });
});

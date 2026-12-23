import { createElement } from "lwc";
import RetifloLinkModal from "c/retifloLinkModal";

async function open(candidates) {
  const element = createElement("c-retiflo-link-modal", { is: RetifloLinkModal });
  element.clientName = "App Client";
  element.candidates = candidates;
  element.closed = [];
  element.addEventListener("close", (event) => element.closed.push(event.detail));
  document.body.appendChild(element);
  await Promise.resolve();
  return element;
}

const find = (element, id) => element.shadowRoot.querySelector(`[data-id="${id}"]`);

describe("c-retiflo-link-modal", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("closes with the chosen Salesforce client", async () => {
    const element = await open([{ label: "Dana Ortiz", value: "003A" }]);
    expect(find(element, "link").disabled).toBe(true);

    find(element, "candidate").dispatchEvent(new CustomEvent("change", { detail: { value: "003A" } }));
    await Promise.resolve();
    find(element, "link").click();

    expect(element.closed).toEqual(["003A"]);
  });

  it("closes with nothing when cancelled", async () => {
    const element = await open([{ label: "Dana Ortiz", value: "003A" }]);

    find(element, "cancel").click();

    expect(element.closed).toEqual([null]);
  });

  it("explains when there is no Salesforce client to link to", async () => {
    const element = await open([]);

    expect(find(element, "candidate")).toBeNull();
    expect(find(element, "none")).not.toBeNull();
    expect(find(element, "link").disabled).toBe(true);
  });
});

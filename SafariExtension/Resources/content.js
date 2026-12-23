// Shows a button below the email field you are typing in, and fills in the address you choose.
// Nothing is requested from the app before you tap the button.

(() => {
  let field;

  // The closed shadow root keeps the website from reading your domains.
  const host = document.createElement("div");
  host.style.cssText = "all: initial; position: absolute; z-index: 2147483647;";
  const root = host.attachShadow({ mode: "closed" });
  const style = document.createElement("style");
  style.textContent = suggestionStyle;

  function isEmailField(element) {
    if (!(element instanceof HTMLInputElement) || element.readOnly || element.disabled) return false;
    if (element.type === "email") return true;
    const hints = [element.name, element.id, element.autocomplete, element.placeholder, element.ariaLabel];
    return element.type === "text" && hints.some((hint) => /e-?mail/i.test(hint ?? ""));
  }

  function place() {
    if (!field?.isConnected) return hide();
    const box = field.getBoundingClientRect();
    // On the right, because iOS shows its own menu at the cursor on the left.
    const left = Math.max(8, Math.min(box.right, innerWidth - 8) - host.offsetWidth);
    host.style.left = `${left + scrollX}px`;
    host.style.top = `${box.bottom + scrollY + 6}px`;
  }

  function hide() {
    host.remove();
    field = undefined;
  }

  function showButton(element) {
    field = element;
    const button = make("button", "open", text("suggest"));
    button.type = "button";
    button.addEventListener("click", async (event) => {
      if (!event.isTrusted) return;
      const list = make("div", "list");
      await showSuggestions(list, location.hostname, fill);
      root.replaceChildren(style, list);
      place();
    });
    root.replaceChildren(style, button);
    document.documentElement.append(host);
    place();
  }

  function fill(address) {
    const target = field;
    hide();
    // Many websites only notice a change made this way.
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set.call(target, address);
    target.dispatchEvent(new Event("input", { bubbles: true }));
    target.dispatchEvent(new Event("change", { bubbles: true }));
  }

  document.addEventListener("focusin", ({ target }) => {
    if (target === host || target === field) return;
    isEmailField(target) ? showButton(target) : hide();
  });
  document.addEventListener("pointerdown", ({ target }) => {
    if (target !== host && target !== field) hide();
  }, true);
  addEventListener("scroll", () => field && place(), true);
  addEventListener("resize", () => field && place());

  // The field may already be selected when the page has loaded.
  if (isEmailField(document.activeElement)) showButton(document.activeElement);
})();

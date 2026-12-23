// The list of suggested addresses. Used by the button on web pages and by the popup.

const suggestionStyle = `
  * { box-sizing: border-box; }
  .aliasblock, .open, .list { color-scheme: light dark; font: 16px -apple-system, sans-serif; }
  button, select { border: 0; border-radius: 10px; min-height: 44px; padding: 8px 14px; }
  .open { background: light-dark(#0043ce, #5b8cff); color: light-dark(#fff, #0b0f19); font-size: 14px; font-weight: 600; min-height: 34px; padding: 6px 12px; border-radius: 17px; box-shadow: 0 2px 8px #0004; }
  .list { display: grid; gap: 8px; width: min(320px, calc(100vw - 16px)); padding: 12px; border-radius: 16px; background: light-dark(#fff, #161c2a); color: light-dark(#0b0f19, #fff); box-shadow: 0 4px 24px #0005; }
  .address, select { font: inherit; }
  .address { background: light-dark(#f5f7fb, #0b0f19); color: light-dark(#0043ce, #5b8cff); text-align: start; overflow-wrap: anywhere; }
  select { width: 100%; background: transparent; color: inherit; border: 1px solid #8886; }
  p { margin: 4px; }
`;

const text = (key) => browser.i18n.getMessage(key);

function make(tag, className, content = "") {
  const element = document.createElement(tag);
  element.className = className;
  element.textContent = content;
  return element;
}

/// Fills `list` with addresses for `host`. Calls `onChoose` with the tapped one.
async function showSuggestions(list, host, onChoose, domain) {
  let reply;
  try {
    reply = await browser.runtime.sendMessage({ host, domain });
  } catch {
    reply = undefined;
  }
  if (!reply?.addresses) {
    list.replaceChildren(make("p", "", text("setup")));
    return;
  }

  const buttons = reply.addresses.map((address) => {
    const button = make("button", "address", address);
    button.type = "button";
    // A website could fake a tap, but not a trusted one.
    button.addEventListener("click", (event) => event.isTrusted && onChoose(address));
    return button;
  });

  const domains = make("select", "");
  domains.setAttribute("aria-label", text("domain"));
  domains.append(...reply.domains.map((name) => new Option(name, name, false, name === reply.domain)));
  domains.addEventListener("change", () => showSuggestions(list, host, onChoose, domains.value));

  list.replaceChildren(...buttons, ...(reply.domains.length > 1 ? [domains] : []));
}

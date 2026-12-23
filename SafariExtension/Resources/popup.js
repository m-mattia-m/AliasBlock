// Opened from Safari's page menu. Copies an address, for pages where the button does not appear.

(async () => {
  const style = document.createElement("style");
  style.textContent = suggestionStyle + ".list { width: auto; box-shadow: none; }";
  const list = make("div", "list");
  const hint = make("p", "", text("tapToCopy"));
  document.head.append(style);
  document.body.append(hint, list);

  const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
  const host = tab?.url ? new URL(tab.url).hostname : "";
  await showSuggestions(list, host, async (address) => {
    await navigator.clipboard.writeText(address);
    hint.textContent = text("copied");
  });
})();

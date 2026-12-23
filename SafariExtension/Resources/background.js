// Web pages' scripts may not talk to the app directly, so requests pass through here.
browser.runtime.onMessage.addListener((message) =>
  browser.runtime.sendNativeMessage("ch.mattiamueggler.aliasblock", { host: message.host, domain: message.domain })
);

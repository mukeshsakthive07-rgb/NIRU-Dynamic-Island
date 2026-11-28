browser.runtime.onMessage.addListener((message) => {
  browser.runtime.sendNativeMessage("application.id", message).catch(() => {});
});

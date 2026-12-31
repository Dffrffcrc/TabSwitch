const app = "sg.zwe.tabswitch";
const status = document.getElementById("status");
const title = document.getElementById("title");
const detail = document.getElementById("detail");
const fix = document.getElementById("fix");
const sites = { origins: ["*://*/*"] };

async function update() {
  const reply = await browser.runtime.sendNativeMessage(app, { type: "status" }).catch(() => ({}));
  const allowed = await browser.permissions.contains(sites).catch(() => false);
  let view = ["ready", "Ready", "Hold your shortcut to see recent tabs, or tap it to jump back.", "", null];
  if (!reply.running) {
    view = ["problem", "The app isn’t open", "TabSwitch listens for your shortcut from its Mac app.", "Open TabSwitch", () => browser.runtime.sendNativeMessage(app, { type: "open", page: "wake" })];
  } else if (!reply.shortcut) {
    view = ["problem", "No forward shortcut", "Choose the keys that take you to your last tab.", "Choose a Shortcut", () => browser.runtime.sendNativeMessage(app, { type: "open", page: "settings" })];
  } else if (!allowed) {
    view = ["problem", "Previews are off", "Allow access to websites so tabs can show a picture.", "Allow Websites", async () => {
      const granted = await browser.permissions.request(sites).catch(() => false);
      if (!granted) await browser.runtime.sendNativeMessage(app, { type: "open", page: "websites" });
    }];
  }
  status.dataset.state = view[0];
  title.textContent = view[1];
  detail.textContent = view[2];
  fix.textContent = view[3];
  fix.hidden = !view[4];
  fix.onclick = async () => {
    await view[4]();
    setTimeout(update, 700);
  };
}

document.getElementById("settings").onclick = async () => {
  await browser.runtime.sendNativeMessage(app, { type: "open", page: "settings" });
  window.close();
};
update();

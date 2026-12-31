const app = "sg.zwe.tabswitch";
const known = new Map();
const lastImages = new Map();
let port = null;
let profile = "";
let restorable = [];
let focusedWindow = -1;
let focusedAt = 0;
let generation = 0;
let lastTick = 0;
let lastCommand = 0;
let settleUntil = 0;
let quietUntil = 0;
let refreshing = false;
let refreshAgain = false;
let pushing = false;
let pushAgain = false;
let capturing = false;
let captureAgain = false;
let snapshot = null;
let imageQueue = Promise.resolve();
let readQueue = Promise.resolve();

function nextTick() {
  lastTick = Math.max(Date.now(), lastTick + 1);
  return lastTick;
}

async function push() {
  if (pushing) {
    pushAgain = true;
    return;
  }
  pushing = true;
  do {
    pushAgain = false;
    if (snapshot) {
      const tabs = [...known.entries()]
        .filter(([, tab]) => tab.windowId === focusedWindow)
        .sort(([, a], [, b]) => b.seen - a.seen || a.index - b.index)
        .map(([id, tab]) => ({ id, key: tab.key, title: tab.title, host: tab.host }));
      const state = { ...snapshot, stamp: nextTick(), ack: lastCommand, focusedAt, tabs };
      await browser.runtime.sendNativeMessage(app, state).catch(() => {});
      const saved = [...known.entries()].filter(([, tab]) => !tab.private)
        .map(([id, { key, url, title, seen }]) => ({ id, key, url, title, seen }));
      if (saved.length) browser.storage.local.set({ saved: [...saved, ...restorable] }).catch(() => {});
    }
  } while (pushAgain);
  pushing = false;
}

function sendImage(tab, kind, data) {
  const slot = `${tab.key}.${kind}`;
  if (lastImages.get(slot) === data) return;
  lastImages.set(slot, data);
  imageQueue = imageQueue.then(() => {
    if (![...known.values()].includes(tab)) return;
    return browser.runtime.sendNativeMessage(app, { type: "image", profile, slot, data, private: tab.private });
  }).catch(() => lastImages.delete(slot));
}

async function refresh() {
  if (refreshing) {
    refreshAgain = true;
    return;
  }
  refreshing = true;
  do {
    refreshAgain = false;
    const started = generation;
    const all = await browser.windows.getAll({ populate: true }).catch(() => null);
    if (!all) break;
    const windows = all.filter((window) => window.type === "normal");
    if (started !== generation) {
      refreshAgain = true;
      continue;
    }
    const live = new Set();
    for (const window of windows) {
      for (const tab of window.tabs) {
        live.add(tab.id);
        const url = tab.url || "";
        let entry = known.get(tab.id);
        if (!entry) {
          let match = tab.incognito ? -1 : restorable.findIndex((old) => old.id === tab.id && old.url === url);
          if (match < 0 && url && !tab.incognito) match = restorable.findIndex((old) => old.url === url && old.title === tab.title);
          if (match < 0 && url && !tab.incognito) match = restorable.findIndex((old) => old.url === url);
          const old = match < 0 ? null : restorable.splice(match, 1)[0];
          entry = { key: old ? old.key : crypto.randomUUID(), seen: old ? old.seen : 0, host: null };
          known.set(tab.id, entry);
        }
        let host = "";
        try {
          host = new URL(url).hostname.replace(/^www\./, "");
        } catch {}
        const changedHost = entry.host !== null && entry.host !== host;
        Object.assign(entry, { url, host, title: tab.title || "", index: tab.index, windowId: window.id, private: tab.incognito });
        if (changedHost) {
          entry.icon = "";
          for (const kind of ["icon", "thumb", "sketch"]) sendImage(entry, kind, "");
        }
      }
      const active = window.tabs.find((tab) => tab.active);
      if (active && Date.now() >= settleUntil) {
        const entry = known.get(active.id);
        if (!entry.seen || window.tabs.some((tab) => known.get(tab.id).seen > entry.seen)) entry.seen = nextTick();
      }
      if (window.focused && window.id !== focusedWindow) {
        focusedWindow = window.id;
        focusedAt = nextTick();
      }
    }
    const gone = [];
    for (const [id, entry] of known) {
      if (live.has(id)) continue;
      known.delete(id);
      for (const kind of ["icon", "thumb", "sketch"]) lastImages.delete(`${entry.key}.${kind}`);
      gone.push(entry.key);
    }
    if (gone.length) {
      imageQueue = imageQueue.then(() => browser.runtime.sendNativeMessage(app, { type: "forget", profile, keys: gone })).catch(() => {});
    }
    const shown = windows.find((window) => window.id === focusedWindow) || windows[0];
    if (shown) focusedWindow = shown.id;
    if (shown || snapshot) {
      snapshot = { type: "state", profile, windowId: focusedWindow, private: Boolean(shown && shown.incognito) };
      push();
    }
  } while (refreshAgain);
  refreshing = false;
}

function read(tabId) {
  readQueue = readQueue.then(async () => {
    const entry = known.get(tabId);
    if (!entry) return;
    const url = entry.url;
    const results = await Promise.race([
      browser.tabs.executeScript(tabId, { file: "page.js" }),
      new Promise((resolve) => setTimeout(resolve, 3000))
    ]);
    const page = results && results[0];
    if (!page || known.get(tabId) !== entry || entry.url !== url) return;
    const canvas = document.createElement("canvas");
    const context = canvas.getContext("2d");
    if (page.marks.length > 3) {
      canvas.width = 320;
      canvas.height = 200;
      context.fillStyle = page.base;
      context.fillRect(0, 0, 320, 200);
      context.scale(320 / page.width, 320 / page.width);
      context.textBaseline = "middle";
      for (const mark of page.marks) {
        const [left, top, width, height] = mark.box;
        context.save();
        context.beginPath();
        context.rect(mark.clip[0], mark.clip[1], mark.clip[2] - mark.clip[0], mark.clip[3] - mark.clip[1]);
        context.clip();
        if (mark.text) {
          context.fillStyle = mark.color;
          context.font = mark.font;
          context.fillText(mark.text, left, top + height / 2, width);
        } else {
          context.beginPath();
          context.roundRect(left, top, width, height, Math.min(mark.radius, width / 2, height / 2));
          if (mark.source) {
            context.clip();
            const picture = new Image();
            picture.src = mark.source;
            await picture.decode().then(() => context.drawImage(picture, left, top, width, height), () => {});
          } else {
            context.fillStyle = mark.fill;
            context.fill();
          }
        }
        context.restore();
      }
      sendImage(entry, "sketch", canvas.toDataURL("image/jpeg", 0.8).split(",")[1]);
    }
    if (page.icons.length && entry.icon === page.icons[0]) return;
    for (const link of page.icons) {
      if (entry.private && !link.startsWith("data:")) continue;
      try {
        const response = await fetch(link, { credentials: "omit", referrerPolicy: "no-referrer", cache: "force-cache", signal: AbortSignal.timeout(4000) });
        if (!response.ok) continue;
        const address = URL.createObjectURL(await response.blob());
        const image = new Image(64, 64);
        image.src = address;
        await image.decode().finally(() => URL.revokeObjectURL(address));
        canvas.width = 64;
        canvas.height = 64;
        context.drawImage(image, 0, 0, 64, 64);
        if (!context.getImageData(0, 0, 64, 64).data.some((value, index) => index % 4 === 3 && value > 20)) continue;
        if (known.get(tabId) !== entry || entry.url !== url) return;
        sendImage(entry, "icon", canvas.toDataURL("image/png").split(",")[1]);
        entry.icon = page.icons[0];
        return;
      } catch {}
    }
  }).catch(() => {});
}

async function capture() {
  if (capturing) {
    captureAgain = true;
    return;
  }
  if (focusedWindow < 0 || Date.now() < quietUntil) return;
  capturing = true;
  try {
    const started = generation;
    const window = await browser.windows.get(focusedWindow);
    const [before] = await browser.tabs.query({ active: true, windowId: window.id });
    const entry = before && known.get(before.id);
    if (!window.focused || !entry || before.status !== "complete") return;
    const image = new Image();
    image.src = await browser.tabs.captureVisibleTab(window.id, { format: "jpeg", quality: 75 });
    const [after] = await browser.tabs.query({ active: true, windowId: window.id });
    if (started !== generation || !after || after.id !== before.id || after.url !== before.url) return;
    await image.decode();
    const width = Math.min(image.naturalWidth, image.naturalHeight * 1.6);
    const canvas = document.createElement("canvas");
    canvas.width = 320;
    canvas.height = 200;
    const context = canvas.getContext("2d", { willReadFrequently: true });
    context.imageSmoothingQuality = "high";
    context.drawImage(image, (image.naturalWidth - width) / 2, 0, width, width / 1.6, 0, 0, 320, 200);
    const pixels = context.getImageData(0, 0, 320, 200).data;
    let low = 255;
    let high = 0;
    for (let i = 0; i < pixels.length; i += 4) {
      const light = (pixels[i] + pixels[i + 1] + pixels[i + 2]) / 3;
      low = Math.min(low, light);
      high = Math.max(high, light);
    }
    if (high - low < 6) return;
    sendImage(entry, "thumb", canvas.toDataURL("image/jpeg", 0.75).split(",")[1]);
  } catch {
  } finally {
    capturing = false;
    if (captureAgain) setTimeout(capture, Math.max(50, quietUntil - Date.now() + 10));
    captureAgain = false;
  }
}

function connect() {
  port = browser.runtime.connectNative(app);
  port.onMessage.addListener(async (message) => {
    const { id, seq, close } = message.userInfo || {};
    if (message.name === "sync") {
      refresh();
      return;
    }
    if (message.name !== "select" || !known.has(id) || seq <= lastCommand) return;
    lastCommand = seq;
    generation += 1;
    known.get(id).seen = nextTick();
    settleUntil = Date.now() + 400;
    quietUntil = Date.now() + 350;
    push();
    await browser.tabs.update(id, { active: true }).catch(() => {});
    if (close) await browser.tabs.remove(close).catch(() => {});
    setTimeout(refresh, 450);
    setTimeout(capture, 460);
  });
  port.onDisconnect.addListener(() => setTimeout(connect, 500));
}

browser.tabs.onActivated.addListener(({ tabId }) => {
  if (Date.now() >= settleUntil) {
    generation += 1;
    const entry = known.get(tabId);
    if (entry) entry.seen = nextTick();
  }
  quietUntil = Math.max(quietUntil, Date.now() + 350);
  refresh();
  setTimeout(capture, 360);
});
browser.tabs.onUpdated.addListener((tabId, change, tab) => {
  refresh();
  if (change.status !== "complete") return;
  setTimeout(() => read(tabId), 600);
  if (tab.active) setTimeout(capture, 250);
});
browser.tabs.onReplaced.addListener((added, removed) => {
  const entry = known.get(removed);
  if (entry) {
    known.delete(removed);
    known.set(added, entry);
  }
  refresh();
});
for (const event of [browser.tabs.onCreated, browser.tabs.onRemoved, browser.tabs.onMoved, browser.tabs.onAttached, browser.tabs.onDetached, browser.windows.onCreated, browser.windows.onRemoved]) {
  event.addListener(() => refresh());
}
browser.windows.onFocusChanged.addListener((windowId) => {
  if (windowId < 0) return;
  focusedWindow = windowId;
  focusedAt = nextTick();
  refresh();
  setTimeout(capture, 360);
});
browser.storage.local.get(["profile", "saved"]).then(async (stored) => {
  profile = stored.profile || crypto.randomUUID();
  restorable = stored.saved || [];
  if (!stored.profile) await browser.storage.local.set({ profile });
  connect();
  await refresh();
  for (const tab of await browser.tabs.query({ status: "complete" })) {
    read(tab.id);
  }
  setInterval(capture, 3000);
  setTimeout(() => {
    restorable = [];
    if (!known.size) return;
    const keys = [...known.values()].map((tab) => tab.key);
    imageQueue = imageQueue.then(() => browser.runtime.sendNativeMessage(app, { type: "prune", profile, keys })).catch(() => {});
  }, 60000);
});

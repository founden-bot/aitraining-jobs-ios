// Drives the page inside our app through Chrome's own debugging port (adb forward tcp:9222).
//   node drive.mjs say "<what the person does>"   types it in the bar under the menu and turns alerts on
//   node drive.mjs offer "<what the person does>" searches for it and turns alerts on where the list of roles ends
//   node drive.mjs open for-you|role|search|jobs   opens the page a store picture shows
//   node drive.mjs page "<path>"                   opens a page of the site; first: the first role listed on it
//   node drive.mjs private                         hides who referred you, for a picture
//   node drive.mjs push '<message>'                hands the app's own worker a message as our server words it (a store picture)
//   node drive.mjs clear                           closes the app's notifications
//   node drive.mjs change "<what the person does>" changes what the alerts are for, on /apps
//   node drive.mjs where                           the address on screen
//   node drive.mjs forget                          ends this phone's alerts, here and on the live site
//   node drive.mjs list                            the first words of the list of roles on screen
const [what, arg, words] = process.argv.slice(2);
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
let page;
for (let i = 0; i < 20 && !page; i++) {
  const tabs = await fetch("http://127.0.0.1:9222/json/list").then((r) => r.json()).catch(() => []);
  page = tabs.find((t) => t.type === "page" && t.url.includes("aitraining.jobs"));
  if (!page) await wait(3000);
}
if (!page) { console.log("no page of ours is open"); process.exit(2); }
if (what === "where") { console.log("on screen:", page.title, page.url); process.exit(0); }
const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((r, j) => { ws.onopen = r; ws.onerror = () => j(new Error("no connection to the page")); });
let n = 0; const waiting = new Map();
ws.onmessage = (m) => { const d = JSON.parse(m.data); if (d.id) { waiting.get(d.id)?.(d); waiting.delete(d.id); } };
const send = (method, params = {}) => new Promise((r) => { waiting.set(++n, r); ws.send(JSON.stringify({ id: n, method, params })); });
const run = async (expression) => { const r = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true, userGesture: true }); return r.result?.result?.value ?? r.result?.exceptionDetails?.text; };
const until = async (expression, s) => { for (let i = 0; i < s; i++) { const v = await run(expression); if (v) return v; await wait(1000); } return null; };
const BAR = `document.querySelector('section[aria-label="New roles on this phone"]')`;
const press = async (find) => {
  const at = await run(`(() => { const e = ${find}; if (!e) return null; e.scrollIntoView({ block: "center" }); const r = e.getBoundingClientRect(); const v = window.visualViewport; return [r.x + r.width / 2 - (v?.offsetLeft ?? 0), r.y + r.height / 2 - (v?.offsetTop ?? 0)]; })()`);
  if (!Array.isArray(at)) return false;
  await send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: at[0], y: at[1] }] });
  await send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  return true;
};
const button = (words) => `[...${BAR}.querySelectorAll("button")].find((b) => b.textContent.trim() === ${JSON.stringify(words)})`;
if (what === "say") {
  console.log("standalone:", await run(`matchMedia("(display-mode: standalone)").matches || matchMedia("(display-mode: fullscreen)").matches || document.referrer`), "| permission:", await run("Notification.permission"));
  if (!(await until(`!!${BAR}`, 40))) { console.log("the alerts bar did not show"); process.exit(3); }
  await press(button("Turn on")); await wait(1500);
  await press(`${BAR}.querySelector("input")`); await wait(800);
  await send("Input.insertText", { text: arg }); await wait(800);
  console.log("typed:", await run(`${BAR}.querySelector("input")?.value`));
  await press(button("Turn on alerts"));
  console.log("bar says:", await until(`(() => { const t = ${BAR}?.textContent ?? ""; return /Alerts are on|did not work|Too many|try again/i.test(t) ? t : null; })()`, 90), "| permission:", await run("Notification.permission"));
  console.log("push address:", await run(`navigator.serviceWorker.ready.then((r) => r.pushManager.getSubscription()).then((s) => s ? new URL(s.endpoint).host : "none")`));
} else if (what === "offer") {
  const OFFER = `[...document.querySelectorAll('section[aria-label="New roles on this phone"]')].find((s) => s.className.includes("rounded-2xl"))`;
  await run(`location.assign("/?ai=" + encodeURIComponent(${JSON.stringify(arg)}))`); await wait(12000);
  if (!(await until(`!!${OFFER}`, 60))) { console.log("no offer at the end of the list:", await run("location.href")); process.exit(3); }
  console.log("offer:", await run(`(() => { const o = ${OFFER}; o.scrollIntoView({ block: "center" }); return o.textContent + " | in the box: " + o.querySelector("input")?.value + " | roles above it: " + document.querySelectorAll("#live-roles li").length; })()`));
  await wait(9000);
  await press(`[...${OFFER}.querySelectorAll("button")].find((b) => b.textContent.trim() === "Turn on alerts")`);
  console.log("offer now:", await until(`(() => { const t = ${OFFER}?.textContent ?? ""; return /Alerts are on|did not work|Too many|try again/i.test(t) ? t : null; })()`, 90), "| permission:", await run("Notification.permission"));
  console.log("bar under the menu:", await run(`${BAR}?.className.includes("border-b") ? ${BAR}.textContent : "gone"`), "| push address:", await run(`navigator.serviceWorker.ready.then((r) => r.pushManager.getSubscription()).then((s) => s ? new URL(s.endpoint).host : "none")`));
} else if (what === "list") {
  console.log("list:", await run(`(() => { const s = document.getElementById("live-roles"); return s ? s.innerText.replace(/\\s+/g, " ").slice(0, 700) + " | top of the list on screen: " + Math.round(s.getBoundingClientRect().top) : "no list"; })()`));
} else if (what === "forget") {
  console.log("forgotten by the site:", await run(`navigator.serviceWorker.ready.then((r) => r.pushManager.getSubscription()).then(async (s) => { if (!s) return "no address"; const r = await fetch("/api/v1/app/alerts", { method: "DELETE", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ endpoint: s.endpoint }) }); await s.unsubscribe(); return r.status; })`));
} else if (what === "private") { // a store picture names no person: the note of who referred you leaves the screen
  console.log("notes hidden:", await run(`(() => { const says = (e) => /^\\S.{0,40} will ask if .{0,60}referred you/.test(e.textContent.trim()); const l = [...document.querySelectorAll("main *")].filter((e) => says(e) && !says(e.parentElement)); l.forEach((e) => (e.style.display = "none")); return l.length; })()`)); await wait(500);
} else if (what === "page") {
  await run(`location.assign(${JSON.stringify(arg)})`); await wait(11000);
  const list = await until(`(document.querySelectorAll('#live-roles a[href^="/jobs/"]').length > 3) && document.getElementById("live-roles").innerText.replace(/\\s+/g, " ").slice(0, 160)`, 40);
  console.log("page:", list, "|", await run("Math.round(scrollY)")); if (!list) process.exit(4);
} else if (what === "first") {
  const href = await run(`document.querySelector('#live-roles a[href^="/jobs/"]')?.getAttribute("href")`);
  console.log("first role:", href); if (!href) process.exit(4); await run(`location.assign(${JSON.stringify(href)})`); await wait(9000);
} else if (what === "clear") {
  console.log("closed:", await run(`navigator.serviceWorker.ready.then((r) => r.getNotifications()).then((l) => (l.forEach((n) => n.close()), l.length))`));
} else if (what === "push") {
  let reg; ws.addEventListener("message", (m) => { const d = JSON.parse(m.data); if (d.method === "ServiceWorker.workerRegistrationUpdated") reg = d.params.registrations.at(-1)?.registrationId ?? reg; });
  await send("ServiceWorker.enable"); await wait(1500);
  const r = await send("ServiceWorker.deliverPushMessage", { origin: "https://aitraining.jobs", registrationId: reg ?? "", data: arg });
  console.log("handed to the worker:", reg, r.error?.message ?? "ok"); await wait(2000);
} else if (what === "change") {
  await run(`location.assign("/apps")`); await wait(12000);
  const CARD = `[...document.querySelectorAll("div.rounded-2xl")].find((d) => d.querySelector("h3")?.textContent.startsWith("On this device"))`;
  const inCard = (words) => `[...(${CARD}?.querySelectorAll("button") ?? [])].find((b) => b.textContent.trim() === ${JSON.stringify(words)})`;
  console.log("card:", await until(`(() => { const t = ${CARD}?.textContent; return /On for/.test(t ?? "") ? t : null; })()`, 30));
  await press(inCard("Change")); await wait(1000);
  await press(`${CARD}.querySelector("input")`); await run(`${CARD}.querySelector("input").select()`); await wait(500);
  await send("Input.insertText", { text: arg }); await wait(800); await press(inCard("Turn on alerts"));
  console.log("card now:", await until(`(() => { const t = ${CARD}?.textContent ?? ""; return t.includes(${JSON.stringify(arg)}) && /On for/.test(t) ? t : null; })()`, 60));
} else {
  const kept = await run(`(() => { try { return JSON.parse(localStorage.getItem(Object.keys(localStorage).find((k) => /phone.*wish|phone-watch/i.test(k)))) } catch { return null } })()`);
  const to = { "for-you": `${BAR}?.querySelector("a")?.getAttribute("href")`, jobs: `"/?src=installed-app"`, search: `"/?src=installed-app"`, role: `document.querySelector('a[href^="/jobs/"][href*="-"]')?.getAttribute("href")` }[arg];
  const href = await run(to);
  console.log(arg, "opens", href, kept ? "| kept: yes" : "");
  if (href) { await run(`location.assign(${JSON.stringify(href)})`); await wait(9000); }
  if (arg === "search") {
    const box = `[...document.querySelectorAll("input,textarea")].find((e) => /^Describe the job you want/.test(e.getAttribute("aria-label") ?? e.labels?.[0]?.textContent ?? ""))`;
    const said = words || "Registered nurse, 8 years in intensive care";
    for (let i = 0; i < 4 && (await run(`${box}?.value`)) !== said; i++) { await press(box); await wait(2500); await run(`${box}?.focus()`); await run(`${box}?.select()`); await send("Input.insertText", { text: said }); await wait(1500); }
    const typed = await run(`${box}?.value`); console.log("typed:", typed); if (typed !== said) process.exit(4);
  }
  if (arg === "jobs") {
    console.log("list:", await run(`(() => { const e = document.getElementById("live-roles")?.querySelector("ul li, ol li"); if (!e) return "none"; window.scrollTo(0, e.getBoundingClientRect().top + scrollY - 200); return e.textContent.slice(0, 60); })()`)); await wait(1500);
  }
}
ws.close(); process.exit(0);

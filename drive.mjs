// Drives the page inside our app through Chrome's own debugging port (adb forward tcp:9222).
//   node drive.mjs say "<what the person does>"   types it in the bar under the menu and turns alerts on
//   node drive.mjs open for-you|role|search|jobs   opens the page a store picture shows
//   node drive.mjs where                           the address on screen
const [what, arg] = process.argv.slice(2);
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
  const at = await run(`(() => { const e = ${find}; if (!e) return null; e.scrollIntoView({ block: "center" }); const r = e.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()`);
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
} else {
  const kept = await run(`(() => { try { return JSON.parse(localStorage.getItem(Object.keys(localStorage).find((k) => /phone.*wish|phone-watch/i.test(k)))) } catch { return null } })()`);
  const to = { "for-you": `${BAR}?.querySelector("a")?.getAttribute("href")`, jobs: `"/jobs"`, search: `"/apps"`, role: `document.querySelector('a[href^="/jobs/"][href*="-"]')?.getAttribute("href")` }[arg];
  const href = await run(to);
  console.log(arg, "opens", href, kept ? "| kept: yes" : "");
  if (href) { await run(`location.assign(${JSON.stringify(href)})`); await wait(9000); }
}
ws.close(); process.exit(0);

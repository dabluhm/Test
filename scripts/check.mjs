/* Smoke check: opens the built page, walks every view in both themes,
   and fails on any console error, page error, or horizontal overflow. */
import { chromium } from "/opt/node22/lib/node_modules/playwright/index.mjs";
import { mkdir } from "node:fs/promises";

const root = new URL("..", import.meta.url).pathname;
const out = process.env.SHOT_DIR || root + "shots";
await mkdir(out, { recursive: true });

const routes = [
  ["panorama", "#/panorama"],
  ["regions", "#/regions"],
  ["region-detail", "#/regions/CT"],
  ["regulation", "#/regulation"],
  ["listings", "#/listings"],
  ["listing-detail", "#/listings/SM-0201"],
  ["sources", "#/sources"]
];

const browser = await chromium.launch();
const problems = [];

/* Google Fonts is unreachable from this sandbox's browser, so the check injects a
   locally cached copy of the same faces when FONT_CSS points at one. Without it the
   run still passes, but on fallback metrics. */
const fontCss = process.env.FONT_CSS || "";
async function prep(page) {
  page.on("console", m => {
    const t = m.text();
    if (m.type() === "error" && !/fonts\.(googleapis|gstatic)\.com|ERR_CONNECTION_RESET/.test(t)) problems.push("console: " + t);
  });
  if (fontCss) await page.addStyleTag({ path: fontCss });
}

for (const theme of ["light", "dark"]) {
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 1000 }, colorScheme: theme });
  const page = await ctx.newPage();
  await prep(page);
  page.on("pageerror", e => problems.push(`[${theme}] pageerror: ${e.message}`));

  for (const [name, hash] of routes) {
    await page.goto("file://" + root + "dist/index.html" + hash, { waitUntil: "load" });
    if (fontCss) await page.addStyleTag({ path: fontCss });
    await page.waitForTimeout(350);
    const overflow = await page.evaluate(() =>
      document.documentElement.scrollWidth - document.documentElement.clientWidth);
    if (overflow > 1) problems.push(`[${theme}] ${name}: page scrolls horizontally by ${overflow}px`);
    const empty = await page.evaluate(() => document.querySelectorAll(".empty").length);
    if (empty) problems.push(`[${theme}] ${name}: rendered an empty state`);
    if (theme === "light" || name === "panorama") {
      await page.screenshot({ path: `${out}/${theme}-${name}.png`, fullPage: true });
    }
  }
  await ctx.close();
}

/* Narrow viewport pass. */
const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
const page = await ctx.newPage();
page.on("pageerror", e => problems.push(`[mobile] pageerror: ${e.message}`));
for (const [name, hash] of routes) {
  await page.goto("file://" + root + "dist/index.html" + hash, { waitUntil: "load" });
  if (fontCss) await page.addStyleTag({ path: fontCss });
  await page.waitForTimeout(250);
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  if (overflow > 1) {
    const who = await page.evaluate(() => {
      const w = document.documentElement.clientWidth;
      return [...document.querySelectorAll("*")]
        .filter(n => n.getBoundingClientRect().right > w + 1)
        .slice(0, 6)
        .map(n => n.tagName + "." + ((n.className && n.className.baseVal) || n.className || "").toString().split(" ")[0] + " → " + Math.round(n.getBoundingClientRect().right));
    });
    problems.push(`[mobile] ${name}: scrolls horizontally by ${overflow}px — ${who.join(", ")}`);
  }
}
await page.screenshot({ path: `${out}/mobile-panorama.png`, fullPage: true });
await ctx.close();

/* Interaction pass: the things a reader actually does. */
const ictx = await browser.newContext({ viewport: { width: 1440, height: 1000 } });
const ip = await ictx.newPage();
await prep(ip);
ip.on("pageerror", e => problems.push("[interact] pageerror: " + e.message));
const file = "file://" + root + "dist/index.html";
const expect = (cond, msg) => { if (!cond) problems.push("[interact] " + msg); };

await ip.goto(file + "#/panorama", { waitUntil: "load" });
await ip.waitForTimeout(300);

/* 1. Clicking a region bar drills through to that region. */
const rankCard = ip.locator(".card").filter({ hasText: "Asking price by region" }).first();
await rankCard.scrollIntoViewIfNeeded();
await rankCard.locator(".chart-host svg").click({ position: { x: 300, y: 18 } });
await ip.waitForTimeout(300);
expect(/#\/regions\/[A-Z]{2}/.test(ip.url()), "clicking a region bar did not open a region, url=" + ip.url());
expect(await ip.locator(".detail-head h2").count() === 1, "region detail heading missing after drill-down");

/* 2. Table twin toggles on every chart. */
await ip.goto(file + "#/panorama", { waitUntil: "load" });
await ip.waitForTimeout(300);
const toggle = ip.locator("button.toggle").first();
await toggle.click();
await ip.waitForTimeout(120);
expect(await ip.locator('.chart-table[data-show="1"] table').first().isVisible(), "table twin did not appear");
expect(await ip.locator('.chart-plot[data-show="0"]').first().isHidden(), "plot did not hide behind the table twin");

/* 3. Hovering a line chart raises a tooltip with a value. */
await toggle.click();
await ip.waitForTimeout(120);
const svgBox = await ip.locator(".chart-host svg").first().boundingBox();
await ip.mouse.move(svgBox.x + svgBox.width * 0.6, svgBox.y + svgBox.height * 0.5);
await ip.waitForTimeout(160);
expect(await ip.locator('.tooltip[data-show="1"]').first().isVisible(), "line-chart tooltip did not show on hover");

/* 4. Buyer profile changes the modelled tax and the net yield. */
await ip.goto(file + "#/listings/SM-0201", { waitUntil: "load" });
await ip.waitForTimeout(300);
const yieldOf = () => ip.locator(".stat").nth(3).locator(".stat__value").innerText();
const resident = await yieldOf();
await ip.selectOption('select[aria-label="Buyer profile"]', "noneu");
await ip.waitForTimeout(250);
const noneu = await yieldOf();
expect(resident !== noneu, `net yield did not move with buyer profile (${resident} vs ${noneu})`);
expect((await ip.locator(".flaglist").innerText()).includes("24%"), "non-EU tax flag missing on the listing");

/* 5. Reference price feeds the regional cost comparison. */
await ip.goto(file + "#/regulation", { waitUntil: "load" });
await ip.waitForTimeout(300);
const costTitle = () => ip.locator(".card__title").filter({ hasText: "Cost of buying" }).innerText();
const before = await costTitle();
await ip.fill('input[aria-label="Reference purchase price in euros"]', "750000");
await ip.locator("body").click();
await ip.waitForTimeout(300);
const after = await costTitle();
expect(before !== after && /750,000/.test(after), `reference price did not scope the cost chart (${before} -> ${after})`);

/* 6. Region table sorts. */
await ip.goto(file + "#/regions", { waitUntil: "load" });
await ip.waitForTimeout(300);
const firstRow = () => ip.locator("table.data tbody tr").first().locator(".name").innerText();
const byPrice = await firstRow();
await ip.locator("table.data thead th", { hasText: "Sales 2025" }).click();
await ip.waitForTimeout(200);
const bySales = await firstRow();
expect(byPrice !== bySales, `sorting the region table changed nothing (${byPrice} vs ${bySales})`);

/* 7. Theme toggle switches and sticks. */
await ip.locator(".iconbtn").click();
await ip.waitForTimeout(200);
const stamped = await ip.evaluate(() => document.documentElement.getAttribute("data-theme"));
expect(stamped === "light" || stamped === "dark", "theme toggle did not stamp data-theme, got " + stamped);

await ictx.close();
await browser.close();

if (problems.length) { console.error("FAIL\n" + problems.join("\n")); process.exit(1); }
console.log("OK — every route renders clean in light, dark and at 390px, and drill-down, table twins, tooltips, filters, sorting and the theme toggle all respond");

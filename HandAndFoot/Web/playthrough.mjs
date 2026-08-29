/*
 * Plays a whole match against the computer through the DOM only — clicking the
 * cards and the buttons a person would click, never reaching into the engine to
 * make a move. It asks the page which plays are legal, the same way the Lay-down
 * button does, then does them by hand.
 *
 *   npm install playwright && node playthrough.mjs
 *
 * FAST=0 runs it at the pace a person would see.
 */
import { chromium } from 'playwright';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { existsSync } from 'node:fs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const FILE = 'file://' + path.join(HERE, 'index.html');
const SHOTS = process.env.SHOTS || '';
const FAST = process.env.FAST !== '0';

/* Use Playwright's own browser where it has one; fall back to a Chromium the
   environment already provides (set CHROMIUM to point at another). */
async function launch() {
  if (process.env.CHROMIUM) return chromium.launch({ executablePath: process.env.CHROMIUM });
  try {
    return await chromium.launch();
  } catch (err) {
    for (const guess of ['/opt/pw-browsers/chromium-1194/chrome-linux/chrome', '/usr/bin/chromium', '/usr/bin/google-chrome']) {
      if (existsSync(guess)) return chromium.launch({ executablePath: guess });
    }
    throw err;
  }
}
const browser = await launch();
const ctx = await browser.newContext({ viewport: { width: 430, height: 900 }, deviceScaleFactor: 2, colorScheme: 'dark' });
const page = await ctx.newPage();
const errors = [];
page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
page.on('console', (m) => { const t = m.text(); if (m.type() === 'error' && !t.includes('ERR_CONNECTION')) errors.push('console: ' + t); });

await page.goto(FILE);
await page.waitForTimeout(600);
console.log('menu on first visit:', await page.isVisible('#veilMenu .sheet'), '| title:', await page.title());

await page.click('[data-key="sharp"]');
await page.click('[data-key="quick"]');
await page.click('[data-act="new"]');
if (FAST) await page.evaluate(() => { PACE = 15; });
await page.waitForTimeout(500);

const state = () => page.evaluate(() => ({
  phase: engine.state.phase, turn: engine.state.turn, round: engine.state.round,
  hand: engine.state.players[0].hand.length, opened: engine.state.players[0].hasOpened,
  busy: document.querySelector('.waiting') !== null,
}));

async function waitForMe() {
  for (let i = 0; i < 600; i++) {
    const s = await state();
    if (s.phase === 'roundOver' || s.phase === 'gameOver') return s;
    if (s.turn === 0 && !s.busy) return s;
    await page.waitForTimeout(FAST ? 20 : 120);
  }
  throw new Error('the opponent never handed the turn back');
}

const indexOf = (id) => page.evaluate((cardId) => engine.player(0).hand.findIndex((c) => c.id === cardId) + 1, id);
const clickCard = async (id) => page.click(`.fan-hand .card:nth-child(${await indexOf(id)})`);

// Ask the page which of my cards the rules will actually accept together.
const bestPlay = () => page.evaluate(() => {
  const hand = engine.player(0).hand;
  const byRank = new Map();
  for (const c of hand) if (!c.isWild && !c.isThree) {
    if (!byRank.has(c.rank)) byRank.set(c.rank, []);
    byRank.get(c.rank).push(c);
  }
  const groups = [...byRank.values()].sort((a, b) => b.length - a.length).slice(0, 7);
  const wilds = hand.filter((c) => c.isWild);
  let best = null;
  for (let mask = 1; mask < (1 << groups.length); mask++) {
    let base = [];
    for (let i = 0; i < groups.length; i++) if (mask & (1 << i)) base = base.concat(groups[i]);
    for (const extra of [[], wilds.slice(0, 1), wilds.slice(0, 2)]) {
      const trial = base.concat(extra);
      if (trial.length && engine.canPlay(trial, null, 0) && (!best || trial.length > best.length)) best = trial;
    }
  }
  return best ? best.map((c) => c.id) : null;
});
const worstCard = () => page.evaluate(() => {
  const legal = engine.player(0).hand.filter((c) => engine.canDiscard(c, 0));
  legal.sort((a, b) => (b.isRedThree ? 1 : 0) - (a.isRedThree ? 1 : 0) || a.meldValue - b.meldValue);
  return legal.length ? legal[0].id : null;
});

let rounds = 0, laid = 0, drew = 0, claimed = 0, discards = 0;
for (let step = 0; step < 900; step++) {
  const s = await waitForMe();

  if (s.phase === 'roundOver') {
    // The summary is shown after a deliberate beat so the last move lands.
    await page.waitForSelector('#veilRound .sheet', { state: 'visible', timeout: 4000 })
      .catch(() => { throw new Error('round ended with no summary sheet'); });
    rounds++;
    await page.click('[data-act="next"]');
    await page.waitForTimeout(300);
    continue;
  }
  if (s.phase === 'gameOver') break;

  if (s.phase === 'draw') {
    if (await page.isEnabled('#btnDiscard')) { await page.click('#btnDiscard'); claimed++; }
    else { await page.click('#btnStock'); drew++; }
    await page.waitForTimeout(FAST ? 10 : 60);
    continue;
  }

  // Lay down everything legal, then close the turn with a discard.
  for (let tries = 0; tries < 6; tries++) {
    const play = await bestPlay();
    if (!play) break;
    for (const id of play) await clickCard(id);
    if (!(await page.isEnabled('.act.primary'))) {
      await page.evaluate(() => { picked.clear(); render(); });
      break;
    }
    await page.click('.act.primary');
    laid++;
    await page.waitForTimeout(FAST ? 10 : 60);
    if ((await state()).phase !== 'play') break;
  }
  if ((await state()).phase !== 'play') continue;


  const drop = await worstCard();
  if (drop === null) throw new Error('turn is stuck: no legal play and no legal discard');
  await clickCard(drop);
  const acts = await page.$$('.act');
  await acts[acts.length - 1].click();
  discards++;
  await page.waitForTimeout(FAST ? 10 : 60);
}

const final = await state();
console.log(`final: ${final.phase} | rounds ${rounds} | drew ${drew}, claimed ${claimed}, laid down ${laid}, discarded ${discards}`);
console.log('result sheet:', await page.isVisible('#veilRound .sheet'));
console.log('headline:', await page.textContent('#veilRound h2').catch(() => '(none)'));

await page.click('[data-act="menu"]');
await page.waitForTimeout(200);
await page.click('[data-act="rules"]');
await page.waitForTimeout(300);
if (!(await page.isVisible('#veilRules .sheet'))) throw new Error('the rules sheet did not open');

if (errors.length) { console.error('page errors:\n' + errors.join('\n')); process.exitCode = 1; }
else console.log('no page errors');
await browser.close();

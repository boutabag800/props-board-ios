#!/usr/bin/env node
// Self-check for the mock's /api/movers (movers.mjs; the contract is props-board-site/tests/movers_contract.md, section 2):
// starts the mock server on a spare port, logs in with the seed login (never printed), and checks sign-in and the two errors,
// the shape of every sport's answer, and then RECOMPUTES every list from /api/props and /api/detail (the games), as the
// contract's rules say, and compares: Over and Under Performers, Hot and Cold Streaks, the heater, Increased Usage, the
// rows' order and caps. Line and odds movement are checked against the board's own lines and prices, Most Researched for
// ranks, moves, tabs and the once-per-account-per-prop-per-day count, and the two helpers (?empty=, ?history=).
// Prints one line per check and a pass/fail count, stops the server and exits non-zero on any failure.
//   node MockServer/movers_check.mjs

import { spawn } from 'node:child_process';
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SEED = JSON.parse(fs.readFileSync(path.join(HERE, 'seed.json'), 'utf8'));

let pass = 0, fail = 0;
function check(name, ok, detail = '') {
  if (ok) { pass++; console.log(`PASS  ${name}`); } else { fail++; console.log(`FAIL  ${name}${detail ? ' -- ' + String(detail).slice(0, 300) : ''}`); }
}

const port = await new Promise(res => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => res(p)); }); });
const BASE = `http://127.0.0.1:${port}`;
const child = spawn(process.execPath, [path.join(HERE, 'server.mjs')], { env: { ...process.env, PORT: String(port), SITE_DIR: '', MOCK_LB_DEMO: '0', NHL_REAL_DIR: '' }, stdio: ['ignore', 'pipe', 'pipe'] });
const stop = () => { try { child.kill(); } catch {} };
process.on('exit', stop);
await new Promise((res, rej) => { child.stdout.on('data', d => { if (String(d).includes('mock props-board API')) res(); }); child.on('exit', () => rej(new Error('server did not start'))); setTimeout(() => rej(new Error('server start timed out')), 15000); });

const login = async creds => {
  const r = await fetch(BASE + '/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(creds) });
  return r.headers.getSetCookie().map(c => c.split(';')[0]).join('; ');
};
const cookie = await login({ username: SEED.username, password: SEED.password });
const other = SEED.others && SEED.others[0] ? await login({ username: SEED.others[0].username, password: SEED.others[0].password }) : '';
const get = async (p, ck = cookie) => { const r = await fetch(BASE + p, { headers: ck ? { cookie: ck } : {} }); return { status: r.status, json: await r.json().catch(() => null) }; };
const enc = encodeURIComponent;
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const mean = a => a.reduce((p, c) => p + c, 0) / a.length;
const round1 = v => Math.round(v * 10) / 10;
const implied = a => { const n = parseFloat(a); return n < 0 ? -n / (-n + 100) : 100 / (n + 100); };
const SHORTEST = 350 / 450;

const meta = (await get('/api/meta')).json, sports = meta.sports;
const props = {};
for (const sp of sports) {
  props[sp] = [];
  for (let off = 0; ; off += 500) {                                         // 500 rows a page
    const page = (await get(`/api/props?sport=${enc(sp)}&alt=main&limit=500&offset=${off}`)).json;
    props[sp].push(...page.rows.filter(r => r.is_main));
    if (off + 500 >= page.total) break;
  }
}
const now = new Date().toISOString();

// ---- sign-in, errors, helpers' defaults ----
check('the route needs a sign-in, like the others', (await get('/api/movers?sport=NBA', '')).status === 401);
{
  const a = await get('/api/movers');
  check('no sport: 400 {error: "missing params"}', a.status === 400 && same(a.json, { error: 'missing params' }), JSON.stringify(a));
  const b = await get('/api/movers?sport=NOPE');
  check('an unknown sport: 200 with every list empty', b.status === 200 && b.json.sport === 'NOPE' && b.json.heater === null && b.json.researched.tabs.length === 0 && b.json.over.length === 0 && b.json.usage.card === null, JSON.stringify(b.json));
}

// ---- shape of every sport ----
const ROWKEYS = ['player', 'team', 'stat', 'line', 'side', 'game', 'game_time', 'avg', 'pct', 'n', 'of', 'price', 'book'];
const PRICE = /^[+-]\d{3,}$/;
const answers = {};
for (const sp of sports) answers[sp] = (await get(`/api/movers?sport=${enc(sp)}`)).json;
for (const sp of sports) {
  const m = answers[sp];
  const rows = [...m.over, ...m.under, ...m.hot, ...m.cold, ...(m.heater ? [m.heater] : [])];
  check(`${sp}: the keys are the contract's`, same(Object.keys(m).sort(), ['asof', 'cold', 'heater', 'hot', 'lines', 'odds', 'over', 'researched', 'sport', 'under', 'usage']) && m.sport === sp && !isNaN(Date.parse(m.asof)));
  check(`${sp}: every performer and streak row has the ROW shape, a price as text and a game that has not started`, rows.every(r => same(Object.keys(r), ROWKEYS) && PRICE.test(r.price) && typeof r.book === 'string' && r.game_time > now && (r.side === 'over' || r.side === 'under')));
  check(`${sp}: at most 10 rows in each of the four lists, 5 usage rows, 6 lines, 5 odds`, [m.over, m.under, m.hot, m.cold].every(l => l.length <= 10) && m.usage.rows.length <= 5 && m.lines.length <= 6 && m.odds.length <= 5);
}

// ---- the helpers ----
{
  await get('/__movers?empty=1', '');
  const e = (await get('/api/movers?sport=NBA')).json;
  check('?empty=1: every list is empty (heater null, usage with no card, no tabs)', e.heater === null && !e.over.length && !e.under.length && !e.hot.length && !e.cold.length && e.usage.card === null && !e.usage.rows.length && !e.lines.length && !e.odds.length && !e.researched.tabs.length, JSON.stringify(e).slice(0, 200));
  await get('/__movers?empty=0', '');
  check('?empty=0: the lists are back', same((await get('/api/movers?sport=NBA')).json.over, answers.NBA.over));
  await get('/__movers?history=0', '');
  const h = (await get('/api/movers?sport=NBA')).json;
  check('?history=0: line and odds movement are absent, the rest is not', !h.lines.length && !h.odds.length && h.over.length > 0 && h.researched.tabs.length > 0);
  await get('/__movers?history=1', '');
  check('?history=1: they are back', same((await get('/api/movers?sport=NBA')).json.lines, answers.NBA.lines));
}

{
  await get('/__movers?fail=1', '');
  const f = await get('/api/movers?sport=NBA');
  check('?fail=1: /api/movers answers 404 {error: "Not found"}', f.status === 404 && same(f.json, { error: 'Not found' }), JSON.stringify(f));
  check('?fail=1: the board still answers', (await get('/api/meta')).status === 200);
  await get('/__movers?fail=0', '');
  check('?fail=0: /api/movers is back', (await get('/api/movers?sport=NBA')).status === 200);
}

// ---- Most Researched, before the check opens any card ----
for (const sp of sports) {
  const t = answers[sp].researched.tabs;
  if (!t.length) continue;
  const order = { NBA: ['points', 'assists', 'rebounds', 'threePointersMade'], NCAAB: ['points', 'assists', 'rebounds', 'threePointersMade'], NHL: ['shots_onGoal', 'goals', 'points', 'assists'], NFL: ['passing_yards', 'rushing_yards', 'receiving_yards', 'touchdowns'], UCL: ['shots', 'shots_onTarget', 'goals', 'assists'], MLS: ['shots', 'shots_onTarget', 'goals', 'assists'] }[sp];
  const onBoard = new Set(props[sp].map(r => [r.player, r.stat, r.line, r.game].join('|')));
  check(`${sp} Most Researched: Trends first, then stat tabs in the sport's order, no empty tab`, t[0].key === 'trends' && t[0].label === 'Trends' && same(t.slice(1).map(x => x.key), order.filter(k => t.some(x => x.key === k))) && t.every(x => x.rows.length > 0), t.map(x => x.key).join());
  check(`${sp} Most Researched: at most 5 rows a tab, ranks 1..n, each a main line on the board`, t.every(x => x.rows.length <= 5 && x.rows.every((r, i) => r.rank === i + 1 && onBoard.has([r.player, r.stat, r.line, r.game].join('|')))));
  check(`${sp} Most Researched: stat tabs hold only their stat, with move null`, t.slice(1).every(x => x.rows.every(r => r.stat === x.key && r.move === null)));
  check(`${sp} Most Researched: Trends moves are a whole number or null`, t[0].rows.every(r => r.move === null || Number.isInteger(r.move)));
}
for (const sp of ['NBA', 'NHL']) {
  const mv = answers[sp].researched.tabs[0].rows.map(r => r.move);
  check(`${sp} Most Researched: Trends has a move up, a move down, no move (0) and a new one (null)`, mv.some(v => v > 0) && mv.some(v => v < 0) && mv.includes(0) && mv.includes(null), JSON.stringify(mv));
}
{
  // opens: once per account per prop per day
  const r = props.NBA.find(x => x.stat === 'points'), q = `/api/detail?player=${enc(r.player)}&sport=NBA&stat=${r.stat}&game=${enc(r.game)}`, k = ['NBA', r.player, r.stat].join('|');
  const count = async () => ((await get('/__movers?opens=1', '')).json.opens[k]) || 0;
  const before = await count();
  await get(q); await get(q);
  check('opening a card twice counts that account once', (await count()) === before + 1, `${before} -> ${await count()}`);
  if (other) { await get(q, other); check('a second account counts as a second person', (await count()) === before + 2); }
  const r2 = props.NBA.find(x => x.stat === 'assists' && x.player !== r.player), k2 = ['NBA', r2.player, r2.stat].join('|');
  await get(`/api/detail?player=${enc(r2.player)}&sport=NBA&stat=${r2.stat}&game=${enc(r2.game)}&line=${r2.line}`);
  check('a different prop is counted on its own', ((await get('/__movers?opens=1', '')).json.opens[k2] || 0) === 1);
}

// ---- recompute the lists from the board and the games ----
const all = {};
for (const sp of sports) all[sp] = (await get(`/api/movers?all=1&sport=${enc(sp)}`)).json;
const vals = new Map();
const jobs = sports.flatMap(sp => props[sp].filter(r => r.game_time > now).map(r => ({ sp, r })));
for (let i = 0; i < jobs.length; i += 24) {
  await Promise.all(jobs.slice(i, i + 24).map(async ({ sp, r }) => {
    const d = (await get(`/api/detail?player=${enc(r.player)}&sport=${sp}&stat=${enc(r.stat)}&game=${enc(r.game)}`)).json;
    vals.set([sp, r.player, r.stat].join('|'), (d.vals || []).filter(v => v != null));
  }));
}
const bestPrice = (r, side) => {
  let top = null;
  for (const b of r.books.split(',')) { const [bk, odds] = b.split('|'), [o, u] = (odds || '').split('/'), v = side === 'over' ? o : u; if (v && (!top || implied(v) < implied(top.price))) top = { price: v, book: bk }; }
  return top;
};
const fields = x => ({ player: x.player, team: x.team, stat: x.stat, line: x.line, side: x.side, game: x.game, game_time: x.game_time, avg: x.avg, pct: x.pct, n: x.n, of: x.of, price: x.price, book: x.book });
const oneEach = (list, cmp) => { const m = new Map(); for (const x of list.sort(cmp)) if (!m.has(x.player)) m.set(x.player, x); return [...m.values()]; };
const base = (r, side, o) => ({ player: r.player, team: r.team, stat: r.stat, line: r.line, side, game: r.game, game_time: r.game_time, avg: null, pct: null, n: null, of: null, price: o.price, book: o.book });
const byStat = (a, b) => a.player < b.player ? -1 : a.player > b.player ? 1 : a.stat < b.stat ? -1 : a.stat > b.stat ? 1 : 0;   // equal numbers: by name, then stat
const expected = {};
for (const sp of sports) {
  const over = [], under = [], hot = [], cold = [];
  let heater = null;
  for (const r of props[sp].filter(x => x.game_time > now)) {
    const v = vals.get([sp, r.player, r.stat].join('|'));
    if (r.line >= 1.5 && v.length >= 5) {
      const avg = round1(mean(v.slice(0, 5))), pct = round1((avg - r.line) / r.line * 100);
      const o = bestPrice(r, 'over'), u = bestPrice(r, 'under');
      if (pct >= 10 && o) over.push({ ...base(r, 'over', o), avg, pct });
      if (pct <= -10 && u) under.push({ ...base(r, 'under', u), avg, pct });
      const n5 = v.slice(0, 5).filter(x => x > r.line).length;
      if (n5 >= 4 && o && implied(o.price) <= SHORTEST) { const ratio = avg / r.line; if (!heater || ratio > heater.ratio) heater = { ratio, row: { ...base(r, 'over', o), avg, pct, n: n5, of: 5 } }; }
    }
    for (const side of ['over', 'under']) {
      let n = 0; while (n < v.length && (side === 'over' ? v[n] > r.line : v[n] < r.line)) n++;
      const o = bestPrice(r, side);
      if (n >= 5 && o && implied(o.price) <= SHORTEST) { const avg = round1(mean(v.slice(0, n))); (side === 'over' ? hot : cold).push({ ...base(r, side, o), avg, n, gap: side === 'over' ? avg - r.line : r.line - avg }); }
    }
  }
  expected[sp] = {
    over: oneEach(over, (a, b) => b.pct - a.pct || byStat(a, b)), under: oneEach(under, (a, b) => a.pct - b.pct || byStat(a, b)),
    hot: oneEach(hot, (a, b) => b.n - a.n || b.gap - a.gap || byStat(a, b)), cold: oneEach(cold, (a, b) => b.n - a.n || b.gap - a.gap || byStat(a, b)),
    heater: heater && heater.row,
  };
}
for (const sp of sports) {
  const a = all[sp], e = expected[sp];
  for (const k of ['over', 'under', 'hot', 'cold']) {
    check(`${sp} ${k}: the same rows, values and order as the rule gives`, same(a[k].map(fields), e[k].map(x => { const { gap, ...y } = x; return fields(y); })), `${a[k].length} vs ${e[k].length}`);
    check(`${sp} ${k}: the answer is the first 10 of them, one row per player`, same(answers[sp][k].map(fields), a[k].slice(0, 10).map(fields)) && new Set(a[k].map(x => x.player)).size === a[k].length);
  }
  check(`${sp} heater: the same as the rule gives (${e.heater ? e.heater.player + ', ' + e.heater.n + ' of 5' : 'none'})`, same(a.heater && fields(a.heater), e.heater && fields(e.heater)));
}
check('every NBA and NHL list has something to show, and a heater', ['NBA', 'NHL'].every(sp => ['over', 'under', 'hot', 'cold'].every(k => answers[sp][k].length > 0) && answers[sp].heater));
for (const sp of ['NBA', 'NHL']) {
  const a = all[sp];
  check(`${sp}: the rules' edges: no row inside 10 percent${sp === 'NHL' ? ', and rows just past it on both sides are listed' : ''}`, (sp !== 'NHL' || (a.over.some(x => x.pct >= 10 && x.pct < 11) && a.under.some(x => x.pct <= -10 && x.pct > -11))) && [...a.over, ...a.under].every(x => Math.abs(x.pct) >= 10), JSON.stringify([a.over.map(x => x.pct), a.under.map(x => x.pct)]).slice(0, 200));
  check(`${sp}: hot and cold streaks of different lengths, all from 5`, new Set([...a.hot, ...a.cold].map(x => x.n)).size >= 4 && [...a.hot, ...a.cold].every(x => x.n >= 5), [...a.hot, ...a.cold].map(x => x.n).join());
  check(`${sp}: no streak price is shorter than -350`, [...a.hot, ...a.cold].every(x => implied(x.price) <= SHORTEST));
}
check('NBA: over performers are sorted by percent, largest first; under by most negative first', all.NBA.over.every((x, i, l) => !i || l[i - 1].pct >= x.pct) && all.NBA.under.every((x, i, l) => !i || l[i - 1].pct <= x.pct));
check('NBA: hot streaks run longest first', all.NBA.hot.every((x, i, l) => !i || l[i - 1].n >= x.n));

// ---- Increased Usage (basketball minutes, hockey ice time) ----
const toiAll = (await get('/__movers?toi=1', '')).json.toi;
for (const sp of sports) {
  const u = answers[sp].usage, bball = sp === 'NBA' || sp === 'NCAAB', hockey = sp === 'NHL';
  if (!bball && !hockey) { check(`${sp} usage: an empty list outside basketball and hockey`, u.card === null && u.rows.length === 0); continue; }
  const dp = hockey ? v => Math.round(v * 100) / 100 : round1, exp = [];
  for (const name of new Set(props[sp].filter(r => r.game_time > now).map(r => r.player))) {
    const r0 = props[sp].find(r => r.player === name);
    let mins;
    if (hockey) mins = toiAll[name] || []; else mins = (((await get(`/api/nbacard?player=${enc(name)}&sport=${sp}&stat=${r0.stat}`)).json.extra || {}).minutes || { vals: [] }).vals;
    if (mins.length < 8) continue;
    const from = mean(mins), to = mean(mins.slice(0, 3)), jump = dp(to - from);
    if (jump >= (hockey ? 2.0 : 4.0)) exp.push({ player: name, from: dp(from), to: dp(to), jump });
  }
  exp.sort((a, b) => b.jump - a.jump || (a.player < b.player ? -1 : 1));
  check(`${sp} usage: rows are the players whose last-3 ${hockey ? 'ice time' : 'minutes'} beat the season by ${hockey ? '2.0' : '4.0'} or more, largest first, at most 5, unit "${hockey ? 'toi' : 'min'}"`, same(u.rows.map(x => [x.player, x.from, x.to, x.jump]), exp.slice(0, 5).map(x => [x.player, x.from, x.to, x.jump])) && u.rows.every(x => x.unit === (hockey ? 'toi' : 'min')), `${u.rows.length} vs ${exp.length}`);
  if (!exp.length) { check(`${sp} usage: no card when no jump`, u.card === null); continue; }
  const c = u.card, mine = props[sp].filter(r => r.player === c.player);
  const pr = hockey ? (mine.find(r => r.stat === 'shots_onGoal') || mine.find(r => r.stat === 'points')) : (mine.find(r => r.stat === 'points') || mine[0]);
  const v3 = vals.get([sp, c.player, pr.stat].join('|')).slice(0, 3);
  check(`${sp} usage: the card is the largest jump, first of the rows, with ${hockey ? 'the Shots On Goal' : 'the Points'} line and the 3-game average`, c.player === exp[0].player && same(u.rows[0], c) && c.stat === pr.stat && c.line === pr.line && c.avg3 === round1(mean(v3)), JSON.stringify(c));
  check(`${sp} usage: only the card has stat, line and avg3`, u.rows.slice(1).every(x => x.stat === null && x.line === null && x.avg3 === null));
}
check('NBA: a card and a small jump both exist', answers.NBA.usage.card && answers.NBA.usage.rows.length >= 2 && answers.NBA.usage.rows.some(x => x.jump < 6));
check('NHL: a card with a Shots On Goal line, at least three rows, one a jump just over 2.0', answers.NHL.usage.card && answers.NHL.usage.card.stat === 'shots_onGoal' && answers.NHL.usage.rows.length >= 3 && answers.NHL.usage.rows.some(x => x.jump >= 2.0 && x.jump < 2.3), JSON.stringify(answers.NHL.usage.rows.map(x => x.jump)));

// ---- Line and Odds Movement, against the board's own lines and prices ----
for (const sp of sports) {
  const a = answers[sp], row = x => props[sp].find(r => r.player === x.player && r.stat === x.stat && r.game === x.game);
  check(`${sp} lines: each is a book of the row, to is the board's line, from differs`, a.lines.every(x => { const r = row(x); return r && r.books.split(',').some(b => b.startsWith(x.book + '|')) && r.line === x.to && x.from !== x.to && x.game_time > now; }));
  check(`${sp} lines: larger changes first, one row per player and stat`, a.lines.every((x, i, l) => !i || Math.abs(l[i - 1].to - l[i - 1].from) >= Math.abs(x.to - x.from)) && new Set(a.lines.map(x => x.player + x.stat)).size === a.lines.length);
  check(`${sp} odds: now is the book's Over price on the board, open differs, points run open to now in time order`, a.odds.every(x => {
    const r = row(x), b = r && r.books.split(',').find(y => y.startsWith(x.book + '|'));
    const t = x.points.map(p => Date.parse(p[0]));
    return r && b && b.split('|')[1].split('/')[0] === x.now && x.open !== x.now && r.line === x.line && x.points.length >= 3 && x.points[0][1] === x.open && x.points[x.points.length - 1][1] === x.now && t.every((v, i) => !i || v > t[i - 1]) && x.points.every(p => PRICE.test(p[1]));
  }));
  check(`${sp} odds: biggest change in the chance first, one row per player and stat`, a.odds.every((x, i, l) => !i || Math.abs(implied(l[i - 1].now) - implied(l[i - 1].open)) >= Math.abs(implied(x.now) - implied(x.open)) - 1e-9) && new Set(a.odds.map(x => x.player + x.stat)).size === a.odds.length);
  check(`${sp} odds: no row is also a line move`, a.odds.every(x => !a.lines.some(l => l.player === x.player && l.stat === x.stat)));
}
for (const sp of ['NBA', 'NHL']) {
  const a = answers[sp];
  check(`${sp}: at least 6 line moves (one down; in the NBA one up too) and 5 odds moves, some paying more, some less`, a.lines.length === 6 && a.lines.some(x => x.to < x.from) && (sp === 'NHL' || a.lines.some(x => x.to > x.from)) && a.odds.length === 5 && a.odds.some(x => implied(x.now) < implied(x.open)) && a.odds.some(x => implied(x.now) > implied(x.open)), `${a.lines.length} lines ${a.odds.length} odds`);
}

console.log(`\n${pass} passed, ${fail} failed`);
stop();
process.exit(fail ? 1 : 0);

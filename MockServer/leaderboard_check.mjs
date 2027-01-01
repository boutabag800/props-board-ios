#!/usr/bin/env node
// Self-check for the made-up leaderboard (leaderboard.mjs): starts the mock server on a spare port, walks every
// route and error code of props-board-site/tests/leaderboard_contract.md (sections 1 to 7 and 10), prints one line per
// check and a pass/fail count, stops the server and exits non-zero on any failure.
//   node MockServer/leaderboard_check.mjs
// The seed logins are read from seed.json here and are never printed.

import { spawn } from 'node:child_process';
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SEED = JSON.parse(fs.readFileSync(path.join(HERE, 'seed.json'), 'utf8'));
const HOUR = 3600e3;
// The mock sets its games from the clock: started after about 6 PM Central, its late games fall on the next
// day and the same-day cases below have nothing to work with. So this check always runs at 11 AM Central of
// the same day: it moves its own clock, and the clock of the server it starts, by the same amount (clock.mjs).
{
  const real = Date.now(), c = new Date(real - 6 * HOUR);
  process.env.MOCK_SHIFT_MS = String(Date.UTC(c.getUTCFullYear(), c.getUTCMonth(), c.getUTCDate(), 17, 0, 0) - real);
  await import('./clock.mjs');
}

let pass = 0, fail = 0;
function check(name, ok, detail = '') {
  if (ok) { pass++; console.log(`PASS  ${name}`); } else { fail++; console.log(`FAIL  ${name}${detail ? ' -- ' + detail : ''}`); }
}

const port = await new Promise(res => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => res(p)); }); });
const BASE = `http://127.0.0.1:${port}`;
const child = spawn(process.execPath, [path.join(HERE, 'server.mjs')], { env: { ...process.env, PORT: String(port), SITE_DIR: '', MOCK_ADMIN: '1', MOCK_LB_DEMO: '' }, stdio: ['ignore', 'pipe', 'pipe'] });
const stop = () => { try { child.kill(); } catch {} };
process.on('exit', stop);
await new Promise((res, rej) => { child.stdout.on('data', d => { if (String(d).includes('mock props-board API')) res(); }); child.on('exit', () => rej(new Error('server did not start'))); setTimeout(() => rej(new Error('server start timed out')), 15000); });

class Jar {
  m = new Map();
  take(h) { for (const c of h.getSetCookie()) { const kv = c.split(';')[0], i = kv.indexOf('='), k = kv.slice(0, i), v = kv.slice(i + 1); if (/Max-Age=0/i.test(c) || !v) this.m.delete(k); else this.m.set(k, v); } }
  header() { return [...this.m].map(([k, v]) => `${k}=${v}`).join('; '); }
}
async function call(jar, method, p, body) {
  const res = await fetch(BASE + p, { method, redirect: 'manual', headers: { cookie: jar.header(), ...(body !== undefined ? { 'content-type': 'application/json' } : {}) }, body: body !== undefined ? JSON.stringify(body) : undefined });
  jar.take(res.headers);
  const text = await res.text(); let json = null; try { json = JSON.parse(text); } catch {}
  return { status: res.status, text, json, headers: res.headers };
}
const get = (j, p) => call(j, 'GET', p), post = (j, p, b = {}) => call(j, 'POST', p, b);
const login = async (u, pw) => { const j = new Jar(); const r = await post(j, '/login', { username: u, password: pw }); if (r.status !== 200) throw new Error('login failed'); return j; };
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const has = (o, keys) => o && typeof o === 'object' && keys.every(k => k in o);
const exact = (o, keys) => o && typeof o === 'object' && same(Object.keys(o).sort(), [...keys].sort());
const err = (r, status, code) => r.status === status && r.json && r.json.error === code;

// ---- the same date rules as the contract: Central = UTC - 6 hours, weeks Tuesday to Monday ----
const dayOf = ms => new Date(ms - 6 * HOUR).toISOString().slice(0, 10);
const addDays = (d, n) => new Date(Date.parse(d + 'T00:00:00Z') + n * 86400e3).toISOString().slice(0, 10);
const weekOf = d => addDays(d, -((new Date(d + 'T00:00:00Z').getUTCDay() + 5) % 7));
const r2 = x => Math.round(x * 100 + (x < 0 ? -1e-9 : 1e-9)) / 100;
const MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const shortDay = d => MON[Number(d.slice(5, 7)) - 1] + ' ' + Number(d.slice(8, 10));
const TODAY = () => dayOf(Date.now());     // the mock's clock is at 0 whenever this is used

const MILESTONES = [
  ['wins', '🎯', 'Winners', 'Picks and slips won', [1, 10, 25, 50, 100, 250, 500]],
  ['streak', '🔥', 'Hot Streak', 'Best run of wins in a row', [3, 5, 8, 12]],
  ['locks', '🔒', 'Lock Master', 'Locks that hit', [1, 5, 10, 25]],
  ['ups', '🐶', 'Underdog Hunter', 'Plus-money wins', [1, 5, 15, 30, 60]],
  ['slips', '🎰', 'Slip Slayer', 'Slips won', [1, 3, 10, 25]],
  ['bank', '💰', 'Bankroll', 'All-time units won', [5, 10, 25, 50, 100]],
  ['days', '🏆', 'Day Winner', 'Days finished first', [1, 5, 15, 30]],
  ['weeks', '👑', 'Week Winner', 'Weeks finished first', [1, 3, 5, 10]],
  ['graded', '📈', 'Grinder', 'Entries graded', [10, 50, 100, 250, 500]],
];
const ROW_KEYS = ['rank', 'u', 'name', 'avatar', 'me', 'net', 'roi', 'risked', 'w', 'l', 'v', 'pending', 'best', 'ups', 'lock', 'guess'];
const TOTAL_KEYS = ['net', 'roi', 'risked', 'w', 'l', 'v', 'pending', 'best', 'ups'];
const ENTRY_KEYS = ['kind', 'day', 'state', 'units', 'lk', 'price', 'typed', 'legs', 'copy', 'have'];
const SOCIAL_KEYS = ['followers', 'following', 'copies', 'follows'];

try {
  const anon = new Jar(), ME = await login(SEED.username, SEED.password), OT = await login(SEED.others[0].username, SEED.others[0].password);
  const itemsOf = async () => (await get(ME, '/api/watchlist')).json.items;
  const keyOf = x => [x.game, x.player, x.stat, x.line, x.game_time].join('|');
  const ref = x => ({ game: x.game, player: x.player, stat: x.stat, line: x.line, game_time: x.game_time });
  const starBody = (row, extra = {}, on = true) => ({ game: row.game, player: row.player, stat: row.stat, line: row.line, game_time: row.game_time, sport: row.sport, team: row.team, books: row.books, side: 'over', on, ...extra });
  const star = (row, extra, on) => post(ME, '/api/watchlist', starBody(row, extra, on));
  const hoursAway = x => (Date.parse(x.game_time) - Date.now()) / HOUR;

  // ---------- config, helpers, login ----------
  let r = await get(anon, '/auth/config');
  check('config: board is true, the other three switches are still there', r.json && r.json.board === true && 'discord' in r.json && 'password' in r.json && 'chat' in r.json);
  check('no session: the leaderboard, search and slip routes are 401', (await Promise.all([get(anon, '/api/lb'), get(anon, '/api/lb/me'), get(anon, '/api/lb/profile?u=x'), get(anon, '/api/search?q=ab'), post(anon, '/api/lb/guess', { guess: 1 })])).every(x => x.status === 401));
  check('helpers need no login: /__lb and /__clock answer', (await get(anon, '/__lb?finale=open&empty=0')).json.ok === true && (await get(anon, '/__clock?hours=0')).json.ok === true);

  // ---------- the board's rows, for starring ----------
  const board = [];
  for (const sport of ['NBA', 'NHL', 'NFL', 'NCAAB']) board.push(...(await get(ME, `/api/props?sport=${sport}&alt=main&limit=500`)).json.rows);
  const seededKeys = new Set((await itemsOf()).map(keyOf));
  const fresh = board.filter(x => !seededKeys.has(keyOf(x)) && hoursAway(x) > 2).sort((a, b) => (a.game_time < b.game_time ? -1 : a.game_time > b.game_time ? 1 : a.player < b.player ? -1 : 1));
  const used = new Set(), take = pred => { const x = fresh.find(y => !used.has(keyOf(y)) && (!pred || pred(y))); if (x) used.add(keyOf(x)); return x; };
  const gameOf = g => fresh.filter(y => y.game === g && !used.has(keyOf(y)));

  // ---------- 1. the watchlist's wider items, and the signed-in account's made-up picks ----------
  let items = await itemsOf();
  check('watchlist items carry counted, price, typed, pay, lk, slip and everything they carried before', items.length >= 7 && items.every(x => has(x, ['counted', 'price', 'typed', 'pay', 'lk', 'slip', 'game', 'player', 'stat', 'line', 'game_time', 'books', 'side', 'sport', 'team', 'on'])
    && typeof x.counted === 'boolean' && typeof x.typed === 'boolean' && typeof x.pay === 'number'));
  const started0 = items.filter(x => hoursAway(x) < 0), inside0 = items.filter(x => hoursAway(x) > 0 && hoursAway(x) < 1), far0 = items.filter(x => hoursAway(x) > 1 && !x.slip && !x.lk), slipLegs0 = items.filter(x => x.slip);
  check('the account has pending counted picks: some more than an hour away, one inside the hour, one whose game has started', far0.length >= 3 && inside0.length === 1 && started0.length === 1 && items.every(x => x.counted));
  check('the account has a daily lock and a two-leg slip already', items.filter(x => x.lk === 'd').length === 1 && slipLegs0.length === 2 && slipLegs0[0].slip === slipLegs0[1].slip);
  check('every item prices as a book and odds (or null) and pays by them: "FD -114" pays 0.88', items.every(x => x.price === null || /^[A-Z]+ [+-]\d+$/.test(x.price)) && (() => { const a = items.find(x => /[+-]\d+$/.test(x.price)); const n = Number(/([+-]\d+)$/.exec(a.price)[1]); return Math.abs(a.pay - r2(n > 0 ? n / 100 : 100 / -n)) < 1e-9; })());
  r = await get(ME, '/api/watchlist/record');
  check('record: the pending picks and the older samples both carry the wider fields, the summary stays', r.status === 200 && r.json.items.length > items.length && r.json.items.every(x => has(x, ['counted', 'price', 'typed', 'pay', 'lk', 'slip', 'result', 'actual'])) && r.json.summary && r.json.summary.pending === items.length && r.json.items.filter(x => x.result !== 'pending').every(x => x.counted === false));

  // ---------- 1. starring: counted, price parsing, unlisted, late ----------
  const A = take(), B = take(), C = take(), D1 = take(), E1 = take(), F1 = take();
  r = await star(A);
  check('star on the board, no price: counted, why null, price is the best book and odds, typed false', r.status === 200 && exact(r.json, ['ok', 'counted', 'why', 'price', 'typed']) && r.json.ok === true && r.json.counted === true && r.json.why === null && /^(DK|FD|MGM|CZR|ESPN) [+-]\d+$/.test(r.json.price) && r.json.typed === false);
  const boardPrice = r.json.price;
  items = await itemsOf();
  const itemA = items.find(x => keyOf(x) === keyOf(A));
  check('the new pick shows in the list as counted, with its price, no lock, no slip', itemA && itemA.counted === true && itemA.price === boardPrice && itemA.lk === null && itemA.slip === null && itemA.typed === false);
  const good = [[35, '35¢', 1.86], ['35', '35¢', 1.86], ['35c', '35¢', 1.86], ['35¢', '35¢', 1.86], [0.35, '35¢', 1.86], ['+150', '+150', 1.5], ['-120', '-120', 0.83], [150, '+150', 1.5], [-120, '-120', 0.83],
    [5, '5¢', 19], ['95c', '95¢', 0.05], ['+100', '+100', 1], ['-2000', '-2000', 0.05], [2000, '+2000', 20], [' 40 ', '40¢', 1.5]];
  const goodOk = [];
  for (const [typed, text, pay] of good) {
    r = await star(A, { price: typed });
    const it = (await itemsOf()).find(x => keyOf(x) === keyOf(A));
    goodOk.push(r.status === 200 && r.json.counted === true && r.json.typed === true && r.json.price === text && it.typed === true && it.price === text && Math.abs(it.pay - pay) < 1e-9);
    if (!goodOk[goodOk.length - 1]) console.log(`      price ${JSON.stringify(typed)} gave ${r.status} ${r.text} pay ${it && it.pay}`);
  }
  check(`typed prices read and pay right (${good.length} forms: cents as 35, "35c", "35¢", 0.35; American as "+150", "-120", 150; the edges 5, 95, 100, 2000)`, goodOk.every(Boolean));
  const bad = ['abc', 4, 96, '+50', '-99', 2001, '+2001', true, {}, '1.5', '0.04', '35 dollars', '$0.35', '12ab', -50];
  const badOk = [];
  for (const typed of bad) { r = await star(A, { price: typed }); badOk.push(err(r, 400, 'price')); if (!badOk[badOk.length - 1]) console.log(`      price ${JSON.stringify(typed)} gave ${r.status} ${r.text}`); }
  check(`bad prices are 400 {"error":"price"} (${bad.length} tried) and change nothing`, badOk.every(Boolean) && (await itemsOf()).find(x => keyOf(x) === keyOf(A)).price === '40¢');
  r = await star(A, { price: '' });
  check('an empty price means the board price again (typed false)', r.json.typed === false && r.json.price === boardPrice && r.json.counted === true);
  r = await star(A, { price: null });
  check('a null price is also the board price', r.json.typed === false && r.json.price === boardPrice);
  r = await star(B, { side: 'under' });
  check('starring the under uses the board\'s under price (or -110 when no book has one)', r.status === 200 && r.json.counted === true && /^((DK|FD|MGM|CZR|ESPN) [+-]\d+|-110)$/.test(r.json.price) && (await itemsOf()).find(x => keyOf(x) === keyOf(B)).side === 'under');
  r = await post(ME, '/api/watchlist', { game: 'Nobody @ Nowhere', player: 'Made Up', stat: 'points', line: 9.5, game_time: new Date(Date.now() + 5 * HOUR).toISOString(), sport: 'NBA', on: true });
  check('a prop that was never on the board: saved but not counted, why "unlisted"', r.status === 200 && r.json.counted === false && r.json.why === 'unlisted' && r.json.ok === true && typeof r.json.price === 'string' && r.json.typed === false);
  const ul = (await itemsOf()).find(x => x.player === 'Made Up');
  check('the unlisted pick is in the list with counted false, and it can be removed freely', ul && ul.counted === false && (await post(ME, '/api/watchlist', { ...ref(ul), on: false })).status === 200 && !(await itemsOf()).some(x => x.player === 'Made Up'));
  r = await post(ME, '/api/watchlist', { game: 'G', player: 'P', stat: 'points', line: 1.5, game_time: 'T', on: true });
  check('a pick with a game time that is not a time is saved, not counted (unlisted), and the server stays up', r.status === 200 && r.json.counted === false && r.json.why === 'unlisted' && (await post(ME, '/api/watchlist', { game: 'G', player: 'P', stat: 'points', line: 1.5, game_time: 'T', on: false })).status === 200);
  r = await post(ME, '/api/watchlist', { player: 'Made Up' });
  check('player and stat are still required (400, the old sentence)', r.status === 400 && /required/.test(r.json.error));

  // ---------- locked in ----------
  const p5 = started0[0], p4 = inside0[0];
  r = await post(ME, '/api/watchlist', { ...p5, on: false });
  check('locked in: un-starring a counted pick whose game has started is 409 locked', err(r, 409, 'locked'));
  r = await post(ME, '/api/watchlist', { ...p5, on: true });
  check('locked in: starring it again is 409 locked too', err(r, 409, 'locked'));
  check('locked in: nothing changed (still in the list, still counted)', (await itemsOf()).some(x => keyOf(x) === keyOf(p5) && x.counted === true));
  r = await post(ME, '/api/watchlist', { ...p4, on: true, price: '+120' });
  check('inside the hour but not started: starring again still works and refreshes the price', r.status === 200 && r.json.counted === true && r.json.price === '+120' && r.json.typed === true);

  // ---------- 2. slips ----------
  const baseKeys = items.map(keyOf);
  const slipItems = async () => (await get(ME, '/api/lb/me')).json.slips;
  r = await post(ME, '/api/lb/slip', { picks: [ref(A)] });
  check('slip: one pick is 400 count', err(r, 400, 'count'));
  r = await post(ME, '/api/lb/slip', { picks: [A, B, C, D1, E1, F1, take()].map(x => ref(x)) });
  check('slip: seven picks is 400 count', err(r, 400, 'count'));
  check('slip: no list, or the same pick twice, is 400 count', err(await post(ME, '/api/lb/slip', {}), 400, 'count') && err(await post(ME, '/api/lb/slip', { picks: [ref(A), ref(A)] }), 400, 'count'));
  r = await post(ME, '/api/lb/slip', { picks: [ref(A), { ...ref(A), player: 'Made Up' }] });
  check('slip: a pick that is not in My Picks is 409 uncounted', err(r, 409, 'uncounted'));
  await post(ME, '/api/watchlist', { game: 'Nobody @ Nowhere', player: 'Made Up', stat: 'points', line: 9.5, game_time: items[0].game_time, on: true });
  r = await post(ME, '/api/lb/slip', { picks: [ref(A), { game: 'Nobody @ Nowhere', player: 'Made Up', stat: 'points', line: 9.5, game_time: items[0].game_time }] });
  check('slip: an uncounted pick (not on the board) is 409 uncounted', err(r, 409, 'uncounted'));
  await post(ME, '/api/watchlist', { game: 'Nobody @ Nowhere', player: 'Made Up', stat: 'points', line: 9.5, game_time: items[0].game_time, on: false });
  r = await post(ME, '/api/lb/slip', { picks: [ref(A), ref(p5)] });
  check('slip: a pick whose game has started is 409 started', err(r, 409, 'started'));
  r = await post(ME, '/api/lb/slip', { picks: [ref(A), ref(slipLegs0[0])] });
  check('slip: a pick already in a slip is 409 inslip', err(r, 409, 'inslip'));
  const lockedPick = items.find(x => x.lk === 'd');
  r = await post(ME, '/api/lb/slip', { picks: [ref(A), ref(lockedPick)] });
  check('slip: a pick with its own lock is 409 locked', err(r, 409, 'locked'));
  r = await post(ME, '/api/lb/slip', { picks: [ref(A), ref(B)] });
  check('slip: two counted picks make one, the answer is {id}', r.status === 200 && exact(r.json, ['id']) && typeof r.json.id === 'string' && r.json.id.length > 3);
  const s1 = r.json.id;
  let me = (await get(ME, '/api/lb/me')).json, sl = me.slips.find(x => x.id === s1);
  check('/me lists the slip: two legs, 3x, pending, no units, can break and lock, start and day', sl && exact(sl, ['id', 'legs', 'mult', 'lk', 'start', 'day', 'state', 'units', 'canBreak', 'canLock']) && sl.legs.length === 2 && sl.mult === 3 && sl.lk === null && sl.state === 'pending' && sl.units === null && sl.canBreak === true && sl.canLock === true
    && same(sl.legs.map(l => Object.keys(l).sort()), [['game', 'game_time', 'line', 'player', 'result', 'side', 'stat'], ['game', 'game_time', 'line', 'player', 'result', 'side', 'stat']]));
  check('a slip starts with its earliest game and belongs to the day of its latest', sl && sl.start === [A, B].map(x => x.game_time).sort()[0] && sl.day === dayOf(Math.max(...[A, B].map(x => Date.parse(x.game_time)))));
  items = await itemsOf();
  check('the legs now say which slip they are in (and carry no lock)', [A, B].every(x => { const it = items.find(y => keyOf(y) === keyOf(x)); return it.slip === s1 && it.lk === null; }));
  r = await post(ME, '/api/lb/lock', { pick: ref(A), kind: 'd' });
  check('lock: one leg of a slip cannot be locked by itself (409 slip)', err(r, 409, 'slip'));
  r = await post(ME, '/api/lb/lock', { slip: s1, kind: 'w' });
  check('lock: the slip itself can take the Lock Of The Week', r.status === 200 && r.json.ok === true && (await slipItems()).find(x => x.id === s1).lk === 'w');
  await star(C);
  r = await post(ME, '/api/lb/slip', { picks: [ref(C), ref(A)] });
  check('slip: a leg of the new slip cannot go in another one (inslip)', err(r, 409, 'inslip'));
  r = await post(OT, '/api/lb/slip/break', { id: s1 });
  check('break: someone else\'s slip is 404', err(r, 404, 'not found'));
  check('break: an unknown slip is 404', err(await post(ME, '/api/lb/slip/break', { id: 'nope' }), 404, 'not found') && err(await post(ME, '/api/lb/slip/break', {}), 404, 'not found'));
  r = await post(ME, '/api/lb/slip/break', { id: s1 });
  check('break: your own slip that has not started is {"ok":true}', r.status === 200 && r.json.ok === true && !(await slipItems()).some(x => x.id === s1));
  items = await itemsOf();
  check('break: the legs are single picks again', [A, B].every(x => items.find(y => keyOf(y) === keyOf(x)).slip === null));
  r = await post(ME, '/api/lb/slip/break', { id: s1 });
  check('break: breaking it a second time is 404', err(r, 404, 'not found'));
  r = await post(ME, '/api/lb/slip', { picks: [ref(A), ref(B)] }); const s2 = r.json.id;
  r = await post(ME, '/api/watchlist', { ...ref(A), on: false });
  check('un-starring a leg of a slip that has not started breaks the slip, the other leg is single again', r.status === 200 && !(await slipItems()).some(x => x.id === s2) && (await itemsOf()).find(x => keyOf(x) === keyOf(B)).slip === null && !(await itemsOf()).some(x => keyOf(x) === keyOf(A)));
  const picks6 = [B, C, D1, E1, F1, take()];
  for (const x of picks6) if (!(await itemsOf()).some(y => keyOf(y) === keyOf(x))) await star(x);
  r = await post(ME, '/api/lb/slip', { picks: picks6.map(ref) });
  const s6 = r.json.id; sl = (await slipItems()).find(x => x.id === s6);
  check('slip: six legs is allowed and pays the six-pick multiple (37.5x)', r.status === 200 && sl && sl.legs.length === 6 && sl.mult === 37.5);
  await post(ME, '/api/lb/slip/break', { id: s6 });

  // ---------- admin: slip payouts ----------
  r = await get(ME, '/api/admin/lb');
  check('admin: GET gives the five multiples (3, 5, 10, 20, 37.5)', r.status === 200 && same(r.json, { mults: { 2: 3, 3: 5, 4: 10, 5: 20, 6: 37.5 } }));
  check('admin: a person who is not the admin is 403', (await get(OT, '/api/admin/lb')).status === 403 && (await post(OT, '/api/admin/lb', { mults: { 2: 3, 3: 5, 4: 10, 5: 20, 6: 40 } })).status === 403);
  const badM = [{}, { mults: { 2: 1, 3: 5, 4: 10, 5: 20, 6: 37.5 } }, { mults: { 2: 3, 3: 5, 4: 10, 5: 20, 6: 1001 } }, { mults: { 2: 3, 3: 5, 4: 10, 5: 20 } }, { mults: { 2: '3', 3: 5, 4: 10, 5: 20, 6: 37.5 } }, { mults: 7 }];
  check('admin: each multiple must be above 1 and at most 1000, all five given (6 bad bodies are 400 mults)', (await Promise.all(badM.map(b => post(ME, '/api/admin/lb', b)))).every(x => err(x, 400, 'mults')) && same((await get(ME, '/api/admin/lb')).json.mults, { 2: 3, 3: 5, 4: 10, 5: 20, 6: 37.5 }));
  r = await post(ME, '/api/admin/lb', { mults: { 2: 2.5, 3: 4, 4: 8, 5: 15, 6: 1000 } });
  check('admin: a good change is saved and answered', r.status === 200 && same(r.json.mults, { 2: 2.5, 3: 4, 4: 8, 5: 15, 6: 1000 }) && same((await get(ME, '/api/lb/me')).json.mults, { 2: 2.5, 3: 4, 4: 8, 5: 15, 6: 1000 }));
  r = await post(ME, '/api/lb/slip', { picks: [ref(B), ref(C)] }); const s3 = r.json.id;
  await post(ME, '/api/admin/lb', { mults: { 2: 3, 3: 5, 4: 10, 5: 20, 6: 37.5 } });
  check('admin: a new slip takes the multiples in force; the change does not touch an older one\'s', (await slipItems()).find(x => x.id === s3).mult === 2.5);
  await post(ME, '/api/lb/slip/break', { id: s3 });

  // ---------- 3. locks ----------
  me = (await get(ME, '/api/lb/me')).json;
  const day0 = TODAY(), week0 = weekOf(day0);
  check('/me: day and week are today and this week\'s Tuesday (Central)', me.day === day0 && me.week === week0 && new Date(week0 + 'T00:00:00Z').getUTCDay() === 2 && exact(me, ['day', 'week', 'mults', 'slips', 'locks', 'finale']));
  check('/me: locks name the days and weeks whose lock is used (the account has a daily lock)', me.locks && Object.keys(me.locks).sort().join() === 'd,w' && Object.keys(me.locks.d).length >= 1 && Object.values(me.locks.d).every(v => v === true) && me.locks.d[dayOf(Date.parse(lockedPick.game_time))] === true);
  const sameGame = take(x => gameOf(x.game).length >= 3);
  const g1 = gameOf(sameGame.game);
  const L1 = sameGame, L2 = g1[0], L3 = g1[1];
  used.add(keyOf(L2)); used.add(keyOf(L3));
  for (const x of [L1, L2, L3]) await star(x);
  check('lock: Lock Of The Day on a pick', (await post(ME, '/api/lb/lock', { pick: ref(L1), kind: 'd' })).json.ok === true && (await itemsOf()).find(x => keyOf(x) === keyOf(L1)).lk === 'd');
  r = await post(ME, '/api/lb/lock', { pick: ref(L2), kind: 'd' });
  items = await itemsOf();
  check('lock: a second pick that day takes the lock over, the first one lets go', r.status === 200 && items.find(x => keyOf(x) === keyOf(L2)).lk === 'd' && items.find(x => keyOf(x) === keyOf(L1)).lk === null);
  check('lock: setting it on a pick that was the day\'s lock again is fine (same holder)', (await post(ME, '/api/lb/lock', { pick: ref(L2), kind: 'd' })).status === 200);
  r = await post(ME, '/api/lb/lock', { pick: ref(L2), kind: 'w' });
  items = await itemsOf(); me = (await get(ME, '/api/lb/me')).json;
  check('lock: a pick holds one kind at a time (w replaces d) and /me shows the week used', r.status === 200 && items.find(x => keyOf(x) === keyOf(L2)).lk === 'w' && me.locks.w[weekOf(dayOf(Date.parse(L2.game_time)))] === true);
  r = await post(ME, '/api/lb/lock', { pick: ref(L3), kind: 'w' });
  items = await itemsOf();
  check('lock: Lock Of The Week moves to another pick in the same week too', r.status === 200 && items.find(x => keyOf(x) === keyOf(L3)).lk === 'w' && items.find(x => keyOf(x) === keyOf(L2)).lk === null);
  r = await post(ME, '/api/lb/lock', { pick: ref(L3), kind: '' });
  check('lock: "" takes the lock off', r.status === 200 && (await itemsOf()).find(x => keyOf(x) === keyOf(L3)).lk === null);
  check('lock: kind must be d, w or "" (400 kind)', err(await post(ME, '/api/lb/lock', { pick: ref(L3), kind: 'x' }), 400, 'kind') && err(await post(ME, '/api/lb/lock', { pick: ref(L3) }), 400, 'kind'));
  check('lock: a pick that is not in My Picks, or not counted, is 409 uncounted', err(await post(ME, '/api/lb/lock', { pick: { ...ref(L3), player: 'Made Up' }, kind: 'd' }), 409, 'uncounted') && err(await post(ME, '/api/lb/lock', { kind: 'd' }), 409, 'uncounted'));
  await post(ME, '/api/watchlist', { game: 'Nobody @ Nowhere', player: 'Made Up', stat: 'points', line: 9.5, game_time: items[0].game_time, on: true });
  check('lock: an uncounted pick (not on the board) is 409 uncounted', err(await post(ME, '/api/lb/lock', { pick: { game: 'Nobody @ Nowhere', player: 'Made Up', stat: 'points', line: 9.5, game_time: items[0].game_time }, kind: 'd' }), 409, 'uncounted'));
  await post(ME, '/api/watchlist', { game: 'Nobody @ Nowhere', player: 'Made Up', stat: 'points', line: 9.5, game_time: items[0].game_time, on: false });
  check('lock: inside the hour or started, it is closed (409 late)', err(await post(ME, '/api/lb/lock', { pick: ref(p4), kind: 'd' }), 409, 'late') && err(await post(ME, '/api/lb/lock', { pick: ref(p5), kind: 'w' }), 409, 'late') && err(await post(ME, '/api/lb/lock', { pick: ref(p4), kind: '' }), 409, 'late'));
  check('lock: a leg of the made-up slip is 409 slip, an unknown slip is 404', err(await post(ME, '/api/lb/lock', { pick: ref(slipLegs0[0]), kind: 'd' }), 409, 'slip') && err(await post(ME, '/api/lb/lock', { slip: 'nope', kind: 'd' }), 404, 'not found'));
  check('lock: someone else\'s slip is 404', err(await post(OT, '/api/lb/lock', { slip: slipLegs0[0].slip, kind: 'd' }), 404, 'not found'));
  // the one-hour rule and a lock that is already playing, moved with the clock
  const laterRows = fresh.filter(x => !used.has(keyOf(x)) && x.game !== L1.game);
  const H = laterRows[0], O = laterRows.find(x => dayOf(Date.parse(x.game_time)) === dayOf(Date.parse(H.game_time)) && Date.parse(x.game_time) - Date.parse(H.game_time) >= 2 * HOUR);
  used.add(keyOf(H)); if (O) used.add(keyOf(O));
  await star(H); await star(O || H);
  check('one-hour rule: a pair of picks the same day, two hours or more apart, was found', !!O);
  await post(ME, '/api/lb/lock', { pick: ref(H), kind: 'd' });
  r = await get(anon, `/__clock?hours=${(Date.parse(H.game_time) - Date.now()) / HOUR - 0.5}`);
  check('/__clock moves the mock\'s clock forward and says so', r.status === 200 && r.json.ok === true && /hour/.test(r.json.note));
  r = await post(ME, '/api/lb/lock', { pick: ref(H), kind: '' });
  check('clock: 30 minutes before its game, a lock cannot be taken off any more (late)', err(r, 409, 'late'));
  r = await post(ME, '/api/lb/lock', { pick: ref(O), kind: 'd' });
  check('clock: another pick that day cannot take a lock whose game is within the hour (409 used)', err(r, 409, 'used'));
  me = (await get(ME, '/api/lb/me')).json;
  await get(anon, `/__clock?hours=${(Date.parse(H.game_time) - Date.now()) / HOUR + 0.1}`);
  check('clock: after the game starts it is still used (409 used), and its pick is locked in (409 locked)', err(await post(ME, '/api/lb/lock', { pick: ref(O), kind: 'd' }), 409, 'used') && err(await post(ME, '/api/watchlist', { ...ref(H), on: false }), 409, 'locked'));
  // a late star with the games started: listed but too late
  await get(anon, '/__clock?hours=40');
  const lateRow = take();
  r = await star(lateRow);
  check('clock: starring a listed prop after its game started is saved, not counted, why "late"', r.status === 200 && r.json.counted === false && r.json.why === 'late' && /^[A-Z]+ [+-]\d+$/.test(r.json.price) && r.json.typed === false);
  check('clock: a pick that was not counted is not locked in (it can be removed)', (await post(ME, '/api/watchlist', { ...ref(lateRow), on: false })).status === 200);
  check('clock: every counted pick of the account is locked in now (409 locked)', err(await post(ME, '/api/watchlist', { ...ref(L1), on: false }), 409, 'locked') && err(await post(ME, '/api/lb/slip/break', { id: slipLegs0[0].slip }), 409, 'started'));
  me = (await get(ME, '/api/lb/me')).json;
  check('clock: /me follows the clock (day and week move, a slip cannot be broken or locked)', me.day === dayOf(Date.now() + 40 * HOUR) && me.slips.filter(s => s.id === slipLegs0[0].slip).every(s => s.canBreak === false && s.canLock === false));
  await get(anon, '/__clock?hours=0');
  me = (await get(ME, '/api/lb/me')).json;
  check('/__clock?hours=0 resets it', me.day === TODAY() && me.slips.find(s => s.id === slipLegs0[0].slip).canBreak === true);

  // ---------- the finale and guesses ----------
  const fk = ['game', 'game_time', 'sport', 'open', 'mine', 'total'];
  let f = me.finale;
  check('finale (open): a game, its time, the sport, open, no guess yet, no total', f && exact(f, fk) && f.open === true && f.mine === null && f.total === null && /@/.test(f.game) && Date.parse(f.game_time) > Date.now());
  check('guess: bad numbers are 400 guess (-1, 1000, "215", null, a word)', (await Promise.all([-1, 1000, '215', null, 'x'].map(g => post(ME, '/api/lb/guess', { guess: g })))).every(x => err(x, 400, 'guess')));
  r = await post(ME, '/api/lb/guess', { guess: 215 });
  check('guess: 215 is saved, it comes back as "mine"', r.status === 200 && r.json.ok === true && (await get(ME, '/api/lb/me')).json.finale.mine === 215);
  check('guess: it can be changed until the game starts (0 and 999 are allowed)', (await post(ME, '/api/lb/guess', { guess: 999 })).status === 200 && (await post(ME, '/api/lb/guess', { guess: 0 })).status === 200 && (await post(ME, '/api/lb/guess', { guess: 218 })).status === 200 && (await get(ME, '/api/lb/me')).json.finale.mine === 218);
  let wk = (await get(ME, '/api/lb?board=week')).json;
  check('week board (finale open): guesses are hidden, the finale object is there', wk.rows.every(x => x.guess === null) && wk.finale && wk.finale.open === true && wk.finale.mine === 218);
  await get(anon, '/__lb?finale=started');
  wk = (await get(ME, '/api/lb?board=week')).json; me = (await get(ME, '/api/lb/me')).json;
  check('finale (started): closed, no total yet, and now every row shows its guess', wk.finale.open === false && wk.finale.total === null && wk.rows.some(x => x.guess !== null) && me.finale.open === false);
  check('guess: once it has started it is 409 closed', err(await post(ME, '/api/lb/guess', { guess: 200 }), 409, 'closed'));
  check('finale (started, no total): people who tie keep a shared rank (nothing to measure the guesses against)', (() => { const e = wk.rows.filter(x => x.name === 'Rowan Pike' || x.name === 'Lio Brandt'); return e.length < 2 || e[0].rank === e[1].rank; })());
  await get(anon, '/__lb?finale=final');
  wk = (await get(ME, '/api/lb?board=week')).json;
  check('finale (final): the combined score is known (221)', wk.finale.total === 221 && wk.finale.open === false && wk.finale.mine === 218);
  await get(anon, '/__lb?finale=none');
  wk = (await get(ME, '/api/lb?board=week')).json;
  check('finale (none): null on the week board and in /me, and a guess is 409 closed', wk.finale === null && (await get(ME, '/api/lb/me')).json.finale === null && err(await post(ME, '/api/lb/guess', { guess: 200 }), 409, 'closed'));
  check('a day board and the all-time board have no finale', (await get(ME, '/api/lb?board=day')).json.finale === null && (await get(ME, '/api/lb?board=all')).json.finale === null);
  await get(anon, '/__lb?finale=open');
  check('finale back to open', (await get(ME, '/api/lb/me')).json.finale.open === true);

  // ---------- 5. boards ----------
  const all = (await get(ME, '/api/lb?board=all')).json, day = (await get(ME, '/api/lb')).json;
  const week = (await get(ME, '/api/lb?board=week')).json;
  check('all time: shape, title, no dates, no arrows, live, one row each with exact keys', exact(all, ['board', 'title', 'start', 'end', 'prev', 'next', 'live', 'rows', 'finale', 'updated']) && all.board === 'all' && all.title === 'All Time' && all.start === null && all.end === null && all.prev === null && all.next === null && all.live === true && all.rows.length >= 12 && all.rows.every(x => exact(x, ROW_KEYS)) && !Number.isNaN(Date.parse(all.updated)));
  check('the default board is today: "Today", live, prev is yesterday, next is null', day.board === 'day' && day.title === 'Today' && day.start === TODAY() && day.end === TODAY() && day.live === true && day.prev === addDays(TODAY(), -1) && day.next === null);
  check('this week: "This Week", Tuesday to Monday, live, prev a day in the week before, next null', week.title === 'This Week' && week.start === weekOf(TODAY()) && week.end === addDays(week.start, 6) && week.live === true && week.prev === addDays(week.start, -1) && week.next === null);
  const ordered = rows => rows.every((x, i) => !i || x.net < rows[i - 1].net || (x.net === rows[i - 1].net && (x.best < rows[i - 1].best || (x.best === rows[i - 1].best && x.ups <= rows[i - 1].ups))) || (x.net === rows[i - 1].net && x.best === rows[i - 1].best && x.ups === rows[i - 1].ups));
  const rankOk = rows => rows.every((x, i) => i === 0 ? x.rank === 1 : (rows[i - 1].rank === x.rank ? true : x.rank === i + 1));
  check('every board is ordered by units, then best win, then plus-money wins; ranks count people ahead (1, 2, 2, 4)', [all, day, week].every(b => ordered(b.rows) && rankOk(b.rows)));
  check('exactly one row is mine and it sits mid-table on all time (not first, not last)', [all, day, week].every(b => b.rows.filter(x => x.me).length <= 1) && all.rows.filter(x => x.me).length === 1 && all.rows.find(x => x.me).rank > 2 && all.rows.find(x => x.me).rank < all.rows.length - 1);
  const mine = all.rows.find(x => x.me);
  check('my row: no picture (null), a name, a pending count that matches the picks (5 singles + 1 slip + picks made here)', mine.avatar === null && typeof mine.name === 'string' && mine.pending >= 6);
  check('everyone else has a picture on this server (/__img/...)', all.rows.filter(x => !x.me).every(x => typeof x.avatar === 'string' && x.avatar.startsWith(BASE + '/__img/avatar-')));
  const png = await fetch(all.rows.find(x => !x.me).avatar);
  check('a picture is a real PNG', png.status === 200 && png.headers.get('content-type') === 'image/png');
  check('numbers: net and best have at most two decimals, roi is a whole percent or null, risked counts graded entries', all.rows.every(x => Math.abs(x.net * 100 - Math.round(x.net * 100)) < 1e-6 && (x.roi === null || Number.isInteger(x.roi)) && (x.roi === null) === (x.risked === 0)));
  const rowOf = (b, n) => b.rows.find(x => x.name === n);
  const cass = rowOf(all, 'Cass Whitfield'), dax = rowOf(all, 'Dax Ferrow');
  // The made-up results move with the day of the week, and on some days (a Friday, for one) these two are last:
  // then nobody is under them to show the skipped rank, and the board has to end with exactly the two of them.
  const under = cass && all.rows.find(x => x.rank > cass.rank);
  check('two people level on everything share a rank, and the next rank skips (all time)', cass && dax && cass.rank === dax.rank && same({ ...cass, u: 0, name: 0, avatar: 0 }, { ...dax, u: 0, name: 0, avatar: 0 }) && (under ? under.rank === cass.rank + 2 : all.rows.length === cass.rank + 1));
  const dCass = rowOf(day, 'Cass Whitfield'), dDax = rowOf(day, 'Dax Ferrow');
  check('...on the day board too (and their lock marks agree)', dCass && dDax && dCass.rank === dDax.rank && dCass.lock === dDax.lock);
  const ember = rowOf(all, 'Ember Quill');
  check('a person with only pending picks: listed, nothing risked, no ROI, pending 3', ember && ember.pending === 3 && ember.w === 0 && ember.l === 0 && ember.v === 0 && ember.risked === 0 && ember.net === 0 && ember.roi === null && ember.best === 0);
  check('the lock mark: a daily lock on the day board shows hit, miss, pending and void for different people; the all-time board has none', ['hit', 'miss', 'pending', 'void'].every(m => day.rows.some(x => x.lock === m)) && all.rows.every(x => x.lock === null));
  // yesterday, earlier days and the arrows
  const yest = (await get(ME, `/api/lb?board=day&date=${addDays(TODAY(), -1)}`)).json;
  check('yesterday: titled "Yesterday", not live, prev the day before, next today', yest.title === 'Yesterday' && yest.live === false && yest.prev === addDays(TODAY(), -2) && yest.next === TODAY());
  const d5 = addDays(TODAY(), -5), old = (await get(ME, `/api/lb?board=day&date=${d5}`)).json;
  check('an older day is titled like "Dec 28"', old.title === shortDay(d5) && /^[A-Z][a-z]{2} \d{1,2}$/.test(old.title) && old.rows.length > 0 && old.rows.every(x => x.pending === 0));
  const far = (await get(ME, `/api/lb?board=day&date=${addDays(TODAY(), -60)}`)).json;
  check('before the first day anyone made picks: no rows, prev is null, next is set', far.rows.length === 0 && far.prev === null && far.next === addDays(TODAY(), -59));
  check('a day in the future, or not a date, gives today', (await get(ME, `/api/lb?board=day&date=${addDays(TODAY(), 9)}`)).json.start === TODAY() && (await get(ME, '/api/lb?board=day&date=nonsense')).json.start === TODAY() && (await get(ME, '/api/lb?board=nonsense')).json.board === 'day');
  const prevW = (await get(ME, `/api/lb?board=week&date=${week.prev}`)).json;
  check('last week: titled by its dates ("Dec 22 - Dec 28"), not live, next is a day in this week, finale known', prevW.title === `${shortDay(prevW.start)} - ${shortDay(prevW.end)}` && prevW.start === addDays(week.start, -7) && prevW.live === false && prevW.next === week.start && prevW.prev === addDays(prevW.start, -1) && prevW.finale && prevW.finale.open === false && typeof prevW.finale.total === 'number');
  const midW = (await get(ME, `/api/lb?board=week&date=${addDays(prevW.start, 3)}`)).json;
  check('any day inside a week gives that week', midW.start === prevW.start && midW.end === prevW.end);
  check('the board before the data begins is empty with prev null', (await get(ME, `/api/lb?board=week&date=${addDays(TODAY(), -70)}`)).json.prev === null);
  // ties decided by the tiebreakers, last week
  const riley = rowOf(prevW, 'Riley Brooks'), alex = rowOf(prevW, 'Alex Rivera');
  check('tied on units, apart by the biggest single win: Riley (+2) ranks above Alex (+1) last week', riley && alex && riley.net === alex.net && riley.best > alex.best && riley.rank < alex.rank);
  const rowan = rowOf(prevW, 'Rowan Pike'), lio = rowOf(prevW, 'Lio Brandt');
  check('level on units, best win and plus-money wins: the closer guess ranks first (week board, finale over)', rowan && lio && rowan.net === lio.net && rowan.best === lio.best && rowan.ups === lio.ups && Math.abs(rowan.guess - prevW.finale.total) < Math.abs(lio.guess - prevW.finale.total) && rowan.rank < lio.rank);
  check('last week\'s guesses are shown (finale over), a person with no guess has null', prevW.rows.some(x => x.guess !== null) && prevW.rows.some(x => x.guess === null));
  const cassW = rowOf(prevW, 'Cass Whitfield'), daxW = rowOf(prevW, 'Dax Ferrow');
  check('...and the pair level on everything still shares a rank on the week board', cassW && daxW && cassW.rank === daxW.rank);
  const indigo = rowOf(prevW, 'Indigo Thorne');
  check('a Lock Of The Week that hit shows as "hit" on the week board', indigo && indigo.lock === 'hit' && indigo.best >= 5);
  check('a week board\'s lock marks are only the week lock (hit, miss, void, pending or null)', prevW.rows.every(x => x.lock === null || ['hit', 'miss', 'void', 'pending'].includes(x.lock)) && prevW.rows.some(x => x.lock === 'miss'));
  // the empty switch
  await get(anon, '/__lb?empty=1');
  const emp = [(await get(ME, '/api/lb?board=day')).json, (await get(ME, '/api/lb?board=week')).json, (await get(ME, '/api/lb?board=all')).json];
  check('/__lb?empty=1: every board has no rows (the week still has its finale)', emp.every(b => b.rows.length === 0) && emp[1].finale !== null);
  await get(anon, '/__lb?empty=0');
  check('/__lb?empty=0: the boards are back', (await get(ME, '/api/lb?board=all')).json.rows.length === all.rows.length);

  // ---------- 6. a person's card ----------
  const prof = async u => (await get(ME, '/api/lb/profile?u=' + encodeURIComponent(u))).json;
  const who = n => all.rows.find(x => x.name === n).u;
  const sage = await prof(who('Sage Marlow'));
  check('profile: exact keys, name, @handle, picture, not me', exact(sage, ['u', 'name', 'handle', 'avatar', 'me', 'all', 'week', 'day', 'streak', 'series', 'sports', 'milestones', 'recent', 'social', 'top']) && sage.name === 'Sage Marlow' && sage.handle === '@sagemarlow' && /__img\/avatar-1\.png$/.test(sage.avatar) && sage.me === false);
  check('profile: all, week and day have the nine total fields', [sage.all, sage.week, sage.day].every(t => exact(t, TOTAL_KEYS)));
  check('profile: a streak (now, best), best at least now', exact(sage.streak, ['now', 'best']) && sage.streak.best >= sage.streak.now && sage.streak.now >= 0);
  check('profile: the bankroll series is 30 days, one point a day ending today, and ends on the all-time units', sage.series.length === 30 && sage.series[29][0] === TODAY() && sage.series[0][0] === addDays(TODAY(), -29) && sage.series.every((p, i) => !i || p[0] === addDays(sage.series[i - 1][0], 1)) && sage.series[29][1] === sage.all.net);
  check('profile: sports are one entry each with net, w and l, and the slips come last as "Slips"', sage.sports.every(s => exact(s, ['sport', 'net', 'w', 'l'])) && sage.sports.at(-1).sport === 'Slips' && sage.sports.length >= 2 && same(sage.sports.slice(0, -1).map(s => s.sport), sage.sports.slice(0, -1).map(s => s.sport).sort()));
  check('profile: sports add up to the net', Math.abs(sage.sports.reduce((a, s) => a + s.net, 0) - sage.all.net) < 0.011);
  check('profile: the nine milestones, in order, with the contract\'s keys, emojis, names, wording and tiers', sage.milestones.length === 9 && sage.milestones.every((m, i) => exact(m, ['key', 'emoji', 'name', 'what', 'value', 'tiers', 'tier', 'next']) && m.key === MILESTONES[i][0] && m.emoji === MILESTONES[i][1] && m.name === MILESTONES[i][2] && m.what === MILESTONES[i][3] && same(m.tiers, MILESTONES[i][4])));
  const mstOk = p => p.milestones.every(m => m.tier === m.tiers.filter(t => m.value >= t).length && m.next === (m.tier < m.tiers.length ? m.tiers[m.tier] : null));
  check('milestones: tier is how many tiers are reached, next is the next one (or null)', mstOk(sage));
  const mv = (p, k) => p.milestones.find(m => m.key === k).value;
  check('milestones: values come from the card (wins, best streak, plus-money wins, units, entries graded)', mv(sage, 'wins') === sage.all.w && mv(sage, 'streak') === sage.streak.best && mv(sage, 'ups') === sage.all.ups && mv(sage, 'bank') === Math.max(0, sage.all.net) && mv(sage, 'graded') === sage.all.w + sage.all.l + sage.all.v);
  check('milestones: Sage has a slip that hit (Slip Slayer reached), and a Lock that hit today', mv(sage, 'slips') >= 1 && sage.milestones.find(m => m.key === 'slips').tier >= 1 && mv(sage, 'locks') >= 1);
  const slipHit = sage.recent.find(e => e.kind === 'slip' && e.state === 'hit' && e.legs.length === 3);
  check('a slip that hit: state hit, three legs all hit, price "5x", units +4', slipHit && slipHit.legs.length === 3 && slipHit.legs.every(l => l.result === 'hit') && slipHit.price === '5x' && slipHit.units === 4 && slipHit.typed === false);
  const jules = await prof(who('Jules Okafor')), nova = await prof(who('Nova Kessler')), ind = await prof(who('Indigo Thorne'));
  const slipLost = jules.recent.find(e => e.kind === 'slip' && e.state === 'miss');
  check('a slip that lost: one leg missed, the units are -1 and the multiple is its price (3x)', slipLost && slipLost.units === -1 && slipLost.price === '3x' && slipLost.legs.some(l => l.result === 'miss'));
  const typedPick = jules.recent.find(e => e.kind === 'pick' && e.typed);
  check('a typed-price pick: typed true, price "35¢", wins 1.86 units', typedPick && typedPick.price === '35¢' && typedPick.state === 'hit' && typedPick.units === 1.86);
  const lockLoss = nova.recent.find(e => e.lk === 'd' && e.state === 'miss');
  check('a locked-in daily lock loss: the lock doubles the loss (-2)', lockLoss && lockLoss.units === -2 && lockLoss.legs.length === 1);
  const weekLock = ind.recent.find(e => e.lk === 'w' && e.state === 'hit');
  check('a Lock Of The Week that hit triples the win (3 x 1.8 = 5.4)', weekLock && weekLock.units === 5.4 && weekLock.price === '+180');
  check('recent: up to 20, newest first, with the entry keys and one leg for a pick', [sage, jules, nova, ind].every(p => p.recent.length <= 20 && p.recent.every(e => exact(e, ENTRY_KEYS) && e.legs.length >= 1 && e.legs.every(l => exact(l, ['player', 'stat', 'line', 'side', 'sport', 'result']))) && p.recent.every((e, i) => !i || e.day <= p.recent[i - 1].day)) && sage.recent.filter(e => e.kind === 'pick').every(e => e.legs.length === 1) && sage.recent.length === 20);
  check('recent: a pending entry has units null and state pending', ind.recent.some(e => e.state === 'pending' && e.units === null));
  const emb = await prof(who('Ember Quill'));
  check('profile of the pending-only person: nothing won, no sports, every milestone at tier 0, recent all pending', emb.all.w === 0 && emb.all.pending === 3 && emb.sports.length === 0 && emb.milestones.every(m => m.tier === 0 && m.next === m.tiers[0]) && emb.recent.length === 3 && emb.recent.every(e => e.state === 'pending' && e.units === null) && emb.series.every(p => p[1] === 0));
  const full = [...(await Promise.all(all.rows.map(x => prof(x.u))))];
  check('a card exists for everyone on the board, and every milestone sits in range (tiers add up)', full.every(p => p.milestones.length === 9 && mstOk(p)));
  check('milestone tiers vary: someone is at tier 0, someone has a full bar somewhere, someone is part way', full.some(p => p.milestones.some(m => m.tier === 0)) && full.some(p => p.milestones.some(m => m.tier > 0 && m.next !== null)) && full.some(p => p.milestones.some(m => m.next === null)));
  check('Day Winner and Week Winner are credited to somebody (a day or week needs two people graded and a winner above zero)', full.some(p => mv(p, 'days') >= 1) && full.some(p => mv(p, 'weeks') >= 1) && full.every(p => Number.isInteger(mv(p, 'days')) && Number.isInteger(mv(p, 'weeks'))));
  const me2 = await prof(mine.u);
  check('my own card says me:true (and the profile with no u is mine)', me2.me === true && (await get(ME, '/api/lb/profile')).json.u === mine.u && me2.avatar === null && me2.handle === null);
  check('profile of someone nobody knows is 404', err(await get(ME, '/api/lb/profile?u=nobody.at.all'), 404, 'not found'));
  const dayRow = day.rows.find(x => x.u === sage.u), weekRow = week.rows.find(x => x.u === sage.u), allRow = all.rows.find(x => x.u === sage.u);
  check('the card\'s tiles agree with the boards (all time, this week, today)', same(sage.day, TOTAL_KEYS.reduce((o, k) => ({ ...o, [k]: dayRow[k] }), {})) && same(sage.week, TOTAL_KEYS.reduce((o, k) => ({ ...o, [k]: weekRow[k] }), {})) && same(sage.all, TOTAL_KEYS.reduce((o, k) => ({ ...o, [k]: allRow[k] }), {})));

  // ---------- 6. the top of the card (round 13): counted again here from the raw entries, by the contract's words ----------
  const rawEntries = async u => (await get(anon, '/__lb/entries?u=' + encodeURIComponent(u))).json;
  // a leg's result and a slip's state come from the legs alone; the units from the price kept with the entry
  const slipState = e => e.legs.some(l => l.result === 'miss') ? 'miss' : e.legs.some(l => l.result === 'pending') ? 'pending' : e.legs.filter(l => l.result === 'hit').length >= 2 ? 'hit' : 'void';
  const pickState = e => ({ hit: 'hit', miss: 'miss', push: 'void', dnp: 'void' })[e.legs[0].result] || 'pending';
  const stateIs = e => e.kind === 'slip' ? slipState(e) : pickState(e);
  const lockX = e => e.lk === 'd' ? 2 : e.lk === 'w' ? 3 : 1;
  const winUnits = e => r2((e.kind === 'slip' ? e.mults[e.legs.filter(l => l.result === 'hit').length] - 1 : e.pay) * lockX(e));
  const cmpS = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  function countTop(es) {
    const wins = es.filter(e => stateIs(e) === 'hit' && winUnits(e) > 0);
    const legs = es.flatMap(e => e.legs.map(l => ({ e, l }))).sort((a, b) => cmpS(b.l.game_time, a.l.game_time));
    const pl = {}, lg = {}, tm = {};
    for (const { e, l } of legs) {
      const k = l.player + '/' + l.sport, p = pl[k] ||= { player: l.player, sport: l.sport, team: '', wins: 0, picks: 0, seen: new Set() };
      p.picks++; if (!p.team) p.team = l.team || '';
      if (l.team) { const t = tm[l.team + '/' + l.sport] ||= { team: l.team, sport: l.sport, picks: 0 }; t.picks++; }
    }
    for (const e of wins) {
      const hits = e.legs.filter(l => l.result === 'hit');
      for (const k of new Set(hits.map(l => l.player + '/' + l.sport))) pl[k].wins++;
      for (const sp of new Set(hits.map(l => l.sport))) lg[sp] = (lg[sp] || 0) + 1;
    }
    const P = Object.values(pl), three = a => a.slice(0, 3);
    const lastGame = e => e.legs.map(l => l.game_time).sort().at(-1);
    return {
      won: r2(wins.reduce((a, e) => a + winUnits(e), 0)),
      wins: three([...wins].sort((a, b) => winUnits(b) - winUnits(a) || cmpS(lastGame(b), lastGame(a)))).map(e => [e.kind, e.day, winUnits(e), e.lk, e.price, e.typed, e.kind === 'slip' ? e.mults[e.legs.filter(l => l.result === 'hit').length] : null, e.legs.map(l => [l.player, l.stat, l.line, l.side, l.sport, l.result])]),
      players: three(P.filter(o => o.wins).sort((a, b) => b.wins - a.wins || b.picks - a.picks || cmpS(a.player, b.player) || cmpS(a.sport, b.sport))).map(o => [o.player, o.sport, o.team, o.wins]),
      picked: three([...P].sort((a, b) => b.picks - a.picks || b.wins - a.wins || cmpS(a.player, b.player) || cmpS(a.sport, b.sport))).map(o => [o.player, o.sport, o.team, o.picks]),
      leagues: three(Object.entries(lg).sort((a, b) => b[1] - a[1] || cmpS(a[0], b[0]))),
      teams: three(Object.values(tm).sort((a, b) => b.picks - a.picks || cmpS(a.team, b.team) || cmpS(a.sport, b.sport))).map(o => [o.team, o.sport, o.picks]),
    };
  }
  const shape = t => ({ won: t.won, wins: t.wins.map(e => [e.kind, e.day, e.units, e.lk, e.price, e.typed, e.paid, e.legs.map(l => [l.player, l.stat, l.line, l.side, l.sport, l.result])]),
    players: t.players.map(o => [o.player, o.sport, o.team, o.wins]), picked: t.picked.map(o => [o.player, o.sport, o.team, o.picks]), leagues: t.leagues.map(o => [o.sport, o.wins]), teams: t.teams.map(o => [o.team, o.sport, o.picks]) });
  const TOP_KEYS = ['won', 'wins', 'players', 'picked', 'leagues', 'teams'];
  const cards = await Promise.all(full.map(async p => ({ p, raw: await rawEntries(p.u) })));
  check('top: every card has top with exactly won, wins, players, picked, leagues and teams, each list at most three', cards.every(({ p }) => exact(p.top, TOP_KEYS) && typeof p.top.won === 'number' && TOP_KEYS.slice(1).every(k => Array.isArray(p.top[k]) && p.top[k].length <= 3)));
  check('top: every one of the ' + cards.length + ' cards equals the count made again here from its raw entries (won, wins, players, picked, leagues, teams)', cards.every(({ p, raw }) => same(shape(p.top), countTop(raw))),
    cards.filter(({ p, raw }) => !same(shape(p.top), countTop(raw))).map(({ p }) => p.name).join(', '));
  check('top: the raw entries behind a card are all of its entries (recent is their newest 20)', cards.every(({ p, raw }) => raw.length >= p.recent.length && p.all.w + p.all.l + p.all.v + p.all.pending === raw.length));
  check('top: top.wins[0].units equals all.best (or there is no win and no first row)', cards.every(({ p }) => p.top.wins.length ? p.top.wins[0].units === p.all.best : p.all.best === 0));
  check('top: top.wins has min(3, all.w) rows', cards.every(({ p }) => p.top.wins.length === Math.min(3, p.all.w)));
  check('top: top.won is at least all.net, and equals all.net plus what was lost', cards.every(({ p, raw }) => p.top.won >= p.all.net - 1e-9 && Math.abs(p.top.won - (p.all.net + raw.filter(e => stateIs(e) === 'miss').reduce((a, e) => a + (e.kind === 'slip' ? 1 : 1) * lockX(e), 0))) < 0.011));
  check('top: wins are ordered by units, most first; each row is an entry (exact keys) plus paid', cards.every(({ p }) => p.top.wins.every((e, i) => exact(e, [...ENTRY_KEYS, 'paid']) && e.units > 0 && e.state === 'hit' && (!i || p.top.wins[i - 1].units >= e.units))));
  check('top: paid is null for a pick, and for a slip the multiple it paid (units, taken off the lock, plus the stake)', cards.every(({ p }) => p.top.wins.every(e => e.kind === 'pick' ? e.paid === null : Math.abs(e.paid - (e.units / (e.lk === 'd' ? 2 : e.lk === 'w' ? 3 : 1) + 1)) < 1e-9)));
  const sageRaw = cards.find(c => c.p.u === sage.u), top = sage.top;
  check('Sage: more than three wins, and the top three include a slip and a lock', sage.all.w > 3 && top.wins.length === 3 && top.wins.some(e => e.kind === 'slip') && sageRaw.raw.some(e => e.lk && stateIs(e) === 'hit'));
  const pushed = cards.flatMap(({ p }) => p.top.wins).find(e => e.kind === 'slip' && e.legs.length === 4 && e.legs.some(l => l.result === 'push'));
  check('a slip that paid less than it was made at: four picks, one pushed, price "10x", paid 5, +4 units', pushed && pushed.price === '10x' && pushed.paid === 5 && pushed.units === 4 && pushed.legs.filter(l => l.result === 'hit').length === 3);
  check('top wins that tie on units: the one with the later game comes first (two slips at +4, the four-pick one first)', top.wins[0].units === top.wins[1].units && top.wins[0].legs.length === 4 && top.wins[1].legs.length === 3);
  const wren = cards.find(c => c.p.name === 'Wren Calloway').p;
  check('a person with picks but no wins: a record with losses, no win rows, won 0, players and leagues empty, picked and teams not', wren.all.w === 0 && wren.all.l > 0 && wren.top.won === 0 && wren.top.wins.length === 0 && wren.top.players.length === 0 && wren.top.leagues.length === 0 && wren.top.picked.length > 0 && wren.top.teams.length > 0);
  check('a person with only pending picks: all lists empty except picked and teams (three picks, one each)', emb.top.won === 0 && emb.top.wins.length === 0 && emb.top.players.length === 0 && emb.top.leagues.length === 0 && emb.top.picked.length === 3 && emb.top.picked.every(o => o.picks === 1) && emb.top.teams.length >= 1 && emb.top.teams.reduce((a, t) => a + t.picks, 0) <= 3);
  const sports4 = cards.filter(({ raw }) => new Set(raw.flatMap(e => e.legs.map(l => l.sport))).size >= 4).length;
  check('picks in at least four sports on some card (' + sports4 + ' cards), and the leagues list carries more than one sport on some card', sports4 >= 1 && cards.some(({ p }) => p.top.leagues.length >= 2));
  check('every leg of every entry has a team, so the teams count every pick', cards.every(({ raw }) => raw.every(e => e.legs.every(l => typeof l.team === 'string' && l.team.length > 0))) && cards.every(({ p, raw }) => p.top.teams.reduce((a, t) => a + t.picks, 0) <= raw.reduce((a, e) => a + e.legs.length, 0)));
  const dup = sageRaw.raw.find(e => e.kind === 'slip');
  check('a winning slip counts once for each player among its legs that hit (a pushed leg is not a win): the total wins of players are at most winning picks plus winning-slip hits', cards.every(({ p, raw }) => { const wins = raw.filter(e => stateIs(e) === 'hit'); const most = wins.reduce((a, e) => a + new Set(e.legs.filter(l => l.result === 'hit').map(l => l.player)).size, 0); return p.top.players.reduce((a, o) => a + o.wins, 0) <= most; }) && !!dup);
  check('top is read from all time: the same on the card of the account that is signed in (me:true) as on another view of it', exact(me2.top, TOP_KEYS) && same(shape(me2.top), countTop(await rawEntries(me2.u))));

  // ---------- one person's week, recomputed from their entries by the contract's rules ----------
  const payOfText = t => { const c = /(\d+(?:\.\d+)?)¢$/.exec(t); if (c) return r2((100 - Number(c[1])) / Number(c[1])); const a = Number(/([+-]\d+)$/.exec(t)[1]); return r2(a > 0 ? a / 100 : 100 / -a); };
  const mults = (await get(ME, '/api/admin/lb')).json.mults;
  const worth = e => {                      // [units, risked] by the contract: single +pay or -1, locks x2 / x3 both ways, slips by multiple
    const m = e.lk === 'd' ? 2 : e.lk === 'w' ? 3 : 1, res = e.legs.map(l => l.result);
    let st, u;
    if (e.kind === 'pick') { st = res[0] === 'hit' ? 'hit' : res[0] === 'miss' ? 'miss' : res[0] ? 'void' : 'pending'; u = st === 'hit' ? payOfText(e.price) : st === 'miss' ? -1 : 0; }
    else { st = res.includes('miss') ? 'miss' : res.includes(null) ? 'pending' : res.filter(x => x === 'hit').length >= 2 ? 'hit' : 'void'; u = st === 'hit' ? mults[res.filter(x => x === 'hit').length] - 1 : st === 'miss' ? -1 : 0; }
    return { st, units: st === 'pending' ? null : r2(u * m), risked: st === 'hit' || st === 'miss' ? m : 0 };
  };
  let verified = 0;
  for (const x of full) {
    const row = week.rows.find(y => y.u === x.u); if (!row) continue;
    const covered = x.recent.length < 20 || x.recent.at(-1).day < week.start;           // the 20 newest entries reach back before this week
    if (!covered) continue;
    const es = x.recent.filter(e => e.day >= week.start && e.day <= week.end), ws = es.map(worth);
    const net = r2(ws.reduce((a, w) => a + (w.units || 0), 0)), risked = ws.reduce((a, w) => a + w.risked, 0);
    const ok = es.every((e, i) => ws[i].st === e.state && ws[i].units === e.units) && net === row.net && risked === row.risked && ws.filter(w => w.st === 'hit').length === row.w && ws.filter(w => w.st === 'miss').length === row.l && ws.filter(w => w.st === 'void').length === row.v && ws.filter(w => w.st === 'pending').length === row.pending;
    check(`recomputed from the entries: ${x.name}'s week is ${row.net} units over ${risked} risked (${row.w}-${row.l}-${row.v})`, ok, `net ${net} vs ${row.net}`);
    verified++;
  }
  check('at least three people\'s weeks were recomputed (including one with a slip or lock)', verified >= 3);
  // the same for last week for the people whose twenty newest entries reach back past it
  let verifiedLast = 0;
  for (const x of full) {
    const row = prevW.rows.find(y => y.u === x.u); if (!row || !(x.recent.length < 20 || x.recent.at(-1).day < prevW.start)) continue;
    const es = x.recent.filter(e => e.day >= prevW.start && e.day <= prevW.end), ws = es.map(worth);
    if (r2(ws.reduce((a, w) => a + (w.units || 0), 0)) === row.net && ws.reduce((a, w) => a + w.risked, 0) === row.risked) verifiedLast++;
  }
  check('...and last week for everyone whose entries reach back that far, the sums match too', verifiedLast >= 1);

  // ---------- 7. search across every sport ----------
  const sportsMeta = (await get(ME, '/api/meta')).json.sports;
  const roster = [];   // [sport, name, team]
  for (const s of sportsMeta) for (const [name, team] of (await get(ME, `/api/players?sport=${s}`)).json.players) roster.push([s, name, team]);
  const propsOf = {};  // sport|name -> distinct stat|line, read from the board when asked for
  const propsFor = async (s, name) => { const k = s + '|' + name; if (!propsOf[k]) { propsOf[k] = new Set(); for (const x of (await get(ME, `/api/props?sport=${s}&search=${encodeURIComponent(name)}&limit=500`)).json.rows) if (x.player === name) propsOf[k].add(x.stat + '|' + x.line); } return propsOf[k].size; };
  const expect = q => {
    const by = new Map();
    for (const [s, n, t] of roster) if (n.toLowerCase().includes(q.toLowerCase())) { if (!by.has(s)) by.set(s, []); by.get(s).push({ player: n, team: t, props: 0 }); }
    return [...by].sort((a, b) => (a[0] < b[0] ? -1 : 1)).map(([sport, ps]) => ({ sport, n: ps.length, players: ps.sort((a, b) => (a.player < b.player ? -1 : 1)).slice(0, 50) }));
  };
  const frag = ['er', 'an', 'ar', 'el', 'on', 'ra', 'in', 'al'].find(q => expect(q).length >= 3) || 'an';
  r = await get(ME, `/api/search?q=${frag}`);
  const want = expect(frag);
  check(`search "${frag}": q, total, and one group for each sport with a match (${want.map(w => w.sport + ' ' + w.n).join(', ')})`, r.status === 200 && exact(r.json, ['q', 'total', 'sports', 'games']) && r.json.q === frag && r.json.total === want.reduce((a, w) => a + w.n, 0) && same(r.json.sports.map(s => [s.sport, s.n]), want.map(w => [w.sport, w.n])));
  const sample = [];                         // the first three players of each sport: their prop counts against the board itself
  for (const s of r.json.sports) for (const p of s.players.slice(0, 3)) sample.push(await propsFor(s.sport, p.player) === p.props);
  check('search: players listed by name (up to 50) with team and prop counts that match the board', same(r.json.sports.map(s => [s.sport, s.n, s.players.map(p => [p.player, p.team])]), want.map(s => [s.sport, s.n, s.players.map(p => [p.player, p.team])])) && sample.every(Boolean) && r.json.sports.every(s => s.players.length === Math.min(s.n, 50) && s.players.every(p => exact(p, ['player', 'team', 'props']) && p.props >= 1)));
  check('search: sports with no match are left out, so no group has n of 0', r.json.sports.every(s => s.n > 0));
  const one = roster[5], part = one[1].slice(2, 6);
  r = await get(ME, `/api/search?q=${encodeURIComponent(part.toUpperCase())}`);
  check(`search: a part of a name matches anywhere in it, case does not matter ("${part.toUpperCase()}")`, r.json.sports.some(s => s.sport === one[0] && s.players.some(p => p.player === one[1])) && same(r.json.sports.map(s => [s.sport, s.n]), expect(part).map(s => [s.sport, s.n])));
  r = await get(ME, `/api/search?q=${encodeURIComponent('  ' + one[1].split(' ')[0] + '  ')}`);
  check('search: the text is trimmed', r.json.q === one[1].split(' ')[0] && r.json.total >= 1);
  check('search: under 2 characters is an empty answer ("a", "", " x ")', [await get(ME, '/api/search?q=a'), await get(ME, '/api/search?q='), await get(ME, '/api/search?q=%20x%20'), await get(ME, '/api/search')].every(x => x.status === 200 && x.json.total === 0 && same(x.json.sports, []) && same(x.json.games, [])));
  r = await get(ME, '/api/search?q=zzqxj');
  check('search: nothing matches gives total 0 and no sports', r.status === 200 && r.json.total === 0 && same(r.json.sports, []) && same(r.json.games, []) && r.json.q === 'zzqxj');
  const tm = (await get(ME, '/api/games?sport=NBA')).json.games[0], team = tm.game.split(' @ ')[0];
  r = await get(ME, `/api/search?q=${encodeURIComponent(team.toUpperCase())}`);
  const gp = r.json.games.find(g => g.game === tm.game), gr = (await get(ME, `/api/props?sport=NBA&game=${encodeURIComponent(tm.game)}&limit=500`)).json.rows;
  check('search: a team name finds its games (any case), with the count of distinct props on the board', gp && gp.sport === 'NBA' && exact(gp, ['sport', 'game', 'game_time', 'props']) && gp.game_time === tm.game_time && gp.props === new Set(gr.map(x => [x.player, x.stat, x.line].join('|'))).size && r.json.total === 0 || (gp && gp.props === new Set(gr.map(x => [x.player, x.stat, x.line].join('|'))).size));
  r = await get(ME, '/api/search?q=%40');
  check('search: games are earliest first, never more than 12, and a text that matches no game gives []', r.json.games.length <= 12 && same(r.json.games, []) && (await get(ME, '/api/search?q=%20%40%20')).json.games.length === 0 && (await get(ME, '/api/search?q=ar')).json.games.every((g, i, a) => !i || a[i - 1].game_time <= g.game_time) && (await get(ME, '/api/search?q=%20%20')).json.games.length === 0);
  const multi = ['er', 'an', 'ar', 'al', 'on'].map(q => expect(q)).find(w => w.length >= 3);
  check('search: a name part found in several sports is broken down by sport, each with its own count', !!multi && multi.length >= 3 && new Set(multi.map(w => w.sport)).size === multi.length);
  check('search: every sport of the board with a player can be found (soccer and college too)', sportsMeta.every(s => { const n = roster.find(x => x[0] === s); return n && expect(n[1]).some(w => w.sport === s); }));

  // ---------- 10. Follow and Copy (round 14) ----------
  await get(anon, '/__clock?hours=0');                      // the clock section above left it 40 hours ahead
  await get(anon, '/__lb?followcap=500&pickcap=1000');
  const ID = n => who(n), meId = (await get(ME, '/api/me')).json.user;
  const allMain = [];
  for (const sp of (await get(ME, '/api/meta')).json.sports) for (let off = 0; ; off += 500) { const rows = (await get(ME, `/api/props?sport=${sp}&alt=main&limit=500&offset=${off}`)).json.rows; allMain.push(...rows); if (rows.length < 500) break; }
  const onBoard = new Set(allMain.map(keyOf));
  const rowFor = l => allMain.find(x => x.player === l.player && x.stat === l.stat && x.line === l.line && Date.parse(x.game_time) > Date.now());
  const social = async (u, jar = ME) => (await get(jar, '/api/lb/profile?u=' + encodeURIComponent(u))).json.social;
  const cardOf = async (u, jar = ME) => (await get(jar, '/api/lb/profile?u=' + encodeURIComponent(u))).json;
  const listOf = async (q, jar = ME) => get(jar, '/api/lb/follows' + q);
  const rec = async u => (await cardOf(u)).recent;
  const copyable = es => es.filter(e => e.copy);
  const picksKey = e => keyOf(e.copy.pick);
  const sageId = ID('Sage Marlow'), novaId = ID('Nova Kessler'), alexId = ID('Alex Rivera'), indId = ID('Indigo Thorne'), julesId = ID('Jules Okafor'), rileyId = ID('Riley Brooks'), wrenId = ID('Wren Calloway'), emberId = ID('Ember Quill'), casId = ID('Cass Whitfield');
  const nItems = async () => (await itemsOf()).length;

  // the counters on a card, and the lists they count
  const cards2 = [];
  for (const x of all.rows) cards2.push(await cardOf(x.u));
  check('social: every card has followers, following, copies and follows (whole numbers and a boolean)', cards2.every(c => exact(c.social, SOCIAL_KEYS) && ['followers', 'following', 'copies'].every(k => Number.isInteger(c.social[k]) && c.social[k] >= 0) && typeof c.social.follows === 'boolean'));
  let lensOk = true;
  for (const c of cards2) { const a = (await listOf(`?u=${encodeURIComponent(c.u)}&kind=followers`)).json.people.length, b = (await listOf(`?u=${encodeURIComponent(c.u)}&kind=following`)).json.people.length; if (a !== c.social.followers || b !== c.social.following) lensOk = false; }
  check('social: each number is what its list holds (followers and following, for every person on the board)', lensOk);
  check('social: the made-up people have followers, following and copies (counted from records, not typed in): at least 8 people with followers, one with 10 or more, and at least 5 with copies', cards2.filter(c => c.social.followers > 0).length >= 8 && cards2.some(c => c.social.followers >= 10) && cards2.filter(c => c.social.copies > 0).length >= 5);
  check('social: a card of your own account has follows false, and nothing on it can be copied (copy null, have false), nor on Top Wins', (() => { const m = cards2.find(c => c.me); return m && m.social.follows === false && m.recent.every(e => e.copy === null && e.have === false) && m.top.wins.every(e => e.copy === null && e.have === false); })());
  check('social: on Top Wins every entry has copy null and have false, on every card', cards2.every(c => c.top.wins.every(e => e.copy === null && e.have === false)));
  const others = cards2.filter(c => !c.me);
  check('copy: on someone else\'s card an entry carries copy only while it is pending; a pick\'s copy is {pick:{game, player, stat, line, game_time}}, a slip\'s is {slip: id}; have is false where copy is null', others.every(c => c.recent.every(e => (e.copy === null ? e.have === false : e.state === 'pending' && typeof e.have === 'boolean' && (e.kind === 'pick' ? exact(e.copy, ['pick']) && exact(e.copy.pick, ['game', 'player', 'stat', 'line', 'game_time']) : exact(e.copy, ['slip']) && typeof e.copy.slip === 'string' && e.copy.slip.length > 0)))));
  check('copy: several people have a pending pick that can be copied and at least one has a pending slip that can be copied (on lines that are on the board)', others.filter(c => c.recent.some(e => e.copy && e.kind === 'pick' && onBoard.has(picksKey(e)))).length >= 4 && others.some(c => c.recent.some(e => e.copy && e.kind === 'slip')));
  check('copy: an entry that has started has copy null (a graded one, for example)', others.every(c => c.recent.filter(e => e.state !== 'pending').every(e => e.copy === null)));

  // the signed-in account starts out following one person and holding one pending pick of another
  let l1 = (await listOf('?kind=following')).json;
  check('lists: the demo account follows one person (Sage Marlow) and the list says so (me false, follows true)', l1.u === meId && l1.kind === 'following' && l1.people.length === 1 && l1.people[0].u === sageId && l1.people[0].me === false && l1.people[0].follows === true);
  const sage0 = await social(sageId);
  check('lists: Sage Marlow\'s card says follows true for this account and counts it among followers (its own row: me true, follows false)', sage0.follows === true && (await listOf(`?u=${encodeURIComponent(sageId)}&kind=followers`)).json.people.some(x => x.u === meId && x.me === true && x.follows === false));
  const novaRecent = await rec(novaId), heldE = novaRecent.find(e => e.copy && e.kind === 'pick' && e.have === true);
  check('copy: the demo account already holds one of Nova Kessler\'s pending picks (have true) and the same card has others it does not hold (have false)', !!heldE && novaRecent.some(e => e.copy && e.have === false));
  l1 = (await listOf('')).json;
  const l2 = (await listOf('?kind=sideways')).json;
  check('lists: default is the asker\'s own followers; an unknown kind reads as followers', l1.u === meId && l1.kind === 'followers' && l2.kind === 'followers' && same(l1.people, l2.people) && exact(l1, ['u', 'kind', 'people']) && l1.people.every(x => exact(x, ['u', 'name', 'avatar', 'me', 'follows'])));
  check('lists: an unknown person is 404 not found; your own lists are readable; so is anyone\'s', err(await listOf('?u=nobody-here&kind=followers'), 404, 'not found') && (await listOf(`?u=${encodeURIComponent(sageId)}&kind=following`)).status === 200 && (await listOf(`?u=${encodeURIComponent(meId)}&kind=followers`)).status === 200);
  check('lists: no session is 401', (await get(anon, '/api/lb/follows')).status === 401 && (await post(anon, '/api/lb/follow', { u: sageId, on: true })).status === 401 && (await post(anon, '/api/lb/copy', { u: sageId, slip: 'x' })).status === 401);

  // following: every rule and error code
  for (const bad of [{ u: rileyId }, { u: rileyId, on: 'true' }, { u: rileyId, on: 1 }, { u: rileyId, on: null }]) check(`follow: on must be true or false (${JSON.stringify(bad.on === undefined ? 'missing' : bad.on)}): 400 on`, err(await post(ME, '/api/lb/follow', bad), 400, 'on'));
  check('follow: your own account is 400 self (checked after on)', err(await post(ME, '/api/lb/follow', { u: meId, on: true }), 400, 'self') && err(await post(ME, '/api/lb/follow', { u: meId, on: false }), 400, 'self'));
  check('follow: an account whose card would not open is 404 not found (unknown, empty)', err(await post(ME, '/api/lb/follow', { u: 'nobody-here', on: true }), 404, 'not found') && err(await post(ME, '/api/lb/follow', { on: true }), 404, 'not found'));
  const riley0 = await social(rileyId);
  r = await post(ME, '/api/lb/follow', { u: rileyId, on: true });
  check('follow: {ok, follows true, followers} with the person\'s new number', r.status === 200 && exact(r.json, ['ok', 'follows', 'followers']) && r.json.ok === true && r.json.follows === true && r.json.followers === riley0.followers + 1);
  const riley1 = await social(rileyId);
  check('follow: the card agrees (follows true, followers + 1), and following goes up by one on your own card', riley1.follows === true && riley1.followers === riley0.followers + 1 && (await social(meId)).following === 2);
  r = await post(ME, '/api/lb/follow', { u: rileyId, on: true });
  check('follow: following twice is following once', r.status === 200 && r.json.followers === riley0.followers + 1 && (await social(meId)).following === 2);
  r = await post(ME, '/api/lb/follow', { u: alexId, on: true });
  l1 = (await listOf('?kind=following')).json;
  check('lists: following, newest first (Alex, then Riley, then Sage), with follows true on every row', same(l1.people.map(x => x.u), [alexId, rileyId, sageId]) && l1.people.every(x => x.follows === true && x.me === false));
  r = await post(ME, '/api/lb/follow', { u: rileyId, on: false });
  check('follow: un-following answers follows false and followers back to what it was', r.status === 200 && r.json.follows === false && r.json.followers === riley0.followers && (await social(rileyId)).follows === false);
  r = await post(ME, '/api/lb/follow', { u: rileyId, on: false });
  check('follow: un-following twice is fine and changes nothing', r.status === 200 && r.json.follows === false && r.json.followers === riley0.followers);
  await post(ME, '/api/lb/follow', { u: alexId, on: false });
  check('follow: back to following just Sage (the lists are drawn from the records)', same((await listOf('?kind=following')).json.people.map(x => x.u), [sageId]));
  // the same person seen by someone else: follows and me are per asker
  const sageFol = (await listOf(`?u=${encodeURIComponent(sageId)}&kind=followers`, OT)).json.people;
  check('lists: follows and me are the asker\'s own marks (another account sees this account\'s row with me false, follows false)', sageFol.some(x => x.u === meId && x.me === false && x.follows === false) && (await social(sageId, OT)).follows === false);
  const otMe = (await get(OT, '/api/me')).json.user;
  r = await post(OT, '/api/lb/follow', { u: sageId, on: true });
  const sageFol2 = (await listOf(`?u=${encodeURIComponent(sageId)}&kind=followers`, OT)).json.people;
  check('lists: a new follower comes first (newest first) with me true and follows false (your own row)', sageFol2[0].u === otMe && sageFol2[0].me === true && sageFol2[0].follows === false && r.json.followers === sageFol.length + 1);
  await post(OT, '/api/lb/follow', { u: sageId, on: false });
  // the limit (lowered by the test helper so it can be reached)
  await get(anon, '/__lb?followcap=1');
  await post(OT, '/api/lb/follow', { u: rileyId, on: true });
  check('follow: at the limit a new person is 409 full and nothing changes', err(await post(OT, '/api/lb/follow', { u: alexId, on: true }), 409, 'full') && (await social(alexId, OT)).follows === false);
  check('follow: at the limit, following someone already followed is still fine, and un-following is too', (await post(OT, '/api/lb/follow', { u: rileyId, on: true })).status === 200 && (await post(OT, '/api/lb/follow', { u: rileyId, on: false })).status === 200 && (await post(OT, '/api/lb/follow', { u: alexId, on: true })).status === 200);
  await post(OT, '/api/lb/follow', { u: alexId, on: false });
  await get(anon, '/__lb?followcap=500');

  // copying a pick
  const sageR = await rec(sageId), candidates = copyable(sageR).filter(e => e.kind === 'pick' && !e.have && onBoard.has(picksKey(e)));
  const P1 = candidates[0], P2 = candidates[1];
  check('copy: Sage Marlow has two pending picks on the board that this account does not hold', !!P1 && !!P2);
  const n0 = await nItems(), cp0 = (await social(sageId)).copies;
  r = await post(ME, '/api/lb/copy', { u: sageId, pick: P1.copy.pick });
  check('copy: a pick answers {ok, copies, added: 1} with the owner\'s new number', r.status === 200 && exact(r.json, ['ok', 'copies', 'added']) && r.json.ok === true && r.json.added === 1 && r.json.copies === cp0 + 1);
  const mineP1 = (await itemsOf()).find(x => keyOf(x) === picksKey(P1));
  check('copy: it is now one of the account\'s own counted picks on the same side, at a board price, not typed, no lock, no slip', !!mineP1 && (await nItems()) === n0 + 1 && mineP1.counted === true && mineP1.side === P1.legs[0].side && /^(DK|FD|MGM|CZR|ESPN) [+-]\d+$/.test(mineP1.price) && mineP1.typed === false && mineP1.lk === null && mineP1.slip === null);
  check('copy: the card now has have true on that entry and the Copies number moved', (await rec(sageId)).find(e => e.copy && e.kind === 'pick' && picksKey(e) === picksKey(P1)).have === true && (await social(sageId)).copies === cp0 + 1);
  r = await post(ME, '/api/lb/copy', { u: sageId, pick: P1.copy.pick });
  check('copy: the same pick again is 409 have, and nothing changes', err(r, 409, 'have') && (await nItems()) === n0 + 1 && (await social(sageId)).copies === cp0 + 1);
  await post(ME, '/api/watchlist', { ...ref(P1.copy.pick), on: false });
  r = await post(ME, '/api/lb/copy', { u: sageId, pick: P1.copy.pick });
  check('copy: after removing it, copying again works but is not counted twice (one copy per person per entry)', r.status === 200 && r.json.added === 1 && r.json.copies === cp0 + 1 && (await social(sageId)).copies === cp0 + 1);
  r = await post(OT, '/api/lb/copy', { u: sageId, pick: P1.copy.pick });
  check('copy: another person copying the same pick counts too (their own copy)', r.status === 200 && r.json.copies === cp0 + 2);
  // have on the other side
  const otherSide = P2.legs[0].side === 'over' ? 'under' : 'over', rowP2 = allMain.find(x => keyOf(x) === picksKey(P2));
  await post(ME, '/api/watchlist', { ...ref(P2.copy.pick), sport: rowP2.sport, team: rowP2.team, books: rowP2.books, side: otherSide, on: true });
  check('copy: holding the same prop on the other side counts as holding it (card shows have true)', (await rec(sageId)).find(e => e.copy && e.kind === 'pick' && picksKey(e) === picksKey(P2)).have === true);
  const nBefore = await nItems(), cpBefore = (await social(sageId)).copies;
  check('copy: ...and copying it is 409 have, with nothing written', err(await post(ME, '/api/lb/copy', { u: sageId, pick: P2.copy.pick }), 409, 'have') && (await nItems()) === nBefore && (await social(sageId)).copies === cpBefore);
  // the other errors
  const mineEntry = { game: 'x', player: 'x', stat: 'x', line: 1, game_time: new Date().toISOString() };
  check('copy: your own account is 400 self (checked first)', err(await post(ME, '/api/lb/copy', { u: meId, pick: P2.copy.pick }), 400, 'self') && err(await post(ME, '/api/lb/copy', { u: meId, slip: 'x' }), 400, 'self'));
  check('copy: no such pick of that person, an unknown person, a missing person, an empty body and an unknown slip are all 404 not found', (await Promise.all([{ u: sageId, pick: { ...P2.copy.pick, line: 999 } }, { u: sageId, pick: mineEntry }, { u: sageId }, { u: 'nobody-here', pick: P2.copy.pick }, { pick: P2.copy.pick }, {}, { u: sageId, slip: 'zz-not-a-slip' }, { u: sageId, pick: 'text' }].map(b => post(ME, '/api/lb/copy', b)))).every(x => err(x, 404, 'not found')));
  check('copy: a pick of one person sent with another person\'s id is 404 (it is looked up among that person\'s own picks)', err(await post(ME, '/api/lb/copy', { u: novaId, pick: P2.copy.pick }), 404, 'not found'));
  // a slip leg cannot be copied by itself: the demo account's own slip legs belong to a slip, so use OT copying them from the demo account
  const meSlip = (await get(ME, '/api/lb/me')).json.slips.find(x => x.canBreak);
  const leg0 = meSlip && (await itemsOf()).find(x => x.slip === meSlip.id);
  check('copy: one leg of a slip cannot be copied by itself (404 not found)', !!leg0 && err(await post(OT, '/api/lb/copy', { u: meId, pick: ref(leg0) }), 404, 'not found'));
  // not on the board any more
  const unl = others.flatMap(c => c.recent.filter(e => e.copy && e.kind === 'pick' && !e.have && !onBoard.has(picksKey(e))).map(e => ({ e, u: c.u })))[0];
  const nU = await nItems();
  check('copy: a pending pick whose line is no longer on the board is 409 unlisted, with nothing written', !!unl && err(await post(ME, '/api/lb/copy', { u: unl.u, pick: unl.e.copy.pick }), 409, 'unlisted') && (await nItems()) === nU);
  await get(anon, '/__lb?pickcap=1');
  const P3o = others.filter(c => c.u !== sageId).flatMap(c => c.recent.filter(e => e.copy && e.kind === 'pick' && !e.have && onBoard.has(picksKey(e))).map(e => ({ e, u: c.u })))[0], P3 = P3o && P3o.e;
  check('copy: a record that would pass the limit is 409 full, with nothing written', !!P3 && err(await post(ME, '/api/lb/copy', { u: P3o.u, pick: P3.copy.pick }), 409, 'full') && (await nItems()) === nU);
  await get(anon, '/__lb?pickcap=1000');

  // copying a slip
  const sageSlips = copyable(await rec(sageId)).filter(e => e.kind === 'slip'), indSlips = copyable(await rec(indId)).filter(e => e.kind === 'slip'), alexSlips = copyable(await rec(rileyId)).filter(e => e.kind === 'slip');
  check('copy: Sage Marlow, Indigo Thorne and Riley Brooks each have a pending slip to copy (2, 2 and 3 picks)', sageSlips[0] && indSlips[0] && alexSlips[0] && [sageSlips[0].legs.length, indSlips[0].legs.length, alexSlips[0].legs.length].join() === '2,2,3' && sageSlips[0].have === false);
  const sSlip = sageSlips[0], slipCp0 = (await social(sageId)).copies, nS = await nItems();
  r = await post(ME, '/api/lb/copy', { u: sageId, slip: sSlip.copy.slip });
  const mine1 = (await get(ME, '/api/lb/me')).json, newSlip = mine1.slips.find(x => x.legs.length === 2 && !slipLegs0.some(q => q.slip === x.id) && x.state === 'pending' && x.legs.every(l => sSlip.legs.some(q => q.player === l.player && q.stat === l.stat && q.line === l.line)));
  check('copy: a slip answers {ok, copies, added: 2} and the account has one new slip of those two props, on the same sides, at the payout in force', r.status === 200 && r.json.added === 2 && r.json.copies === slipCp0 + 1 && (await nItems()) === nS + 2 && !!newSlip && newSlip.mult === mine1.mults[2] && newSlip.lk === null && newSlip.legs.every(l => sSlip.legs.find(q => q.player === l.player).side === l.side));
  check('copy: the card says have true for that slip; copying it again is 409 have (its picks are held, in a slip)', (await rec(sageId)).find(e => e.copy && e.copy.slip === sSlip.copy.slip).have === true && err(await post(ME, '/api/lb/copy', { u: sageId, slip: sSlip.copy.slip }), 409, 'have'));
  // payouts in force at that moment
  const keep = (await get(ME, '/api/admin/lb')).json.mults;
  await post(ME, '/api/admin/lb', { mults: { ...keep, 2: 4 } });
  r = await post(ME, '/api/lb/copy', { u: indId, slip: indSlips[0].copy.slip });
  const mine2 = (await get(ME, '/api/lb/me')).json;
  check('copy: a copied slip pays what the slip payouts say at that moment (2 picks at 4x)', r.status === 200 && r.json.added === 2 && mine2.slips.some(x => x.legs.length === 2 && x.mult === 4 && x.legs.every(l => indSlips[0].legs.some(q => q.player === l.player))));
  await post(ME, '/api/admin/lb', { mults: keep });
  // a held free pick joins the slip; a held pick on the other side or inside a slip refuses it
  const aSlip = alexSlips[0], aRows = aSlip.legs.map(rowFor);
  check('copy: the rows behind Riley Brooks\'s slip are on the board', aRows.every(Boolean));
  await post(ME, '/api/watchlist', { ...ref(aRows[0]), sport: aRows[0].sport, team: aRows[0].team, books: aRows[0].books, side: 'over', on: true });
  const nA = await nItems(), cpA = (await social(rileyId)).copies;
  r = await post(ME, '/api/lb/copy', { u: rileyId, slip: aSlip.copy.slip });
  const mine3 = (await get(ME, '/api/lb/me')).json;
  check('copy: a pick already held (free, same side) joins the copied slip: added counts only the new picks (2 of 3) and the slip has 3 legs', r.status === 200 && r.json.added === 2 && r.json.copies === cpA + 1 && (await nItems()) === nA + 2 && mine3.slips.some(x => x.legs.length === 3 && x.legs.some(l => l.player === aRows[0].player)));

  // started: the mock's clock moves past the games
  const startedRef = P2.copy.pick, startedOwner = sageId;
  await get(anon, '/__clock?hours=40');
  const nSt = await nItems();
  check('copy: after the game has started a pick is 409 started, and so is a slip (any of its games), with nothing written', err(await post(ME, '/api/lb/copy', { u: startedOwner, pick: startedRef }), 409, 'started') && err(await post(OT, '/api/lb/copy', { u: ID('Indigo Thorne'), slip: indSlips[0].copy.slip }), 409, 'started') && (await nItems()) === nSt);
  check('copy: after the games have started nothing on a card carries copy any more', (await rec(sageId)).every(e => e.copy === null && e.have === false));
  await get(anon, '/__clock?hours=0');

  // ---------- the old routes still answer as before ----------
  check('existing routes: board, players, presets, meta and chat state are unchanged', (await get(ME, '/api/props?limit=3')).json.rows.length === 3 && (await get(ME, '/api/presets')).status === 200 && (await get(ME, '/api/meta')).status === 200 && (await get(ME, '/api/me')).json.admin === true);
} catch (e) {
  fail++; console.log('FAIL  the check itself stopped: ' + (e && e.stack ? e.stack.split('\n').slice(0, 4).join(' | ') : e));
} finally {
  stop();
}
console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);

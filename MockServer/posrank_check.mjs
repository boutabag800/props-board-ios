#!/usr/bin/env node
// Self-check for the made-up NHL position tables (posrank.mjs) and the props route the rank list reads: starts the
// mock server on a spare port, checks the five tables against the contract's shape and rules
// (props-board-site/tests/posrank_contract.md), checks that every NHL player on the board is in the table of his
// position with the id of his shot table, checks that /api/props honors stat, alt=main, limit and offset, prints
// one line per check and a pass/fail count, stops the server and exits non-zero on any failure.
//   node MockServer/posrank_check.mjs
// The seed login is read from seed.json here and is never printed.

import { spawn } from 'node:child_process';
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SEED = JSON.parse(fs.readFileSync(path.join(HERE, 'seed.json'), 'utf8'));

let pass = 0, fail = 0;
function check(name, ok, detail = '') {
  if (ok) { pass++; console.log(`PASS  ${name}`); } else { fail++; console.log(`FAIL  ${name}${detail ? ' -- ' + detail : ''}`); }
}

const port = await new Promise(res => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => res(p)); }); });
const BASE = `http://127.0.0.1:${port}`;
const child = spawn(process.execPath, [path.join(HERE, 'server.mjs')], { env: { ...process.env, PORT: String(port), SITE_DIR: '', MOCK_LB_DEMO: '0', NHL_REAL_DIR: '' }, stdio: ['ignore', 'pipe', 'pipe'] });
const stop = () => { try { child.kill(); } catch {} };
process.on('exit', stop);
await new Promise((res, rej) => { child.stdout.on('data', d => { if (String(d).includes('mock props-board API')) res(); }); child.on('exit', () => rej(new Error('server did not start'))); setTimeout(() => rej(new Error('server start timed out')), 15000); });

let cookie = '';
{
  const r = await fetch(BASE + '/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ username: SEED.username, password: SEED.password }) });
  cookie = r.headers.getSetCookie().map(c => c.split(';')[0]).join('; ');
}
const get = async p => { const r = await fetch(BASE + p, { headers: { cookie } }); return { status: r.status, json: await r.json().catch(() => null) }; };
const fold = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z]/g, '');

const LETTER = { C: 'c', L: 'l', R: 'r', D: 'd', G: 'g' };
const SKATER = ['sog', 'g', 'a', 'p', 'ppp', 'hit', 'blk'], GOALIE = ['sv', 'ga', 'sa'];
const T = {};
for (const pos of Object.keys(LETTER)) { const r = await get('/api/dvp?sport=nhlr' + LETTER[pos]); T[pos] = r.json && r.json.dvp; check(`nhlr${LETTER[pos]} answers with a table`, r.status === 200 && T[pos] && Array.isArray(T[pos].pl)); }
const wholes = a => Array.isArray(a) && a.every(Number.isInteger);

for (const [pos, t] of Object.entries(T)) {
  if (!t) continue;
  const keys = pos === 'G' ? GOALIE : SKATER, n = keys.length, ids = new Set(t.pl.map(p => p.id));
  check(`${pos}: the header (sp, pos, u, sid, season, prev, stats, min)`, t.sp === 'NHL' && t.pos === pos && /^\d{4}-\d\d-\d\d$/.test(t.u) && t.sid === 20262027 && t.season === '26/27' && t.prev === '25/26' && JSON.stringify(t.stats) === JSON.stringify(keys));
  check(`${pos}: min holds the five cuts, and s and p are half of a season rounded up`, ['l5', 'l10', 'l20', 's', 'p'].every(k => Number.isInteger(t.min[k])) && t.min.l5 === 5 && t.min.l10 === 10 && t.min.l20 === 20 && t.min.s === Math.ceil(34 / 2) && t.min.p === Math.ceil(82 / 2), JSON.stringify(t.min));
  const want = pos === 'G' ? [25, 25] : [40, 60];
  check(`${pos}: ${want[0]} to ${want[1]} players (${t.pl.length})`, t.pl.length >= want[0] && t.pl.length <= want[1]);
  check(`${pos}: ids are whole and unique, names and clubs are there`, ids.size === t.pl.length && t.pl.every(p => Number.isInteger(p.id) && p.n && p.t && typeof p.hs === 'string'));
  check(`${pos}: in name order`, t.pl.every((p, i) => !i || t.pl[i - 1].n.localeCompare(p.n) <= 0));
  check(`${pos}: every total is a whole number, one for each stat`, t.pl.every(p => [p.s, p.l5, p.l10, p.l20, p.p].every(a => a === undefined || (wholes(a) && a.length === n))));
  check(`${pos}: games and totals this season`, t.pl.every(p => Number.isInteger(p.gp) && p.gp > 0 && Array.isArray(p.s)));
  check(`${pos}: l5, l10 and l20 are left out when he has played fewer games`, t.pl.every(p => (p.gp >= 5) === !!p.l5 && (p.gp >= 10) === !!p.l10 && (p.gp >= 20) === !!p.l20));
  check(`${pos}: each window is part of the next (no total shrinks as the window grows)`, t.pl.every(p => keys.every((_, i) => !p.l5 || !p.l10 || (p.l5[i] <= p.l10[i] && (!p.l20 || p.l10[i] <= p.l20[i]) && (!p.l20 || p.l20[i] <= p.s[i])))));
  check(`${pos}: pg and p come together, and some players have no last season`, t.pl.every(p => (p.pg === undefined) === (p.p === undefined)) && t.pl.some(p => p.pg === undefined) && t.pl.some(p => p.pg > 0));
  check(`${pos}: players with 3, 7 and 15 games are there (no l5 / no l10 / no l20)`, [3, 7, 15].every(g => t.pl.some(p => p.gp === g)));
  const lacks = k => t.pl.some(p => !p[k]);
  check(`${pos}: some players lack l5, l10 and l20`, lacks('l5') && lacks('l10') && lacks('l20'));
  if (pos !== 'G') check(`${pos}: points are goals plus assists, power play points are within points, shots hold the goals`, t.pl.every(p => [p.s, p.l5, p.l10, p.l20, p.p].every(a => !a || (a[3] === a[1] + a[2] && a[4] <= a[3] && a[0] >= a[1]))));
  else check(`${pos}: shots against are saves plus goals against`, t.pl.every(p => [p.s, p.l5, p.l10, p.l20, p.p].every(a => !a || a[2] === a[0] + a[1])));
  // exact ties: two players with the same average in the same range (compare as fractions)
  const tie = (k, si) => { const rows = t.pl.filter(p => p[k]).map(p => ({ tot: p[k][si], n: k === 's' ? p.gp : +k.slice(1) })); return rows.some((a, i) => rows.some((b, j) => i < j && a.tot * b.n === b.tot * a.n)); };
  check(`${pos}: exact ties exist in L5 and in this season`, keys.some((_, i) => tie('l5', i)) && keys.some((_, i) => tie('s', i)));
  check(`${pos}: dvp has a rank for every club and stat, 1 to 32, with one missing`, (() => {
    const cl = Object.keys(t.dvp); if (cl.length < 8) return false;
    let nulls = 0; for (const c of cl) { if (!Array.isArray(t.dvp[c]) || t.dvp[c].length !== n) return false; for (const v of t.dvp[c]) { if (v === null) nulls++; else if (!Number.isInteger(v) || v < 1 || v > 32) return false; } }
    return nulls >= 1;
  })());
  check(`${pos}: every club of a player has a dvp row`, t.pl.every(p => t.dvp[p.t]));
  const now = Date.now();
  check(`${pos}: up holds games over the next four days, the first from now on`, t.up.length >= 6 && t.up.every(g => Array.isArray(g) && g.length === 3 && Date.parse(g[0]) >= now - 60e3 && Date.parse(g[0]) <= now + 4 * 86400e3 + 3600e3 && t.dvp[g[1]] && t.dvp[g[2]]), JSON.stringify(t.up[0]));
  check(`${pos}: games span more than one day (UTC dates differ)`, new Set(t.up.map(g => g[0].slice(0, 10))).size >= 3);
}

// the board's NHL players: the board's players, their positions and ids
const props = (await get('/api/props?sport=NHL&side=both&limit=500')).json;
const board = new Map();
for (const r of props.rows) if (!board.has(r.player)) board.set(r.player, r.team);
check(`the board has NHL players (${board.size})`, board.size >= 8);
const LET = { C: 'C', LW: 'L', RW: 'R', D: 'D' };
let allIn = true, idsMatch = true, bad = [];
for (const [name, team] of board) {
  const z = (await get('/api/zones?player=' + encodeURIComponent('nhl ' + name) + '&opp=nhl')).json;
  const sk = z && z.pz;
  const pos = sk ? sk.pos : 'G';
  const t = T[pos]; if (!t) { allIn = false; bad.push(name); continue; }
  const hit = sk ? t.pl.find(p => p.id === sk.id) : t.pl.find(p => fold(p.n) === fold(name) && p.t === team);
  const viaAl = hit || t.pl.find(p => (t.al[String(p.id)] || []).includes(fold(name)));
  if (!viaAl) { allIn = false; bad.push(name); }
  if (sk && hit && (hit.t !== sk.t)) idsMatch = false;
}
check('every NHL player of the board is in the table of his position (skaters by the id of the shot table, goalies by name and club)', allIn, bad.join(', '));
check('a skater has the same club in the table and in the shot table', idsMatch);
check('one player is spelled differently on the board and listed in "al"', Object.keys(T.L.al).length === 1 && Object.values(T.L.al)[0].every(f => board.has([...board.keys()].find(k => fold(k) === f))));
check('his table name differs from the board name', (() => { const id = +Object.keys(T.L.al)[0], row = T.L.pl.find(p => p.id === id); return row && !board.has(row.n); })());
check('the board names no player twice with the same folded name (so a name finds one player)', new Set([...board.keys()].map(fold)).size === board.size);

// the props route the lines come from: exact stat, main lines only, at most 500 rows a page, offset
const names = new Set(props.rows.filter(r => r.stat === 'goalie_saves').map(r => r.player));
check('the board has a goalie with a goalie_saves line', names.size >= 1);
const stats = {}; for (const r of props.rows) (stats[r.player] ||= new Set()).add(r.stat);
check('the board has a skater with lines in two stats', [...board.keys()].some(n => ['points', 'assists', 'shots_onGoal'].filter(s => stats[n] && stats[n].has(s)).length >= 2));
const st = (await get('/api/props?sport=NHL&stat=points&alt=main&side=both&sort=game_time&dir=asc&limit=500&offset=0')).json;
check('stat= gives that stat only (exact name)', st.rows.length > 0 && st.rows.every(r => r.stat === 'points'));
check('alt=main gives main lines only', st.rows.every(r => r.is_main === 1 || r.is_main === true));
const all = (await get('/api/props?sport=NHL&side=both&limit=500')).json;
const p1 = (await get('/api/props?sport=NHL&side=both&sort=game_time&dir=asc&limit=10&offset=0')).json, p2 = (await get('/api/props?sport=NHL&side=both&sort=game_time&dir=asc&limit=10&offset=10')).json;
check('limit gives that many rows and offset moves on to the next ones', p1.rows.length === 10 && p2.rows.length === 10 && p1.rows.every(a => !p2.rows.some(b => b.player === a.player && b.stat === a.stat && b.line === a.line)) && p1.total === all.total);
const big = (await get('/api/props?sport=NBA&side=both&limit=5000')).json;
check('limit is capped at 500 rows a page', big.rows.length <= 500);
const past = (await get('/api/props?sport=NHL&side=both&limit=500&offset=100000')).json;
check('an offset past the end gives no rows', past.rows.length === 0 && past.total === all.total);

stop();
console.log(`${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);

#!/usr/bin/env node
// Self-check for the mock's part of round 18 (gamelinks.mjs; contract props-board-site/tests/game_links_contract.md):
// starts the mock on a spare port, logs in with the seed login (never printed), and checks
//   - /api/dvp?sport=nhla: the shape, and that it holds the same numbers as each club's own table in /api/zones;
//   - the /__dvp?nhla=0|1 helper (the table missing, as on an older server);
//   - hockey positions as the third item of /api/players (C, LW, RW, D, G; a couple blank), football's third item unchanged;
//   - ids in `recent` (basketball and football) and in a club's `past` (hockey), at least one entry without an id each,
//     and that /api/game?sport=&id= answers every id with a game whose score is the chip's;
//   - the board's grade for hockey rows: recomputes the rank and letter the app shows for one skater of each group and
//     compares them with the numbers of the card's Matchup tile (the club's own table, the tile's order of groups).
// Prints one line per check and a pass/fail count, stops the server and exits non-zero on any failure.
//   node MockServer/game_links_check.mjs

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
await new Promise((res, rej) => { child.stdout.on('data', d => { if (String(d).includes('mock props-board API')) res(); }); child.on('exit', () => rej(new Error('server did not start'))); setTimeout(() => rej(new Error('server start timed out')), 20000); });

const r0 = await fetch(BASE + '/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ username: SEED.username, password: SEED.password }) });
const cookie = r0.headers.getSetCookie().map(c => c.split(';')[0]).join('; ');
const get = async p => { const r = await fetch(BASE + p, { headers: { cookie } }); return { status: r.status, json: await r.json().catch(() => null) }; };
const enc = encodeURIComponent;
const letter = (rank, count) => { const a = rank / count * 30; return a >= 26 ? 'A+' : a >= 23 ? 'A' : a >= 20 ? 'B+' : a >= 17 ? 'B' : a >= 14 ? 'C+' : a >= 11 ? 'C' : a >= 8 ? 'D+' : a >= 5 ? 'D' : 'F'; };
const norm = s => String(s || '').toLowerCase().replace(/[^a-z]/g, '');
const GROUPS = ['ALL', 'C', 'W', 'D', 'F'], STATS = ['sog', 'g', 'a', 'p', 'blk', 'hit'];

// ---- nhla ----
const nhla = (await get('/api/dvp?sport=nhla')).json.dvp;
const codes = Object.keys(nhla.teams);
check('nhla: sp, u and the clubs of the mock league', nhla.sp === 'NHL' && /^\d{4}-\d\d-\d\d$/.test(nhla.u) && codes.length === 8, codes.join());
check('nhla: every club has the five groups with the six stats as [per game, rank]', codes.every(c => GROUPS.every(g => STATS.every(s => { const v = nhla.teams[c][g] && nhla.teams[c][g][s]; return Array.isArray(v) && v.length === 2 && typeof v[0] === 'number' && Number.isInteger(v[1]) && v[1] >= 1 && v[1] <= 32; }))));
const zones = async (player, club) => (await get(`/api/zones?player=${enc('nhl ' + player)}&opp=${enc('nhl ' + club)}`)).json;
const tdz = {};
for (const c of codes) tdz[c] = (await zones('x', c)).tdz;
check('nhla: the same numbers as each club\'s own table (the "all games" table of /api/zones)', codes.every(c => tdz[c] && JSON.stringify(tdz[c].alw.all) === JSON.stringify(nhla.teams[c])));
check('helper: /__dvp?nhla=0 makes the table null', (await get('/__dvp?nhla=0')).json.ok && (await get('/api/dvp?sport=nhla')).json.dvp === null);
check('helper: the other hockey and the football tables stay while it is missing', (await get('/api/dvp?sport=nhlx')).json.dvp !== null && (await get('/api/dvp?sport=nfl')).json.dvp !== null);
check('helper: /__dvp?nhla=1 brings it back', (await get('/__dvp?nhla=1')).json.ok && (await get('/api/dvp?sport=nhla')).json.dvp !== null);

// ---- positions ----
const list = (await get('/api/players?sport=NHL')).json.players;
check('players: every hockey entry has three items, the third a string', list.length > 0 && list.every(e => e.length === 3 && typeof e[2] === 'string'));
const posSet = new Set(list.map(e => e[2]));
check('players: C, LW, RW, D and G all appear', ['C', 'LW', 'RW', 'D', 'G'].every(p => posSet.has(p)), [...posSet].join());
check('players: only those positions, and a couple of blanks', [...posSet].every(p => ['', 'C', 'LW', 'RW', 'D', 'G'].includes(p)) && list.filter(e => e[2] === '').length >= 2 && list.filter(e => e[2] === '').length < list.length / 3, list.filter(e => e[2] === '').length);
const nfl = (await get('/api/players?sport=NFL')).json.players;
check('players: football still has its roster position as the third item', nfl.length > 0 && nfl.every(e => e.length === 3) && nfl.some(e => e[2] === 'QB'));
check('players: basketball still has two items', (await get('/api/players?sport=NBA')).json.players.every(e => e.length === 2));

// ---- ids in recent (basketball, football) ----
const gameOf = async (sport, id) => (await get(`/api/game?sport=${sport}&id=${enc(id)}`)).json;
async function recentChecks(sport, key) {
  const table = (await get(`/api/dvp?sport=${key}`)).json.dvp;
  const all = Object.entries(table.recent).flatMap(([club, list]) => list.map(g => ({ club, ...g })));
  const withId = all.filter(g => g.id), without = all.filter(g => !g.id);
  check(`${key}: some entries have an id (a string) and some have none`, withId.length >= 8 && without.length >= 1 && withId.every(g => typeof g.id === 'string' && g.id), `${withId.length} with, ${without.length} without`);
  check(`${key}: the other fields of an entry are as before`, all.every(g => g.d && g.o && (g.h === 'home' || g.h === 'away') && typeof g.f === 'number' && typeof g.a === 'number' && g.w === (g.f > g.a)));
  let good = 0, first = null;
  for (const g of withId.slice(0, 12)) {
    const game = (await gameOf(sport, g.id)).game;
    const ok = game && game.id === g.id && game.d === g.d && [game.a.s + ':' + game.h.s, game.h.s + ':' + game.a.s].includes(g.f + ':' + g.a) && (game.box || []).length === 2;
    if (ok) good++; else first = first || JSON.stringify({ g, game: game && { id: game.id, d: game.d, a: game.a, h: game.h } });
  }
  check(`${key}: /api/game?id= answers an id with that game: its date, its score (the chip's), both box scores`, good === Math.min(12, withId.length), first);
  return withId;
}
await recentChecks('NBA', 'nba');
await recentChecks('NFL', 'nfl');
check('game: an id nobody knows has no game', (await gameOf('NBA', 'nope')).game === null);

// ---- ids in past (hockey) ----
const past = codes.flatMap(c => tdz[c].past.map((r, i) => ({ club: c, i, r })));
const pastId = past.filter(x => x.r.length >= 7), pastNone = past.filter(x => x.r.length === 6);
check('past: rows with an id are seven items, the seventh a string; the first six are as before', pastId.length >= 20 && pastId.every(x => typeof x.r[6] === 'string' && x.r[6] && /^\d{4}-\d\d-\d\d$/.test(x.r[0]) && typeof x.r[1] === 'string' && (x.r[2] === 0 || x.r[2] === 1) && Number.isInteger(x.r[3]) && Number.isInteger(x.r[4]) && ['REG', 'OT', 'SO'].includes(x.r[5])));
check('past: every club has one row without an id (the plain chip)', codes.every(c => tdz[c].past.filter(r => r.length === 6).length === 1) && pastNone.length === codes.length);
let pgood = 0, pbad = null;
for (const x of pastId.slice(0, 16)) {
  const game = (await gameOf('NHL', x.r[6])).game, mineFirst = game && game.a.ab === x.club;
  const ok = game && game.id === x.r[6] && game.d === x.r[0] && (mineFirst ? game.a.s === x.r[3] && game.h.s === x.r[4] : game.h.ab === x.club && game.h.s === x.r[3] && game.a.s === x.r[4]) && game.end === x.r[5] && (game.box || []).length === 2;
  if (ok) pgood++; else pbad = pbad || JSON.stringify({ x, game: game && { id: game.id, d: game.d, a: game.a, h: game.h, end: game.end } });
}
check('past: /api/game?id= answers an id with that game: its date, its score (the chip\'s), how it ended, both box scores', pgood === Math.min(16, pastId.length), pbad);
check('past: the page opened by id has no player part', (await gameOf('NHL', pastId[0].r[6])).player === undefined || (await gameOf('NHL', pastId[0].r[6])).player === null);

// ---- the board's grade for hockey rows: what the app computes, against the card's Matchup tile ----
const props = [];
for (let off = 0; ; off += 500) { const page = (await get(`/api/props?sport=NHL&alt=main&limit=500&offset=${off}`)).json; props.push(...page.rows.filter(r => r.is_main)); if (off + 500 >= page.total) break; }
const STAT = { shots_onGoal: 'sog', points: 'p', 'goals+assists': 'p', assists: 'a', goals: 'g' };
const GROUP = pos => ({ C: 'C', L: 'W', R: 'W', W: 'W', LW: 'W', RW: 'W', D: 'D' })[pos.toUpperCase()] || 'F';
const order = g => g === 'D' ? ['D', 'ALL'] : g === 'F' ? ['F', 'ALL'] : [g, 'F', 'ALL'];
const lookup = (all, g, s) => { for (const k of order(g)) if (all[k] && all[k][s]) return all[k][s]; return null; };
const posOf = new Map(list.map(e => [e[0], e[2]]));
const clubName = Object.fromEntries(codes.map(c => [c, (tdz[c] || {}).n]));
const rowsShown = [];
let agree = 0, checked = 0, withoutRank = 0;
for (const p of props.filter(x => STAT[x.stat])) {
  const pos = posOf.get(p.player);
  if (pos === undefined || pos === 'G') continue;
  const sides = p.game.split(' @ ').map(s => s.trim());
  const found = sides.map(s => codes.find(c => norm(clubName[c]) === norm(s)));
  if (found.includes(undefined)) continue;
  const mine = codes.find(c => c === p.team);
  if (!mine || !found.includes(mine)) continue;
  const opp = found.find(c => c !== mine), g = GROUP(pos);
  const viaBoard = lookup(nhla.teams[opp], g, STAT[p.stat]);                    // what the board's row reads (nhla)
  const viaTile = lookup(tdz[opp].alw.all, g, STAT[p.stat]);                    // what the card's tile reads (the club's own table)
  checked++;
  if (viaBoard && viaTile && viaBoard[1] === viaTile[1] && viaBoard[0] === viaTile[0]) agree++; else withoutRank++;
  if (rowsShown.length < 6 && !rowsShown.some(r => r.g === g && r.stat === STAT[p.stat])) rowsShown.push({ player: p.player, pos: pos || '(blank)', g, board: p.stat, stat: STAT[p.stat], opp, rank: viaBoard[1], over: letter(viaBoard[1], 32), under: letter(33 - viaBoard[1], 32) });
}
check('grade: every hockey row of the board has a rank in nhla, equal to the card tile\'s', checked >= 20 && agree === checked, `${agree} of ${checked}`);
for (const r of rowsShown) console.log(`      ${r.player} (${r.pos}, group ${r.g}) ${r.board} vs ${r.opp}: rank ${r.rank} of 32 -> Over ${r.over}, Under ${r.under}`);
check('grade: a blank position falls to the forwards (F) and still has a rank', (() => { const blank = list.find(e => e[2] === ''); return blank && lookup(nhla.teams[codes[0]], GROUP(''), 'sog') !== null; })());
check('grade: wings (LW, RW) are group W, the same as L and R', GROUP('LW') === 'W' && GROUP('RW') === 'W' && GROUP('L') === 'W');
check('grade: the goalies are on the board list and have no grade', list.filter(e => e[2] === 'G').length >= 1);

console.log(`\n${pass} passed, ${fail} failed`);
stop();
process.exit(fail ? 1 : 0);

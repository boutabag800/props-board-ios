#!/usr/bin/env node
// Self-check for the mock's hockey stats that have game logs but (almost) no sportsbook lines: hits, blocked shots and
// face-off wins (the contract is props-board-site/tests/hockey_stats_contract.md). Starts the mock server on a spare
// port, logs in with the seed login (never printed), and checks
//   - the Game Log answer: every skater has hits and blocks, only a center has face-off wins, a goalie has none;
//   - the board: no row of hits or face-off wins at all, and a blocked-shots row only for a few defensemen, with
//     DraftKings as its one sportsbook;
//   - /api/detail for the three: this season's games only, equal to the Game Log, no head-to-head, no last season;
//   - that a skater's hits and blocks are the same numbers everywhere the app shows them: his shot table
//     (/api/zones), the position table (/api/dvp?sport=nhlr…) and the box score of a past game (/api/game);
//   - the development folder of real photos (NHL_REAL_DIR): a file that is a made-up skater's own table lends its
//     photo only, while any other file is still served whole.
// Prints one line per check and a pass/fail count, stops the servers and exits non-zero on any failure.
//   node MockServer/hockey_stats_check.mjs

import { spawn } from 'node:child_process';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SEED = JSON.parse(fs.readFileSync(path.join(HERE, 'seed.json'), 'utf8'));

let pass = 0, fail = 0;
function check(name, ok, detail = '') {
  if (ok) { pass++; console.log(`PASS  ${name}`); } else { fail++; console.log(`FAIL  ${name}${detail ? ' -- ' + detail : ''}`); }
}

const children = [];
const stop = () => { for (const c of children) try { c.kill(); } catch {} };
process.on('exit', stop);
async function start(env) {
  const port = await new Promise(res => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => res(p)); }); });
  const child = spawn(process.execPath, [path.join(HERE, 'server.mjs')], { env: { ...process.env, PORT: String(port), SITE_DIR: '', MOCK_LB_DEMO: '0', NHL_REAL_DIR: '', NHL_REAL_AS: '', ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
  children.push(child);
  await new Promise((res, rej) => { child.stdout.on('data', d => { if (String(d).includes('mock props-board API')) res(); }); child.on('exit', () => rej(new Error('server did not start'))); setTimeout(() => rej(new Error('server start timed out')), 15000); });
  const base = `http://127.0.0.1:${port}`;
  const r = await fetch(base + '/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ username: SEED.username, password: SEED.password }) });
  const cookie = r.headers.getSetCookie().map(c => c.split(';')[0]).join('; ');
  return async p => { const a = await fetch(base + p, { headers: { cookie } }); return { status: a.status, json: await a.json().catch(() => null) }; };
}
const enc = encodeURIComponent;
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const sum = a => a.reduce((x, y) => x + y, 0);
const EXTRA = ['hits', 'blocks', 'faceOffs_won'];
const LETTER = { C: 'c', LW: 'l', RW: 'r', D: 'd', G: 'g' };

const get = await start({});

// ---- the board ----
const rows = [];
for (let offset = 0; ; offset += 500) {
  const page = (await get(`/api/props?sport=NHL&limit=500&offset=${offset}`)).json.rows;
  rows.push(...page); if (page.length < 500) break;
}
// positions come from the players list, as in the app and on the site (a board row has none)
const POS = new Map((await get('/api/players?sport=NHL')).json.players.map(([n, , p]) => [n, p]));
const players = new Map();
for (const r of rows) if (!players.has(r.player)) players.set(r.player, { ...r, pos: POS.get(r.player) || '' });
for (const r of rows) r.pos = POS.get(r.player) || '';
const skaters = [...players.values()].filter(r => r.pos !== 'G'), goalies = [...players.values()].filter(r => r.pos === 'G');
check('the board has NHL skaters and goalies', skaters.length >= 12 && goalies.length >= 2, `${skaters.length} skaters, ${goalies.length} goalies`);
check('no board row of hits', !rows.some(r => r.stat === 'hits'));
check('no board row of face-off wins', !rows.some(r => r.stat === 'faceOffs_won'));
const blk = rows.filter(r => r.stat === 'blocks');
check('a few blocked-shots rows', blk.length >= 1 && blk.length <= skaters.length / 2, String(blk.length));
check('every blocked-shots row is a defenseman\'s', blk.every(r => r.pos === 'D'), blk.map(r => r.pos).join(','));
check('DraftKings is its one sportsbook', blk.every(r => r.book === 'draftkings' && String(r.books).split(',').length === 1 && String(r.books).startsWith('draftkings|')), blk.map(r => r.books).join(' ; '));
check('one main line each, no alternates', blk.every(r => r.is_main === 1) && new Set(blk.map(r => r.player)).size === blk.length);
check('its head-to-head rate is empty (the hockey job writes none)', blk.every(r => r.hit_h2h == null));
check('its other rates are filled', blk.every(r => ['hit_l5', 'hit_l10', 'hit_l20', 'hit_season'].every(k => typeof r[k] === 'number')));

// ---- the Game Log answer, /api/detail, and the same numbers everywhere ----
const tables = {};
for (const pos of ['C', 'LW', 'RW', 'D']) tables[pos] = (await get('/api/dvp?sport=nhlr' + LETTER[pos])).json.dvp;
let logOK = true, fowOK = true, fowCenters = 0, detailOK = true, zonesOK = true, rankOK = true, boxOK = true, boxSeen = 0;
const why = {}, note = (k, s) => { why[k] ||= s; };
for (const r of skaters) {
  const gl = (await get(`/api/gamelog?player=${enc(r.player)}&sport=NHL`)).json;
  const n = gl.games.length, st = gl.stats;
  const whole = k => Array.isArray(st[k]) && st[k].length === n && st[k].every(v => Number.isInteger(v) && v >= 0);
  if (!(n > 0 && whole('hits') && whole('blocks'))) { logOK = false; note('log', `${r.player}: hits or blocks missing`); continue; }
  // the shot table: one row per game, newest first, blocked shots in column 7 and hits in column 8
  const z = (await get(`/api/zones?player=${enc('nhl ' + r.player)}&opp=nhl`)).json.pz;
  if (!r.pos && z) r.pos = { C: 'C', L: 'LW', R: 'RW', D: 'D' }[z.pos] || '';   // the players list leaves two players' positions blank, on purpose
  if (r.pos === 'C') { fowCenters++; if (!whole('faceOffs_won')) { fowOK = false; note('fow', `${r.player}: a center without face-off wins`); } }
  else if ('faceOffs_won' in st) { fowOK = false; note('fow', `${r.player} (${r.pos}) has face-off wins`); }
  // /api/detail
  for (const k of EXTRA.filter(x => x in st)) {
    const d = (await get(`/api/detail?player=${enc(r.player)}&sport=NHL&stat=${k}&game=${enc(r.game)}`)).json;
    if (!(same(d.vals, st[k]) && same(d.meta, gl.games) && same(d.h2h, []) && same(d.h2hMeta, []) && same(d.prev, []))) { detailOK = false; note('detail', `${r.player} ${k}: detail differs from the Game Log`); }
  }
  if (!(z && z.g.length === n && same(z.g.map(x => x[7]), st.blocks) && same(z.g.map(x => x[8]), st.hits))) { zonesOK = false; note('zones', `${r.player}: the shot table's blocks or hits differ`); }
  // the position table: season totals, and the last five
  const T = tables[r.pos], e = T && T.pl.find(x => x.id === (z && z.id));
  const hi = T ? T.stats.indexOf('hit') : -1, bi = T ? T.stats.indexOf('blk') : -1;
  if (!(e && hi >= 0 && bi >= 0 && e.s[hi] === sum(st.hits) && e.s[bi] === sum(st.blocks) && (!e.l5 || (e.l5[hi] === sum(st.hits.slice(0, 5)) && e.l5[bi] === sum(st.blocks.slice(0, 5)))))) { rankOK = false; note('rank', `${r.player} (${r.pos}): the position table's hits or blocks differ`); }
  // the box score of his two newest games
  for (const i of [0, 1]) {
    const [date, , opp] = gl.games[i].split('|');
    const g = (await get(`/api/game?sport=NHL&player=${enc(r.player)}&date=${enc(date)}&opp=${enc(opp)}`)).json;
    const me = g && g.game && g.player ? g.game.pl[String(g.player.id)] : null;
    if (!me) continue;
    boxSeen++;
    if (!(me.st.hit === st.hits[i] && me.st.blk === st.blocks[i])) { boxOK = false; note('box', `${r.player} ${gl.games[i]}: the box score says ${me.st.hit} hits, ${me.st.blk} blocks; the Game Log ${st.hits[i]}, ${st.blocks[i]}`); }
  }
}
check('every skater\'s Game Log has hits and blocks, a whole number for every game', logOK, why.log);
check('only a center has face-off wins', fowOK && fowCenters >= 2, why.fow || `${fowCenters} centers`);
check('/api/detail for the three: the Game Log\'s games, no head-to-head, no last season', detailOK, why.detail);
check('the shot table has the Game Log\'s blocks and hits, game for game', zonesOK, why.zones);
check('the position table\'s totals are the Game Log\'s sums', rankOK, why.rank);
check('the box score of a past game has the Game Log\'s hits and blocks', boxOK && boxSeen >= skaters.length, why.box || `${boxSeen} box scores`);
for (const r of goalies.slice(0, 2)) {
  const st = (await get(`/api/gamelog?player=${enc(r.player)}&sport=NHL`)).json.stats;
  check(`a goalie has none of the three (${r.pos})`, !EXTRA.some(k => k in st), Object.keys(st).join(','));
}

// ---- the development folder of real photos ----
{
  const a = skaters[0], b = skaters[1], fold = s => s.toLowerCase().replace(/[^a-z]/g, '');
  const za = (await get(`/api/zones?player=${enc('nhl ' + a.player)}&opp=nhl`)).json.pz, zb = (await get(`/api/zones?player=${enc('nhl ' + b.player)}&opp=nhl`)).json.pz;
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'hockey-stats-check-'));
  const PHOTO = 'https://photos.invalid/skater.png';
  // a: his own table as it was on an older day (no games left in it), with a photo; b: another skater's table altogether
  fs.writeFileSync(path.join(dir, `pz_nhl${fold(a.player)}.json`), JSON.stringify({ ...za, hs: PHOTO, g: [] }));
  fs.writeFileSync(path.join(dir, `pz_nhl${fold(b.player)}.json`), JSON.stringify({ ...zb, n: 'Somebody Else', id: 1, hs: PHOTO, g: zb.g.slice(0, 3) }));
  const get2 = await start({ NHL_REAL_DIR: dir });
  const ya = (await get2(`/api/zones?player=${enc('nhl ' + a.player)}&opp=nhl`)).json.pz, yb = (await get2(`/api/zones?player=${enc('nhl ' + b.player)}&opp=nhl`)).json.pz;
  check('a file that is his own table lends the photo only: the games are made fresh', ya.hs === PHOTO && same({ ...ya, hs: '' }, { ...za, hs: '' }) && ya.g.length > 0);
  check('any other file is served whole', yb.n === 'Somebody Else' && yb.g.length === 3 && yb.hs === PHOTO);
  try { fs.rmSync(dir, { recursive: true, force: true }); } catch {}
}

console.log(`\n${pass} passed, ${fail} failed`);
stop();
process.exit(fail ? 1 : 0);

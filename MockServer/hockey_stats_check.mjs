#!/usr/bin/env node
// Self-check for the mock's hockey stats that have game logs but (almost) no sportsbook lines: hits, blocked shots and
// face-off wins (the contract is props-board-site/tests/hockey_stats_contract.md). Starts the mock server on a spare
// port, logs in with the seed login (never printed), and checks
//   - the Game Log answer: every skater has hits and blocks, only a center has face-off wins, a goalie has none;
//     every skater also has time on ice (minutes), penalty minutes and plus/minus, which are Game Log columns only;
//   - the board: no row of hits or face-off wins at all, and a blocked-shots row only for a few defensemen, with
//     DraftKings as its one sportsbook;
//   - /api/detail for the three, also with own=1 and when the board has no row of the stat: this season's games equal to
//     the Game Log, head-to-head (this season's meetings, then last season's, with their labels), last season, and
//     tonight's opponent; a blocked-shots row's head-to-head rate on the board is counted from the same meetings;
//   - that a skater's hits and blocks are the same numbers everywhere the app shows them: his shot table
//     (/api/zones), the position table (/api/dvp?sport=nhlr…) and the box score of a past game (/api/game);
//   - the development folder of real photos (NHL_REAL_DIR): a file that is a made-up skater's own table lends its
//     photo only, while any other file is still served whole; his row in the position tables carries the same
//     photo (the app and the page read the photos for the cards that lead to a player card from those rows), a
//     goalie's comes from faces.json, and without the folder no row has one.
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
const LOG_ONLY = ['toi', 'penaltyMinutes', 'plusMinus'];
check('no board row of time on ice, penalty minutes or plus/minus: they are Game Log columns only', !rows.some(r => LOG_ONLY.includes(r.stat)));
const blk = rows.filter(r => r.stat === 'blocks');
check('a few blocked-shots rows', blk.length >= 1 && blk.length <= skaters.length / 2, String(blk.length));
check('every blocked-shots row is a defenseman\'s', blk.every(r => r.pos === 'D'), blk.map(r => r.pos).join(','));
check('DraftKings is its one sportsbook', blk.every(r => r.book === 'draftkings' && String(r.books).split(',').length === 1 && String(r.books).startsWith('draftkings|')), blk.map(r => r.books).join(' ; '));
check('one main line each, no alternates', blk.every(r => r.is_main === 1) && new Set(blk.map(r => r.player)).size === blk.length);
check('its head-to-head rate is filled too', blk.every(r => typeof r.hit_h2h === 'number'));
check('its other rates are filled', blk.every(r => ['hit_l5', 'hit_l10', 'hit_l20', 'hit_season'].every(k => typeof r[k] === 'number')));

// ---- the Game Log answer, /api/detail, and the same numbers everywhere ----
const tables = {};
for (const pos of ['C', 'LW', 'RW', 'D']) tables[pos] = (await get('/api/dvp?sport=nhlr' + LETTER[pos])).json.dvp;
let moreOK = true, iceOK = true;
let logOK = true, fowOK = true, fowCenters = 0, detailOK = true, zonesOK = true, rankOK = true, boxOK = true, boxSeen = 0, h2hOK = true, prevOK = true, ownOK = true, boardOK = true;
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
  // the Game Log's three: minutes on the ice, penalty minutes, plus/minus
  if (!(LOG_ONLY.every(k => Array.isArray(st[k]) && st[k].length === n) && st.toi.every(v => typeof v === 'number' && v >= 8 && v <= 27)
    && st.penaltyMinutes.every(v => [0, 2, 4].includes(v)) && st.plusMinus.every(v => Number.isInteger(v) && v >= -4 && v <= 4))) { moreOK = false; note('more', `${r.player}: time on ice, penalty minutes or plus/minus`); }
  if (z && !same(z.g.map(x => x[3]), (st.toi || []).map(v => Math.round(v * 60)))) { iceOK = false; note('ice', `${r.player}: the shot table's time on ice differs from the Game Log's`); }
  // /api/detail
  for (const k of EXTRA.filter(x => x in st)) {
    const d = (await get(`/api/detail?player=${enc(r.player)}&sport=NHL&stat=${k}&game=${enc(r.game)}`)).json;
    if (!(same(d.vals, st[k]) && same(d.meta, gl.games))) { detailOK = false; note('detail', `${r.player} ${k}: detail differs from the Game Log`); }
    // head-to-head: this season's meetings with tonight's opponent first (the Game Log's own numbers), then older ones; last season; the opponent
    const own = (await get(`/api/detail?player=${enc(r.player)}&sport=NHL&stat=${k}&game=${enc(r.game)}&own=1`)).json;
    const oppKey = (own.h2hMeta[0] || '').split('|')[2], meetIdx = gl.games.map((t, i) => t.split('|')[2] === oppKey ? i : -1).filter(i => i >= 0);
    const okH = own.h2h.length >= 2 && own.h2h.length === own.h2hMeta.length && own.h2h.every(v => Number.isInteger(v) && v >= 0) && own.h2hMeta.every(t => /^\d{1,2}\/\d{1,2}\|(vs|@)\|\S+$/.test(t))
      && same(own.h2h.slice(0, meetIdx.length), meetIdx.map(i => st[k][i])) && same(own.h2hMeta.slice(0, meetIdx.length), meetIdx.map(i => gl.games[i]));
    if (!okH) { h2hOK = false; note('h2h', `${r.player} ${k}: head-to-head ${JSON.stringify(own.h2h)} ${JSON.stringify(own.h2hMeta)}`); }
    if (!(own.prev.length >= 40 && own.prev.every(v => Number.isInteger(v) && v >= 0))) { prevOK = false; note('prev', `${r.player} ${k}: last season ${own.prev.length} games`); }
    if (!(typeof own.opp === 'string' && own.opp === r.opp && same(own.h2h, d.h2h) && same(own.prev, d.prev))) { ownOK = false; note('own', `${r.player} ${k}: opp ${own.opp} vs ${r.opp}`); }
    if (k === 'blocks') { const b = blk.find(x => x.player === r.player); if (b && b.hit_h2h !== Math.round(100 * own.h2h.filter(v => v > b.line).length / own.h2h.length)) { boardOK = false; note('board', `${r.player}: board ${b.hit_h2h}`); } }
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
    if (!(me.st.toi === st.toi[i] && me.st.pim === st.penaltyMinutes[i])) { iceOK = false; note('ice', `${r.player} ${gl.games[i]}: the box score says ${me.st.toi} minutes and ${me.st.pim} PIM; the Game Log ${st.toi[i]}, ${st.penaltyMinutes[i]}`); }
    if (!(me.st.hit === st.hits[i] && me.st.blk === st.blocks[i])) { boxOK = false; note('box', `${r.player} ${gl.games[i]}: the box score says ${me.st.hit} hits, ${me.st.blk} blocks; the Game Log ${st.hits[i]}, ${st.blocks[i]}`); }
  }
}
check('every skater\'s Game Log has hits and blocks, a whole number for every game', logOK, why.log);
check('only a center has face-off wins', fowOK && fowCenters >= 2, why.fow || `${fowCenters} centers`);
check('every skater\'s Game Log has time on ice (8 to 27 minutes), penalty minutes (0, 2 or 4) and plus/minus (-4 to 4)', moreOK, why.more);
check('time on ice is the same in the Game Log, the shot table and the box score; penalty minutes the same in the Game Log and the box score', iceOK, why.ice);
check('/api/detail for the three: this season is the Game Log\'s games', detailOK, why.detail);
check('head-to-head: this season\'s meetings with tonight\'s opponent first, then older ones, each with its label', h2hOK, why.h2h);
check('last season: a season\'s worth of whole numbers', prevOK, why.prev);
check('asked as a tab of his own (own=1): the same answer, with tonight\'s opponent even when the board has no row of the stat', ownOK, why.own);
check('a blocked-shots row\'s head-to-head rate on the board is counted from the same meetings', boardOK, why.board);
check('the shot table has the Game Log\'s blocks and hits, game for game', zonesOK, why.zones);
check('the position table\'s totals are the Game Log\'s sums', rankOK, why.rank);
check('the box score of a past game has the Game Log\'s hits and blocks', boxOK && boxSeen >= skaters.length, why.box || `${boxSeen} box scores`);
for (const r of goalies.slice(0, 2)) {
  const st = (await get(`/api/gamelog?player=${enc(r.player)}&sport=NHL`)).json.stats;
  check(`a goalie has none of the three, nor of the Game Log's three (${r.pos})`, !EXTRA.concat(LOG_ONLY).some(k => k in st), Object.keys(st).join(','));
  const d = (await get(`/api/detail?player=${enc(r.player)}&sport=NHL&stat=hits&game=${enc(r.game)}&own=1`)).json;
  check('...and nothing on a card for them either', same(d.vals, []) && same(d.h2h, []) && same(d.prev, []));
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
  // a goalie has no shot table: his photo is in faces.json. A skater's own file goes before it.
  const PHOTO_G = 'https://photos.invalid/goalie.png', keeper = goalies[0];
  fs.writeFileSync(path.join(dir, 'faces.json'), JSON.stringify({ [fold(keeper.player)]: PHOTO_G, [fold(a.player)]: 'https://photos.invalid/not-this-one.png', [fold(skaters[2].player)]: 5 }));
  const get2 = await start({ NHL_REAL_DIR: dir });
  const ya = (await get2(`/api/zones?player=${enc('nhl ' + a.player)}&opp=nhl`)).json.pz, yb = (await get2(`/api/zones?player=${enc('nhl ' + b.player)}&opp=nhl`)).json.pz;
  check('a file that is his own table lends the photo only: the games are made fresh', ya.hs === PHOTO && same({ ...ya, hs: '' }, { ...za, hs: '' }) && ya.g.length > 0);
  check('any other file is served whole', yb.n === 'Somebody Else' && yb.g.length === 3 && yb.hs === PHOTO);
  // the position tables: every row of all five, with and without the folder
  const ranked = async g => { const out = []; for (const k of 'clrdg') { const t = (await g(`/api/dvp?sport=nhlr${k}`)).json.dvp; for (const r of t.pl) out.push({ ...r, names: [fold(r.n), ...((t.al || {})[String(r.id)] || [])] }); } return out; };
  const plain = await ranked(get), lent = await ranked(get2), of = (rows, name) => rows.filter(r => r.names.includes(fold(name)));
  check('without the folder no row of the position tables has a photo', plain.length > 200 && plain.every(r => r.hs === ''), `${plain.filter(r => r.hs !== '').length} of ${plain.length}`);
  check('with it, a skater\'s row carries the photo of his own file, the one his shot table shows', of(lent, a.player).length === 1 && of(lent, a.player)[0].hs === PHOTO && ya.hs === PHOTO, JSON.stringify(of(lent, a.player).map(r => r.hs)));
  check('a goalie\'s row carries the photo faces.json gives him', of(lent, keeper.player).length === 1 && of(lent, keeper.player)[0].hs === PHOTO_G, JSON.stringify(of(lent, keeper.player).map(r => r.hs)));
  check('a file that is not his own table lends his row nothing, and neither does an entry that is not text', of(lent, b.player).every(r => r.hs === '') && of(lent, skaters[2].player).every(r => r.hs === ''));
  check('nobody else\'s row gets a photo', lent.filter(r => r.hs !== '').length === 2 && lent.length === plain.length, `${lent.filter(r => r.hs !== '').length} rows with one`);
  check('the rows are the same otherwise', same(lent.map(r => ({ ...r, hs: '' })), plain.map(r => ({ ...r, hs: '' }))));
  try { fs.rmSync(dir, { recursive: true, force: true }); } catch {}
}

console.log(`\n${pass} passed, ${fail} failed`);
stop();
process.exit(fail ? 1 : 0);

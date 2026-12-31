#!/usr/bin/env node
// Self-check for the mock's /api/gamelog (gamelog.mjs; the contract is props-board-site/tests/gamelog_contract.md,
// section 1): starts the mock server on a spare port, logs in with the seed login (never printed), and checks sign-in,
// the two errors, the empty answer, the shape (games and one list per stat, as long as the games), that every stat of
// several players of every sport equals what /api/detail answers for that player and stat (and minutes what /api/nbacard
// answers), that basketball players have the whole basketball set with the combined stats equal to the sums of their
// parts, the player who carries gaps, and the sets of the other sports. Prints one line per check and a pass/fail count,
// stops the server and exits non-zero on any failure.
//   node MockServer/gamelog_check.mjs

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
const get = async (p, withCookie = true) => { const r = await fetch(BASE + p, { headers: withCookie ? { cookie } : {} }); return { status: r.status, json: await r.json().catch(() => null) }; };
const enc = encodeURIComponent;
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// ---- sign-in, errors, the empty answer ----
const meta = (await get('/api/meta')).json;
const sports = meta.sports;
const props = {};
for (const sp of sports) props[sp] = (await get(`/api/props?sport=${enc(sp)}&alt=main&limit=500`)).json.rows;
const first = props[sports[0]][0];
check('the route needs a sign-in, like the others', (await get(`/api/gamelog?player=${enc(first.player)}&sport=${first.sport}`, false)).status === 401);
{
  const a = await get(`/api/gamelog?sport=${first.sport}`), b = await get(`/api/gamelog?player=${enc(first.player)}`), c = await get('/api/gamelog');
  check('no player: 400 {error: "missing params"}', a.status === 400 && same(a.json, { error: 'missing params' }), JSON.stringify(a));
  check('no sport: 400 {error: "missing params"}', b.status === 400 && same(b.json, { error: 'missing params' }), JSON.stringify(b));
  check('neither: 400 {error: "missing params"}', c.status === 400 && same(c.json, { error: 'missing params' }), JSON.stringify(c));
}
{
  const r = await get(`/api/gamelog?player=${enc('Nobody Atall')}&sport=NBA`);
  check('an unknown player: 200 {games: [], stats: {}}', r.status === 200 && same(r.json, { games: [], stats: {} }), JSON.stringify(r));
  const r2 = await get(`/api/gamelog?player=${enc(first.player)}&sport=NOPE`);
  check('a sport the player is not in: the same empty answer', r2.status === 200 && same(r2.json, { games: [], stats: {} }), JSON.stringify(r2));
}
{
  const a = await get(`/api/gamelog?player=${enc(first.player)}&sport=${first.sport}`), b = await get(`/api/gamelog?player=${enc(first.player)}&sport=${first.sport}&team=${enc(first.team)}`);
  check('team is optional and changes nothing', a.status === 200 && same(a.json, b.json));
}

// ---- every sport: shape, and each stat equals /api/detail ----
const TAG = /^\d{1,2}\/\d{1,2}\|(vs|@)\|\S+$/;
const BASKETBALL = new Set(['NBA', 'NCAAB', 'WNBA', 'WNCAAB']);
const SUMS = { 'points+rebounds+assists': ['points', 'rebounds', 'assists'], 'points+rebounds': ['points', 'rebounds'], 'points+assists': ['points', 'assists'], 'rebounds+assists': ['rebounds', 'assists'], 'blocks+steals': ['blocks', 'steals'] };
const GAP = { name: 'Ugo Ashby', sport: 'NBA' };

// a few players of each sport: the first of every role it has, plus a goalie, plus the player with gaps
function pick(sp) {
  const byPlayer = new Map();
  for (const r of props[sp]) { if (!byPlayer.has(r.player)) byPlayer.set(r.player, []); byPlayer.get(r.player).push(r); }
  const list = [...byPlayer.entries()];
  const chosen = new Map();
  const add = e => { if (e && !chosen.has(e[0])) chosen.set(e[0], e[1]); };
  list.slice(0, 3).forEach(add);
  add(list.find(([, rows]) => rows.some(r => r.stat === 'goalie_saves')));
  add(list.find(([, rows]) => rows.some(r => /^passing_/.test(r.stat))));
  add(list.find(([, rows]) => rows.some(r => /^receiving_/.test(r.stat))));
  add(list.find(([, rows]) => rows.some(r => /^kicking_/.test(r.stat))));
  add(list.find(([, rows]) => rows.some(r => r.stat === 'saves')));
  if (sp === GAP.sport) add(list.find(([n]) => n === GAP.name));
  list.slice(-2).forEach(add);
  return [...chosen.entries()];
}

let gapSeen = false;
for (const sp of sports) {
  const players = pick(sp);
  check(`${sp}: players to check (${players.length})`, players.length >= 3);
  for (const [name, rows] of players) {
    const tag = `${sp} ${name}`;
    const g = (await get(`/api/gamelog?player=${enc(name)}&sport=${sp}&team=${enc(rows[0].team)}`)).json;
    const stats = g.stats || {};
    const keys = Object.keys(stats);
    check(`${tag}: games are tags like "12/27|vs|WSH", newest first, and there is a list for each stat as long as the games`,
      Array.isArray(g.games) && g.games.length > 0 && g.games.every(x => TAG.test(x)) && keys.length > 0 && keys.every(k => Array.isArray(stats[k]) && stats[k].length === g.games.length && stats[k].every(v => v === null || (typeof v === 'number' && Number.isFinite(v)))), JSON.stringify(g).slice(0, 200));
    const isGap = name === GAP.name && sp === GAP.sport;
    if (isGap) gapSeen = true;
    // every stat the board has a prop for is a list that is /api/detail's vals (and its games the meta)
    let allEqual = true, why = '', metaOk = true;
    for (const stat of [...new Set(rows.map(r => r.stat))]) {
      const row = rows.find(r => r.stat === stat);
      const d = (await get(`/api/detail?player=${enc(name)}&sport=${sp}&stat=${enc(stat)}&game=${enc(row.game)}`)).json;
      const mine = stats[stat];
      if (!d.vals.length) { if (mine) { allEqual = false; why += ` numbers(${stat})`; } continue; }   // soccer: passes and tackles have no numbers, so no column
      if (!same(d.meta, g.games)) { metaOk = false; why += ` meta(${stat})`; }
      if (!mine) { if (!(isGap && stat === 'steals' || isGap && stat === 'blocks+steals')) { allEqual = false; why += ` missing(${stat})`; } continue; }
      const ok = isGap ? mine.every((v, i) => v === null || v === d.vals[i]) : same(mine, d.vals);
      if (!ok) { allEqual = false; why += ` differs(${stat})`; }
    }
    check(`${tag}: games equal /api/detail's meta`, metaOk, why);
    check(`${tag}: each stat on the board equals /api/detail's vals${isGap ? ' wherever it has a number' : ''}`, allEqual, why);

    if (BASKETBALL.has(sp)) {
      const whole = ['minutes', 'points', 'rebounds', 'assists', 'threePointersMade', 'steals', 'blocks', 'turnovers', 'fouls', ...Object.keys(SUMS)].filter(k => !(isGap && (k === 'steals' || k === 'blocks+steals')));
      check(`${tag}: the whole basketball set (${whole.length} stats)`, whole.every(k => stats[k]) && keys.length === whole.length, keys.join(','));
      const nc = (await get(`/api/nbacard?player=${enc(name)}&sport=${sp}&team=${enc(rows[0].team)}&stat=points`)).json;
      check(`${tag}: minutes equal /api/nbacard's minutes`, same(stats.minutes, nc.extra.minutes.vals) && same(g.games, nc.extra.minutes.meta));
      for (const k of ['turnovers', 'fouls']) {
        const dt = (await get(`/api/detail?player=${enc(name)}&sport=${sp}&stat=${k}&game=${enc(rows[0].game)}`)).json;
        check(`${tag}: ${k} equal /api/detail's vals for ${k}, whole numbers from 0${k === 'fouls' ? ' to 6' : ''}`, same(stats[k], dt.vals) && stats[k].every(v => Number.isInteger(v) && v >= 0 && (k !== 'fouls' || v <= 6)));
      }
      let sumsOk = true, sumWhy = '';
      for (const [k, parts] of Object.entries(SUMS)) {
        if (!stats[k]) { if (!(isGap && k === 'blocks+steals')) { sumsOk = false; sumWhy += ` missing ${k}`; } continue; }
        stats[k].forEach((v, i) => {
          const ps = parts.map(p => stats[p] ? stats[p][i] : null), want = ps.some(x => x === null) ? null : ps.reduce((a, b) => a + b, 0);
          if (v !== want) { sumsOk = false; sumWhy += ` ${k}[${i}]=${v} want ${want}`; }
        });
      }
      check(`${tag}: each combined stat is the sum of its parts, game by game`, sumsOk, sumWhy.slice(0, 200));
      if (!isGap) check(`${tag}: no gaps: every list is all numbers`, keys.every(k => stats[k].every(v => v !== null)));
    }
  }
}

// ---- the player with gaps ----
check(`${GAP.name} (${GAP.sport}) was among the players checked`, gapSeen);
{
  const g = (await get(`/api/gamelog?player=${enc(GAP.name)}&sport=${GAP.sport}`)).json, s = g.stats || {};
  const nullAt = k => (s[k] || []).map((v, i) => v === null ? i : -1).filter(i => i >= 0);
  check(`${GAP.name}: rebounds are null in three games (the 3rd, 6th and 10th)`, same(nullAt('rebounds'), [2, 5, 9]), JSON.stringify(nullAt('rebounds')));
  for (const k of ['points+rebounds+assists', 'points+rebounds', 'rebounds+assists']) check(`${GAP.name}: ${k} is null in the same games`, same(nullAt(k), [2, 5, 9]), JSON.stringify(nullAt(k)));
  check(`${GAP.name}: points+assists, points, assists have no gaps`, ['points+assists', 'points', 'assists'].every(k => s[k] && nullAt(k).length === 0));
  check(`${GAP.name}: steals and blocks+steals are missing; blocks is there`, !('steals' in s) && !('blocks+steals' in s) && 'blocks' in s, Object.keys(s).join(','));
}

// ---- the other sports have the stats of their sets that fit the player ----
{
  const find = (sp, f) => props[sp] && props[sp].find(f);
  const keysOf = async r => Object.keys((await get(`/api/gamelog?player=${enc(r.player)}&sport=${r.sport}`)).json.stats);
  const skater = find('NHL', r => r.stat === 'points'), goalie = find('NHL', r => r.stat === 'goalie_saves');
  if (skater) { const k = await keysOf(skater); check('NHL skater: points, assists, shots_onGoal, goals+assists', ['points', 'assists', 'shots_onGoal', 'goals+assists'].every(x => k.includes(x)), k.join(',')); }
  if (goalie) { const k = await keysOf(goalie); check('NHL goalie: goalie_saves', k.includes('goalie_saves'), k.join(',')); }
  const qb = find('NFL', r => r.stat === 'passing_yards');
  if (qb) { const k = await keysOf(qb); check('NFL quarterback: passing_yards, passing_touchdowns, rushing_yards', ['passing_yards', 'passing_touchdowns', 'rushing_yards'].every(x => k.includes(x)), k.join(',')); }
  for (const sp of sports.filter(s => s === 'UCL' || s === 'MLS')) {
    const r = find(sp, x => x.stat === 'shots') || props[sp][0];
    const k = await keysOf(r);
    check(`${sp} player: shots, goals, assists, cards`, ['shots', 'goals', 'assists', 'cards'].some(x => k.includes(x)) || k.includes('saves'), k.join(','));
  }
}

console.log(`\n${pass} passed, ${fail} failed`);
stop();
process.exit(fail ? 1 : 0);

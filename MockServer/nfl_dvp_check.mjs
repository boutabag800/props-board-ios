#!/usr/bin/env node
// Self-check for the mock's football defense tables (nfl.mjs; contract props-board-site/tests/nfl_dvp_contract.md, sections 1, 2 and 4):
// starts the mock on a spare port, logs in with the seed login (never printed), and checks the shape of /api/dvp?sport=nfl and
// ?sport=nflvs, that the tables agree with the mock's own football board (players, positions, opponents), the `names` map (a
// nickname finds its club, two clubs sharing a city), the /__dvp?nfl=0|1 helper, that the basketball table is untouched, and
// recomputes the grade the app shows for one football player of each group. Prints one line per check and a pass/fail count,
// stops the server and exits non-zero on any failure.
//   node MockServer/nfl_dvp_check.mjs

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

const r0 = await fetch(BASE + '/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ username: SEED.username, password: SEED.password }) });
const cookie = r0.headers.getSetCookie().map(c => c.split(';')[0]).join('; ');
const get = async p => { const r = await fetch(BASE + p, { headers: { cookie } }); return { status: r.status, json: await r.json().catch(() => null) }; };
const enc = encodeURIComponent;
const mean = a => a.reduce((p, c) => p + c, 0) / a.length;
const GROUPS = ['QB', 'RB', 'WR', 'TE'];
const MAIN = { QB: ['passing_yards', 'passing_touchdowns', 'rushing_yards'], RB: ['rushing_yards', 'receiving_yards', 'touchdowns'], WR: ['receiving_yards', 'receiving_receptions', 'touchdowns'], TE: ['receiving_yards', 'receiving_receptions', 'touchdowns'] };
const letter = (rank, count) => { const a = rank / count * 30; return a >= 26 ? 'A+' : a >= 23 ? 'A' : a >= 20 ? 'B+' : a >= 17 ? 'B' : a >= 14 ? 'C+' : a >= 11 ? 'C' : a >= 8 ? 'D+' : a >= 5 ? 'D' : 'F'; };

const nfl = (await get('/api/dvp?sport=nfl')).json.dvp, vs = (await get('/api/dvp?sport=nflvs')).json.dvp.vs;

// ---- section 1 ----
const clubs = Object.keys(nfl.teams);
check('nfl: 32 clubs', clubs.length === 32, clubs.length);
check('nfl: games, pos and stats', nfl.games > 0 && JSON.stringify(nfl.pos) === JSON.stringify(GROUPS) && nfl.stats.length === 13 && nfl.stats.includes('rushing+receiving_yards') && nfl.stats.includes('receiving_targets'));
check('nfl: every club has the four groups, n and one-decimal numbers', clubs.every(c => GROUPS.every(g => nfl.teams[c][g] && nfl.teams[c][g].n > 0 && Object.entries(nfl.teams[c][g]).every(([k, v]) => k === 'n' || (typeof v === 'number' && Math.round(v * 10) / 10 === v)))));
check('nfl: only stat names of the contract', clubs.every(c => GROUPS.every(g => Object.keys(nfl.teams[c][g]).every(k => k === 'n' || nfl.stats.includes(k)))));
check('nfl: the combined stats are the sums', clubs.every(c => Math.abs(nfl.teams[c].QB['passing+rushing_yards'] - (nfl.teams[c].QB.passing_yards + nfl.teams[c].QB.rushing_yards)) < 0.11 && Math.abs(nfl.teams[c].RB['rushing+receiving_yards'] - (nfl.teams[c].RB.rushing_yards + nfl.teams[c].RB.receiving_yards)) < 0.11));
check('nfl: the numbers differ between clubs (a ranking is possible)', new Set(clubs.map(c => nfl.teams[c].RB.rushing_yards)).size > 20);
check('nfl: recent is at most 6, newest first, with the basketball shape', clubs.every(c => { const r = nfl.recent[c]; return r.length >= 1 && r.length <= 6 && r.every((g, i) => g.d && g.o && (g.h === 'home' || g.h === 'away') && typeof g.f === 'number' && typeof g.a === 'number' && g.w === (g.f > g.a) && (i === 0 || r[i - 1].d >= g.d)); }));
const names = nfl.names;
check('names: nickname and full name find the club', names.rams === 'LAR' && names.losangelesrams === 'LAR' && names.chargers === 'LAC' && names.losangeleschargers === 'LAC' && names['49ers'] === 'SF' && names.sanfrancisco49ers === 'SF' && names.commanders === 'WSH' && names.giants === 'NYG' && names.jets === 'NYJ');
check('names: every club has its nickname and full name', clubs.every(c => Object.values(names).filter(v => v === c).length >= 2));
check('names: the shared cities point at one club each, the nicknames at the right one', names.losangeles === 'LAC' && names.newyork === 'NYG' && names.chargers !== names.rams);

// ---- section 2 ----
const rows = Object.values(vs).flatMap(o => GROUPS.flatMap(g => (o[g] || []).map(x => ({ ...x, g }))));
check('nflvs: every club has the four groups, at most 12 each, newest first', Object.keys(vs).length === 32 && Object.values(vs).every(o => GROUPS.every(g => Array.isArray(o[g]) && o[g].length <= 12 && o[g].every((x, i) => i === 0 || o[g][i - 1].d >= x.d))));
check('nflvs: rows carry n, p, t, d and whole-number stats', rows.length > 0 && rows.every(x => x.n && x.p === x.g && x.t && /^\d{4}-\d\d-\d\d$/.test(x.d) && Object.entries(x).every(([k, v]) => ['n', 'p', 't', 'd', 'g'].includes(k) || Number.isInteger(v))));
const QBS = ['passing_yards', 'passing_attempts', 'passing_completions', 'passing_touchdowns', 'passing_interceptions', 'rushing_yards', 'rushing_attempts', 'touchdowns', 'passing+rushing_yards'];
const OTH = ['rushing_yards', 'rushing_attempts', 'receiving_yards', 'receiving_receptions', 'receiving_targets', 'touchdowns', 'rushing+receiving_yards'];
check('nflvs: a row carries only the stats that mean something for its group', rows.every(x => { const ks = Object.keys(x).filter(k => !['n', 'p', 't', 'd', 'g'].includes(k)).sort(); return JSON.stringify(ks) === JSON.stringify([...(x.g === 'QB' ? QBS : OTH)].sort()); }));
check('nflvs: the combined stats are the sums', rows.every(x => x.g === 'QB' ? x['passing+rushing_yards'] === x.passing_yards + x.rushing_yards : x['rushing+receiving_yards'] === x.rushing_yards + x.receiving_yards));
check('nflvs: a listed player had a pass attempt, a rush attempt or a target', rows.every(x => (x.passing_attempts || 0) + x.rushing_attempts + (x.receiving_targets || 0) > 0));

// ---- agreement with the mock's own board ----
const props = [];
for (let off = 0; ; off += 500) { const page = (await get(`/api/props?sport=NFL&alt=main&limit=500&offset=${off}`)).json; props.push(...page.rows.filter(r => r.is_main)); if (off + 500 >= page.total) break; }
const posOf = new Map();
for (const x of rows) if (!posOf.has(x.n)) posOf.set(x.n, x.p);
const boardPlayers = [...new Set(props.map(p => p.player))];
const listed = boardPlayers.filter(n => posOf.has(n));
check('board: every QB, RB, WR and TE of the board is in nflvs, in one group', listed.length === boardPlayers.filter(n => !/kicking/.test(props.find(p => p.player === n).stat)).length && listed.length >= 12, `${listed.length} of ${boardPlayers.length}`);
check('board: the kicker has no group (not in nflvs)', boardPlayers.filter(n => props.filter(p => p.player === n).every(p => /kicking/.test(p.stat))).every(n => !posOf.has(n)));
check('board: every opponent nickname finds a club through names', props.every(p => names[p.opp]), [...new Set(props.map(p => p.opp))].join());
const game = props[0].game;
check('board: the full names in the game title are in names too', [...new Set(props.map(p => p.game))].every(g => g.split(' @ ').every(side => names[side.toLowerCase().replace(/[^a-z0-9]/g, '')])), game);
check('board: a player\'s listed games are all against clubs of the table', rows.every(x => nfl.teams[x.t]));

// ---- the board's player list carries the roster position as a third item ----
const list = (await get('/api/players?sport=NFL')).json.players;
check('players: every football entry has three items, the third a string', list.length > 0 && list.every(e => e.length === 3 && typeof e[2] === 'string'));
const blanks = list.filter(e => e[2] === '');
check('players: a few have no position (the app falls back to the vs rows), the rest have one', blanks.length >= 2 && blanks.length < list.length / 2, blanks.length);
check('players: a position agrees with the vs rows (QB, RB or FB, WR, TE; K is no group)', list.every(e => e[2] === '' || (posOf.has(e[0]) ? (posOf.get(e[0]) === 'RB' ? ['RB', 'FB'] : [posOf.get(e[0])]).includes(e[2]) : e[2] === 'K')));
check('players: a blank one is a player the vs rows do group', blanks.every(e => posOf.has(e[0])));
check('players: basketball entries are unchanged (two items)', (await get('/api/players?sport=NBA')).json.players.every(e => e.length === 2));

// ---- the grade the app shows: one football player of each group ----
const rank = (stat, g, club) => {
  const all = clubs.map(c => [c, nfl.teams[c][g][stat]]).filter(([, v]) => v != null).sort((a, b) => a[1] - b[1] || (a[0] < b[0] ? -1 : 1));
  const i = all.findIndex(([c]) => c === club); return { rank: i + 1, count: all.length, value: all[i][1] };
};
console.log('---- expected grades on the mock (Over; the Under is the mirror letter) ----');
let shown = 0;
for (const g of GROUPS) {
  const p = props.find(x => posOf.get(x.player) === g && (g === 'QB' ? x.stat === 'passing_yards' : g === 'RB' ? x.stat === 'rushing_yards' : x.stat === 'receiving_yards'));
  if (!p) { check(`grade: a ${g} prop exists on the board`, false); continue; }
  const club = names[p.opp], own = rank(p.stat, g, club), core = MAIN[g].map(s => rank(s, g, club));
  const overall = Math.round(mean(core.map(c => c.rank)));
  const word = { QB: 'quarterbacks', RB: 'running backs', WR: 'wide receivers', TE: 'tight ends' }[g];
  console.log(`${g}: ${p.player} (${p.team}) ${p.stat} line ${p.line} vs ${club}: ${own.rank} of ${own.count} allows ${own.value} -> Over ${letter(own.rank, own.count)}, Under ${letter(own.count + 1 - own.rank, own.count)}; overall ${letter(overall, core[0].count)} for ${word}`);
  check(`grade: ${g} has a rank for the prop's stat and the three main stats`, own.rank >= 1 && core.every(c => c.rank >= 1)); shown++;
}
check('grade: all four groups are on the board', shown === 4);

// ---- the helper ----
check('helper: /__dvp?nfl=0 makes both tables absent', (await get('/__dvp?nfl=0')).json.ok && (await get('/api/dvp?sport=nfl')).json.dvp === null && (await get('/api/dvp?sport=nflvs')).json.dvp === null);
check('helper: the basketball tables stay while football is absent', (await get('/api/dvp?sport=nba')).json.dvp !== null && (await get('/api/dvp?sport=nbavs')).json.dvp !== null);
check('helper: /__dvp?nfl=1 brings them back', (await get('/__dvp?nfl=1')).json.ok && (await get('/api/dvp?sport=nfl')).json.dvp !== null && (await get('/api/dvp?sport=nflvs')).json.dvp !== null);
const nba = (await get('/api/dvp?sport=nba')).json.dvp;
check('basketball: the table is as before (30 clubs, G, F and C)', Object.keys(nba.teams).length === 30 && Object.keys(nba.teams.BOS).join() === 'G,F,C');

console.log(`\n${pass} passed, ${fail} failed`);
stop();
process.exit(fail ? 1 : 0);

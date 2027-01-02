#!/usr/bin/env node
// Local stand-in for the props-board API, so the app can be developed and tested without the
// live site or a real account. Every player and number here is made up.
//
//   node MockServer/server.mjs            -> http://localhost:8787
//
// Log in with the test account in MockServer/seed.json, or with Discord (a made-up one: see discord.mjs). Point the app at it from the login
// screen's "Server" field, or launch the Simulator build with:
//   xcrun simctl launch booted Mr.Tea.PropsBoard -props.serverURL http://localhost:8787

import './clock.mjs';      // first, so every module below reads the (possibly shifted) clock
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { makeDiscord } from './discord.mjs';
import { makeGameApi } from './game.mjs';
import { makeLeaderboard } from './leaderboard.mjs';
import { makeCollegeApi } from './college.mjs';
import { makePosRankApi } from './posrank.mjs';
import { makeGameLogApi } from './gamelog.mjs';
import { makeMovers, plantStories } from './movers.mjs';
import { makeNflTables } from './nfl.mjs';
import { makeGameLinks } from './gamelinks.mjs';
import { SOCCER, SOCCER_SCHEDULE, SOCCER_SEASON_GAMES, SOCCER_GAP_DAYS, SOCCER_ROLES, SOCCER_NO_NUMBERS, SOCCER_LINE, soccerLeague, soccerPool, soccerBase, soccerGame, soccerKey, makeSoccerApi } from './soccer.mjs';
const HERE = path.dirname(fileURLToPath(import.meta.url));
const SEED = JSON.parse(fs.readFileSync(path.join(HERE, 'seed.json'), 'utf8'));
const PORT = Number(process.env.PORT || 8787);
// Optional: SITE_DIR=/path/to/the/website/folder also serves that folder's page at /, so the website
// itself can be previewed against this mock. Its service worker is left out, so nothing is cached.
const SITE_DIR = process.env.SITE_DIR || '';
const SITE_TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.png': 'image/png', '.webmanifest': 'application/manifest+json', '.json': 'application/json' };

// ---------- deterministic randomness ----------
const hash = s => { let h = 2166136261; for (const c of String(s)) { h ^= c.charCodeAt(0); h = Math.imul(h, 16777619); } return h >>> 0; };
const rng = seed => { let a = hash(seed); return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; };
const normal = (r, mean, sd) => mean + sd * Math.sqrt(-2 * Math.log(1 - r() + 1e-12)) * Math.cos(2 * Math.PI * r());
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
const median = a => { if (!a.length) return 0; const b = [...a].sort((x, y) => x - y), m = b.length >> 1; return b.length % 2 ? b[m] : (b[m - 1] + b[m]) / 2; };
const mean = a => a.length ? a.reduce((p, c) => p + c, 0) / a.length : 0;
const round1 = v => Math.round(v * 10) / 10;
const nhlId = p => 8470000 + hash(p.name) % 9000;                 // a skater's id: the shot table and the position tables (posrank.mjs) share it
const norm = s => String(s || '').toLowerCase().replace(/[^a-z]/g, '');

// ---------- leagues ----------
// [board abbreviation, key used by the defence tables, city, nickname]
const NBA = [['ATL','ATL','Atlanta','Hawks'],['BOS','BOS','Boston','Celtics'],['BKN','BKN','Brooklyn','Nets'],['CHA','CHA','Charlotte','Hornets'],['CHI','CHI','Chicago','Bulls'],['CLE','CLE','Cleveland','Cavaliers'],['DAL','DAL','Dallas','Mavericks'],['DEN','DEN','Denver','Nuggets'],['DET','DET','Detroit','Pistons'],['GSW','GS','Golden State','Warriors'],['HOU','HOU','Houston','Rockets'],['IND','IND','Indiana','Pacers'],['LAC','LAC','LA','Clippers'],['LAL','LAL','Los Angeles','Lakers'],['MEM','MEM','Memphis','Grizzlies'],['MIA','MIA','Miami','Heat'],['MIL','MIL','Milwaukee','Bucks'],['MIN','MIN','Minnesota','Timberwolves'],['NOP','NO','New Orleans','Pelicans'],['NYK','NY','New York','Knicks'],['OKC','OKC','Oklahoma City','Thunder'],['ORL','ORL','Orlando','Magic'],['PHI','PHI','Philadelphia','76ers'],['PHX','PHX','Phoenix','Suns'],['POR','POR','Portland','Trail Blazers'],['SAC','SAC','Sacramento','Kings'],['SAS','SA','San Antonio','Spurs'],['TOR','TOR','Toronto','Raptors'],['UTA','UTAH','Utah','Jazz'],['WAS','WSH','Washington','Wizards']]
  .map(([ab, key, city, nick]) => ({ ab, key, name: `${city} ${nick}`, nick }));
const T = (ab, name) => ({ ab, key: ab, name, nick: name.split(' ').pop() });
const NFL = [T('NYG','New York Giants'), T('DET','Detroit Lions'), T('GB','Green Bay Packers'), T('CHI','Chicago Bears'), T('DAL','Dallas Cowboys'), T('PHI','Philadelphia Eagles'), T('MIN','Minnesota Vikings'), T('WAS','Washington Commanders')];
const NHL = [T('EDM','Edmonton Oilers'), T('WSH','Washington Capitals'), T('TOR','Toronto Maple Leafs'), T('FLA','Florida Panthers'), T('BOS','Boston Bruins'), T('NSH','Nashville Predators'), T('VGK','Vegas Golden Knights'), T('WPG','Winnipeg Jets')];
const NCAAB = [T('COR','Cornell Big Red'), T('WASH','Washington'), T('GONZ','Gonzaga Bulldogs'), T('ARIZ','Arizona Wildcats'), T('UCLA','UCLA Bruins'), T('ORE','Oregon Ducks')];
const LEAGUE = { NBA, NFL, NHL, NCAAB, UCL: soccerLeague('UCL'), MLS: soccerLeague('MLS') };   // the two soccer sports: see soccer.mjs
const team = (sport, ab) => LEAGUE[sport].find(t => t.ab === ab);

const HOUR = 3600e3;
const START = Math.ceil(Date.now() / HOUR) * HOUR;
const at = h => new Date(START + h * HOUR).toISOString();
const SCHEDULE = [
  { sport: 'NBA', away: 'NOP', home: 'TOR', t: at(2.5) }, { sport: 'NBA', away: 'CLE', home: 'BOS', t: at(3) },
  { sport: 'NBA', away: 'GSW', home: 'PHX', t: at(4) }, { sport: 'NBA', away: 'MIN', home: 'DEN', t: at(5.5) },
  { sport: 'NFL', away: 'NYG', home: 'DET', t: at(3.25) }, { sport: 'NFL', away: 'GB', home: 'CHI', t: at(27) },
  { sport: 'NHL', away: 'EDM', home: 'WSH', t: at(2) }, { sport: 'NHL', away: 'TOR', home: 'FLA', t: at(2.5) },
  { sport: 'NCAAB', away: 'COR', home: 'WASH', t: at(5) },
  ...SOCCER_SCHEDULE.map(g => ({ sport: g.sport, away: g.away, home: g.home, t: at(g.h) })),
].map(g => ({ ...g, game: `${team(g.sport, g.away).name} @ ${team(g.sport, g.home).name}` }));

// ---------- players ----------
const FIRST = 'Avery Blake Cal Dario Eli Finn Gabe Hollis Ira Jude Kai Lane Milo Nico Omar Pax Quinn Reid Seth Tobin Uri Vance Wes Xavi Yuri Zane Arlo Beck Cruz Dane Emery Flynn Gray Hale Idris Jett Knox Luca Marek Noel Otis Penn Rafe Sol Teo Ugo Vito Wynn'.split(' ');
const LAST = 'Abbott Barlow Castell Draper Eastman Fenwick Garrick Hollowell Ingram Jarvis Kessler Lockwood Marlow Northcott Oakes Prescott Quimby Radcliff Sandoval Thackeray Underhill Vasquez Whitlock Yarrow Zeller Ashby Brannock Colfax Dunmore Ellery Farrow Glover Hartwell Irby Jennings Keane Langley Mercer Nash Orton Pike Rowan Sterling Thorne Upton Vaughn Wilder'.split(' ');
const usedNames = new Set();
function makeName(seed) {
  const r = rng('name' + seed);
  for (let i = 0; i < 200; i++) {
    const n = `${FIRST[Math.floor(r() * FIRST.length)]} ${LAST[Math.floor(r() * LAST.length)]}`;
    if (!usedNames.has(n)) { usedNames.add(n); return n; }
  }
  return 'Player ' + seed;
}

const SEASON_GAMES = { NBA: 28, NFL: 14, NHL: 34, NCAAB: 12, ...SOCCER_SEASON_GAMES };
const GAP_DAYS = { NBA: 2.3, NFL: 7, NHL: 2.2, NCAAB: 4, ...SOCCER_GAP_DAYS };
const NBA_ROLES = [['G', 1], ['G', 0.8], ['G', 0.5], ['F', 0.9], ['F', 0.55], ['C', 0.85], ['C', 0.45]];
const NBA_COMBOS = { 'points+assists': ['points','assists'], 'points+rebounds': ['points','rebounds'], 'points+rebounds+assists': ['points','rebounds','assists'], 'rebounds+assists': ['rebounds','assists'], 'blocks+steals': ['blocks','steals'] };

function baseStats(sport, pos, w) {
  if (SOCCER[sport]) return soccerBase(pos, w);
  if (sport === 'NBA' || sport === 'NCAAB') {
    const k = sport === 'NBA' ? 1 : 0.7;
    return {
      points: [k * (8 + 20 * w), 0.3], rebounds: [k * (pos === 'C' ? 6 + 6 * w : pos === 'F' ? 4 + 4 * w : 2.5 + 2.5 * w), 0.35],
      assists: [k * (pos === 'G' ? 3 + 5 * w : pos === 'F' ? 2 + 2 * w : 1.5 + 2 * w), 0.4],
      threePointersMade: [pos === 'G' ? 1.2 + 2 * w : pos === 'F' ? 1 + 1.2 * w : 0.3, 0.6],
      steals: [0.6 + 0.8 * w, 0.8], blocks: [pos === 'C' ? 0.8 + 1.2 * w : pos === 'F' ? 0.4 + 0.5 * w : 0.2 + 0.2 * w, 0.9],
    };
  }
  if (sport === 'NFL') return ({
    QB: { passing_yards: [240, 0.2], passing_touchdowns: [1.7, 0.6], rushing_yards: [18, 0.7] },
    RB: { rushing_yards: [70, 0.35], receiving_yards: [22, 0.6], receiving_receptions: [3, 0.5] },
    WR: { receiving_yards: [45 + 35 * w, 0.45], receiving_receptions: [3.5 + 3 * w, 0.4] },
    TE: { receiving_yards: [40, 0.5], receiving_receptions: [3.8, 0.4] },
    K: { kicking_totalPoints: [7.5, 0.4] },
  })[pos];
  return pos === 'G' ? { goalie_saves: [27, 0.22] }
    : { points: [0.5 + 0.8 * w, 1], assists: [0.3 + 0.5 * w, 1.1], shots_onGoal: [2 + 1.6 * w, 0.5] };
}

// Hockey's three stats that have game logs but (almost) no sportsbook lines: hits, blocked shots and face-off wins
// (props-board-site/tests/hockey_stats_contract.md). Only a center gets face-off wins, as on the real site, where the
// daily hockey job leaves them out for a skater who hardly takes a draw. /api/detail answers for them like for any
// other stat (this season, head-to-head, last season), also when the board has no row of the stat.
const HOCKEY_EXTRA = ['hits', 'blocks', 'faceOffs_won'];
const isHockeyExtra = (sport, stat) => sport === 'NHL' && HOCKEY_EXTRA.includes(stat);
// ...and three more that are Game Log columns only, never props: time on ice (minutes), penalty minutes and plus/minus
const HOCKEY_LOG_ONLY = ['toi', 'penaltyMinutes', 'plusMinus'];
const iceMinutes = min => Math.round(Math.round(clamp(8 + min * 0.36, 8, 27) * 60) / 60 * 100) / 100;   // whole seconds, then minutes to two places: the same number the game page's box score has for that game
function hockeyLogOnly(r, min) {
  return { toi: iceMinutes(min), penaltyMinutes: r() < 0.12 ? 2 : r() < 0.03 ? 4 : 0, plusMinus: clamp(Math.round(normal(r, 0, 1.2)), -4, 4) };
}
function hockeyExtras(r, pos, w) {
  const one = (m, cv) => Math.max(0, Math.round(normal(r, m, Math.max(0.7, m * cv))));
  const out = { hits: one(pos === 'D' ? 1.8 : 1.3 + 0.9 * (1 - w), 0.6), blocks: one(pos === 'D' ? 1.9 : 0.6, 0.6) };
  if (pos === 'C') out.faceOffs_won = one(6 + 6 * w, 0.35);
  return out;
}
// A few defensemen have a blocked-shots line, at DraftKings only: the one sportsbook that posts them.
const hasBlocksLine = p => p.sport === 'NHL' && p.pos === 'D' && hash('blk' + p.name) % 2 === 0;

function combos(sport, v) {
  if (sport === 'NBA') for (const [k, parts] of Object.entries(NBA_COMBOS)) v[k] = parts.reduce((a, p) => a + v[p], 0);
  if (sport === 'NCAAB') for (const k of ['points+assists', 'points+rebounds', 'points+rebounds+assists']) v[k] = NBA_COMBOS[k].reduce((a, p) => a + v[p], 0);
  if (sport === 'NHL' && v.points != null) v['goals+assists'] = v.points;
  return v;
}

const PLAYERS = [];   // { name, sport, team (board abbr), key, pos, w, base, log: [{ meta, vals, min }] newest first }
function buildTeam(sport, t, opp) {
  const soc = SOCCER[sport];
  const roles = soc ? SOCCER_ROLES : sport === 'NBA' ? NBA_ROLES
    : sport === 'NFL' ? [['QB', 1], ['RB', 0.9], ['WR', 1], ['WR', 0.5], ['TE', 0.7], ['K', 0.6]]
    : sport === 'NHL' ? [['C', 1], ['LW', 0.7], ['RW', 0.5], ['D', 0.4], ['G', 0.8]]
    : [['G', 1], ['G', 0.6], ['F', 0.8], ['C', 0.7]];
  const pool = soc ? soccerPool(sport, t.ab).map(ab => LEAGUE[sport].find(x => x.ab === ab)) : LEAGUE[sport].filter(x => x.ab !== t.ab);
  // one shared schedule per team, so teammates' game tags line up
  const sr = rng('sched' + sport + t.ab), games = [];
  let day = 1;
  for (let i = 0; i < SEASON_GAMES[sport]; i++) {
    const d = new Date(Date.now() - day * 86400e3);
    const o = i === 3 || i === 11 ? opp : pool[Math.floor(sr() * pool.length)];
    games.push({ meta: `${d.getMonth() + 1}/${d.getDate()}|${sr() < 0.5 ? 'vs' : '@'}|${o.key}`, opp: o.key });
    day += Math.max(1, Math.round(GAP_DAYS[sport] + (sr() - 0.5) * 1.6));
  }
  roles.forEach(([pos, w], i) => {
    const name = makeName(`${sport}${t.ab}${i}`), r = rng('log' + name), base = baseStats(sport, pos, w);
    const rx = rng('hkx' + name);   // the hockey extras draw from a stream of their own, so every other number stays as it was
    const ry = rng('hky' + name);   // ...and so do the Game Log's three (time on ice, penalty minutes, plus/minus)
    const log = [], miss = new Map();                                    // soccer: a missed game is null (not in the squad) or 0 (on the bench)
    for (const [gi, g] of games.entries()) {
      if (soc) { const e = soccerGame(r, pos, w, i, gi); if (e.vals) log.push({ meta: g.meta, opp: g.opp, vals: e.vals, min: e.min, sc: e.sc }); else miss.set(g.meta, e.miss); continue; }
      if (r() < (i === 1 ? 0.22 : 0.06)) continue;                       // missed game
      const vals = {};
      for (const [k, [m, cv]] of Object.entries(base)) vals[k] = Math.max(0, Math.round(normal(r, m, Math.max(0.7, m * cv))));
      // keep one game's numbers possible together (the game page adds them up): assists within points, a goal is a shot, threes within points
      if (sport === 'NHL' && vals.points != null) { vals.assists = Math.min(vals.assists, vals.points); vals.shots_onGoal = Math.max(vals.shots_onGoal, vals.points - vals.assists); }
      if (vals.threePointersMade != null) vals.threePointersMade = Math.min(vals.threePointersMade, Math.floor(vals.points / 3));
      if (sport === 'NHL' && pos !== 'G') Object.assign(vals, hockeyExtras(rx, pos, w));
      const min = Math.round(clamp(normal(r, 18 + 18 * w, 4), 6, 44));
      if (sport === 'NHL' && pos !== 'G') Object.assign(vals, hockeyLogOnly(ry, min));
      log.push({ meta: g.meta, opp: g.opp, vals: combos(sport, vals), min });
    }
    PLAYERS.push({ name, sport, team: t.ab, key: t.key, pos, w, base, log, ...(soc ? { tg: games, miss } : {}) });
  });
}
for (const g of SCHEDULE) {
  const a = team(g.sport, g.away), h = team(g.sport, g.home);
  buildTeam(g.sport, a, h); buildTeam(g.sport, h, a);
}
plantStories({ PLAYERS, rng, combos });   // a few players' newest games, so every Market Movers list has rows (movers.mjs)
const findPlayer = (name, sport) => PLAYERS.find(p => p.name === name && (!sport || p.sport === sport));

// ---------- props ----------
const BOOKS = ['draftkings', 'fanduel', 'betmgm', 'caesars', 'espnbet'];
const american = p => { p = clamp(p, 0.04, 0.96); const v = p >= 0.5 ? -Math.round(100 * p / (1 - p)) : Math.round(100 * (1 - p) / p); return (v > 0 ? '+' : '') + v; };
const implied = a => { const n = parseFloat(a); return n < 0 ? -n / (-n + 100) : 100 / (n + 100); };
const pct = (vals, n, line, under) => { const a = vals.slice(0, n); if (!a.length) return null; const hit = a.filter(v => under ? v < line : v > line).length; return Math.round(100 * hit / a.length); };
const oldMeetings = (p, stat, n) => { const r = rng('h2h' + p.name + stat), [m, cv] = statBase(p, stat); return Array.from({ length: n }, () => Math.max(0, Math.round(normal(r, m, Math.max(0.7, m * cv))))); };
function statBase(p, stat) {
  if (p.base[stat]) return p.base[stat];
  const parts = stat === 'goals+assists' && p.base.points ? ['points'] : stat.split('+');
  return [parts.reduce((a, k) => a + (p.base[k] ? p.base[k][0] : 0), 0), 0.3];
}

// Last season and head-to-head of hockey's three extra stats, as the hockey job writes them on the real site: head-to-head is
// this season's meetings and then last season's (two made-up ones here), last season is a run of games around his own average.
function extraBase(p, stat) { const v = p.log.map(x => x.vals[stat]).filter(x => x != null); return [v.length ? mean(v) : 0, 0.6]; }
function extraOld(p, stat, n) { const r = rng('h2hx' + p.name + stat), [m, cv] = extraBase(p, stat); return Array.from({ length: n }, () => Math.max(0, Math.round(normal(r, m, Math.max(0.7, m * cv))))); }

const UPDATED = new Date(START - 2 * HOUR).toISOString().replace(/\.\d+Z$/, 'Z');
const ROWS = [];
for (const g of SCHEDULE) {
  for (const p of PLAYERS.filter(x => x.sport === g.sport && (x.team === g.away || x.team === g.home))) {
    const oppTeam = team(g.sport, p.team === g.away ? g.home : g.away);
    for (const stat of Object.keys(p.log[0] ? p.log[0].vals : {})) {
      const extra = isHockeyExtra(p.sport, stat);
      if (extra && !(stat === 'blocks' && hasBlocksLine(p))) continue;   // no sportsbook line: the stat lives on the player's card only
      if (p.sport === 'NHL' && HOCKEY_LOG_ONLY.includes(stat)) continue;   // a Game Log column only
      const r = rng('prop' + p.name + stat), vals = p.log.map(x => x.vals[stat]);
      const med = median(vals.slice(0, 20));
      const main = Math.max(0.5, Math.floor(med) + (r() < 0.55 ? 0.5 : -0.5));
      const lines = [[main, 1]];
      if (main >= 6 && r() < 0.4) lines.push([Math.max(0.5, main - (main >= 20 ? 3 : 2)), 0]);
      if (extra) lines.splice(0, lines.length, [1.5, 1]);   // DraftKings posts blocked shots at 1.5
      for (const [line, isMain] of lines) {
        const h2hVals = p.log.filter(x => x.opp === oppTeam.key).map(x => x.vals[stat]).concat(extra ? extraOld(p, stat, 2) : oldMeetings(p, stat, 6));
        const season = pct(vals, 999, line, false) ?? 50;
        const fair = clamp(0.25 + 0.5 * season / 100, 0.22, 0.82);
        const n = isMain ? 1 + Math.floor(r() * 5) : 1;
        const picked = extra ? ['draftkings'] : [...BOOKS].sort(() => r() - 0.5).slice(0, n);
        const outlier = n >= 3 && r() < 0.3 ? picked[0] : null;
        const books = picked.map(b => {
          const over = american(fair * 1.045 + (r() - 0.5) * 0.03 - (b === outlier ? 0.06 : 0));
          const under = american((1 - fair) * 1.045 + (r() - 0.5) * 0.03);
          return r() < 0.18 ? `${b}|${over}` : `${b}|${over}/${under}`;
        });
        const best = [...books].sort((x, y) => implied(x.split('|')[1]) - implied(y.split('|')[1]))[0].split('|')[0];
        const row = {
          avg_l10: round1(mean(vals.slice(0, 10))), avg_l5: round1(mean(vals.slice(0, 5))), book: best, books: books.join(','),
          game: g.game, game_time: g.t, hit_h2h: pct(h2hVals, 999, line, false), hit_l10: pct(vals, 10, line, false),
          hit_l20: pct(vals, 20, line, false), hit_l30: pct(vals, 30, line, false), hit_l5: pct(vals, 5, line, false),
          hit_season: pct(vals, 999, line, false), is_main: isMain, line, opp: oppTeam.nick.toLowerCase(), player: p.name,
          spark: JSON.stringify(vals.slice(0, 10)), sport: g.sport, stat, team: p.team, updated_at: UPDATED,
        };
        row._und = { und_h2h: pct(h2hVals, 999, line, true), und_l10: pct(vals, 10, line, true), und_l20: pct(vals, 20, line, true), und_l30: pct(vals, 30, line, true), und_l5: pct(vals, 5, line, true), und_season: pct(vals, 999, line, true) };
        row._pos = p.pos;
        ROWS.push(row);
      }
    }
  }
}
// soccer props the feed has no numbers for (passes, tackles): on the board with a line and prices, but no hit rates and no bars
for (const g of SCHEDULE.filter(x => SOCCER[x.sport])) {
  for (const p of PLAYERS.filter(x => x.sport === g.sport && (x.team === g.away || x.team === g.home) && (x.pos === 'M' || x.pos === 'D'))) {
    const oppTeam = team(g.sport, p.team === g.away ? g.home : g.away);
    for (const [stat, base] of Object.entries(SOCCER_NO_NUMBERS)) {
      const r = rng('prop' + p.name + stat), line = stat === 'passes' ? base + 5 * Math.floor(r() * 4) : base;
      const books = [...BOOKS].sort(() => r() - 0.5).slice(0, 2).map(b => `${b}|${american(0.5 + (r() - 0.5) * 0.1)}/${american(0.5 + (r() - 0.5) * 0.1)}`);
      const row = { avg_l10: null, avg_l5: null, book: books[0].split('|')[0], books: books.join(','), game: g.game, game_time: g.t, hit_h2h: null, hit_l10: null,
        hit_l20: null, hit_l30: null, hit_l5: null, hit_season: null, is_main: 1, line, opp: oppTeam.nick.toLowerCase(), player: p.name,
        spark: null, sport: g.sport, stat, team: p.team, updated_at: UPDATED };
      row._und = { und_h2h: null, und_l10: null, und_l20: null, und_l30: null, und_l5: null, und_season: null };
      row._pos = p.pos;
      ROWS.push(row);
    }
  }
}
const wkey = x => [x.game, x.player, x.stat, x.line == null ? '' : Number(x.line), x.game_time || ''].join('\u0001');
const publicRow = (row, side) => { const { _und, _pos, ...rest } = row; return side && side !== 'over' ? { ...rest, ..._und } : rest; };

// ---------- per-account state (in memory) ----------
// accounts, sessions, each account's starred picks and saved filters: see discord.mjs
let failWatch = 0;              // test helper: how many of the next watchlist saves to refuse (see /__failwatch)
let shortSeason = 0;            // test helper: when set, every game log is cut to this many games (see /__short)
let emptyBoard = false;         // test helper: when on, the board has no props at all (see /__empty)
let oldCard = false;            // test helper: when on, /api/nbacard refuses football and hockey, as a server from before round 20 does (see /__oldcard)
let noSoccerTables = false;     // test helper: when on, every soccer table is missing, as before the soccer job has run (see /__nosoccer)
const RECORD_SAMPLES = (() => {
  const src = ROWS.filter(r => r.is_main && r.sport === 'NBA').slice(0, 4), results = ['hit', 'miss', 'push', 'dnp'];
  return src.map((r, i) => {
    const result = results[i], side = i === 1 ? 'under' : 'over';
    const line = result === 'push' ? Math.ceil(r.line) : r.line;          // a push needs a whole-number line
    const past = side === 'under' ? -1 : 1;                               // which way beats the line
    const actual = result === 'dnp' ? null : result === 'push' ? line : line + past * (result === 'hit' ? 2.5 : -1.5);
    return { game: r.game, player: r.player, stat: r.stat, line, sport: r.sport, team: r.team, books: r.books, side,
      game_time: new Date(START - (26 + i * 24) * HOUR).toISOString(), result, actual };
  });
})();

// ---------- reference tables ----------
function dvpTable() {
  const teams = {}, recent = {}, names = {};
  for (const t of NBA) {
    const r = rng('dvp' + t.key);
    const spread = (lo, hi) => round1(lo + r() * (hi - lo));
    teams[t.key] = {
      G: { n: 31, points: spread(44, 54), rebounds: spread(12, 16), assists: spread(13, 17), threePointersMade: spread(5.5, 8), steals: spread(3.5, 5), blocks: spread(1.2, 2.2) },
      F: { n: 31, points: spread(36, 46), rebounds: spread(15, 19), assists: spread(6, 9), threePointersMade: spread(4, 6), steals: spread(2.5, 3.6), blocks: spread(1.4, 2.4) },
      C: { n: 31, points: spread(18, 26), rebounds: spread(11, 15), assists: spread(4, 6), threePointersMade: spread(0.5, 1.5), steals: spread(1, 1.7), blocks: spread(1.2, 2) },
    };
    recent[t.key] = Array.from({ length: 5 }, (_, i) => {
      const d = new Date(Date.now() - (1 + i * 2) * 86400e3), f = 98 + Math.floor(r() * 30), a = 98 + Math.floor(r() * 30);
      return { d: d.toISOString().slice(0, 10), o: NBA[Math.floor(r() * NBA.length)].key, h: r() < 0.5 ? 'home' : 'away', f, a, w: f > a };
    });
    names[norm(t.name)] = t.key; names[norm(t.nick)] = t.key; names[norm(t.name.replace(/\s+\S+$/, ''))] = t.key;
  }
  return { games: 478, teams, recent, names };
}
function vsTable() {
  const vs = {};
  for (const t of NBA) vs[t.key] = { G: [], F: [], C: [] };
  const r = rng('vs');
  for (const p of PLAYERS.filter(x => x.sport === 'NBA')) {
    for (const g of p.log.slice(0, 6)) {
      if (!vs[g.opp]) continue;
      const d = new Date(Date.now() - (1 + Math.floor(r() * 14)) * 86400e3).toISOString().slice(0, 10);
      vs[g.opp][p.pos].push({ n: p.name, p: p.pos, m: g.min, points: g.vals.points, rebounds: g.vals.rebounds, assists: g.vals.assists, threePointersMade: g.vals.threePointersMade, d, t: p.key });
    }
  }
  return { vs };
}
// Team records and league rankings, in the shape the daily job uploads as "dvp:nbateam".
const DIVISIONS = { Atlantic: 'BOS BKN NY PHI TOR', Central: 'CHI CLE DET IND MIL', Southeast: 'ATL CHA MIA ORL WSH', Northwest: 'DEN MIN OKC POR UTAH', Pacific: 'GS LAC LAL PHX SAC', Southwest: 'DAL HOU MEM NO SA' };
function teamTable() {
  const divs = {}; for (const [d, list] of Object.entries(DIVISIONS)) for (const t of list.split(' ')) divs[t] = d;
  // second-chance points are 0 for every team, as in the real table: clients are expected to drop that row
  const RANGE = { efg: [50, 58], tov: [11.5, 16.5], orb: [22, 32], ftr: [20, 30], pts: [104, 122], fg: [43, 50], fg2: [50, 58], fg3: [32, 39.5], ft: [72, 83], reb: [40, 48],
                  blk: [3.5, 6.5], stl: [6, 9.5], ato: [1.4, 2.2], paint: [40, 56], fb: [10, 19], sc: [0, 0], ts: [54, 61], pace: [96, 103] };
  const KEYS = Object.keys(RANGE), teams = {};
  for (const t of NBA) {
    const r = rng('team' + t.key);
    const side = () => Object.fromEntries(KEYS.map(k => { const [lo, hi] = RANGE[k], v = lo + r() * (hi - lo); return [k, k === 'ato' ? Math.round(v * 100) / 100 : round1(v)]; }));
    const off = side(), def = side(), div = {};
    for (const d of Object.keys(DIVISIONS)) { const n = d === divs[t.key] ? 6 : 5, w = Math.floor(r() * (n + 1)); div[d] = [w, n - w]; }
    const W = Object.values(div).reduce((a, x) => a + x[0], 0), L = Object.values(div).reduce((a, x) => a + x[1], 0), G = W + L;
    const hw = Math.min(W, Math.round(W * (0.5 + r() * 0.2))), hl = Math.min(L, (G >> 1) - hw < 0 ? 0 : Math.min(L, (G >> 1) - hw));
    const q = {};
    for (const k of ['1Q', '2Q', '1H', '3Q', '4Q', '2H']) { const tied = k.endsWith('H') ? 0 : Math.floor(r() * 4), w = Math.floor(r() * (G - tied + 1)); q[k] = [w, G - tied - w, tied]; }
    teams[t.key] = { G, off, def, q, div, hv: { home: [hw, hl], away: [W - hw, L - hl] }, pace: round1((off.pace + def.pace) / 2) };
  }
  // rank 1 = best: on offence a high number is good except turnovers; on defence it is the other way round
  for (const sd of ['off', 'def']) for (const k of KEYS) {
    const lowIsGood = (k === 'tov') === (sd === 'off');
    Object.keys(teams).sort((a, b) => lowIsGood ? teams[a][sd][k] - teams[b][sd][k] : teams[b][sd][k] - teams[a][sd][k])
      .forEach((t, i) => { (teams[t][sd + 'r'] ||= {})[k] = i + 1; });
  }
  return { games: 478, teams, divs };
}
const NFLT = makeNflTables({ PLAYERS, rng, round1 });   // football defense tables: see nfl.mjs
let nflTables = true;               // test helper: when off, the football tables are missing, as before the nightly job has posted them (see /__dvp)
const DVP = { nba: dvpTable(), nbavs: vsTable(), nfl: NFLT.nfl, nflvs: NFLT.nflvs, nbateam: teamTable(), logos: { NCAAB: { COR: '172', WASH: '264', 'n:cornellbigred': '172', 'n:washington': '264' }, WNCAAB: {} } };

// ---------- http ----------
const send = (res, code, body, headers = {}) => { const s = JSON.stringify(body); res.writeHead(code, { 'content-type': 'application/json', 'cache-control': 'no-store', ...headers }); res.end(s); };
const readBody = req => new Promise(resolve => { let s = ''; req.on('data', c => { s += c; if (s.length > 1e6) req.destroy(); }); req.on('end', () => { try { resolve(JSON.parse(s || '{}')); } catch { resolve({}); } }); });

function propsQuery(q, watch) {
  const has = k => q.has(k) && q.get(k) !== '';
  const num = k => Number(q.get(k));
  const side = q.get('side') || 'over';
  let rows = ROWS.filter(r => {
    if (has('sport') && r.sport !== q.get('sport')) return false;
    if (has('stat') && r.stat !== q.get('stat')) return false;
    if (has('search')) { const s = q.get('search').toLowerCase(); if (!`${r.player} ${r.team} ${r.stat} ${r.game}`.toLowerCase().includes(s)) return false; }
    if (has('book') && !r.books.split(',').some(b => b.startsWith(q.get('book') + '|'))) return false;
    if (has('team') && !q.get('team').split(',').includes(r.team)) return false;
    if (has('pos') && r._pos !== q.get('pos')) return false;
    if (has('min_line') && !(r.line >= num('min_line'))) return false;
    if (has('max_line') && !(r.line <= num('max_line'))) return false;
    for (const w of ['l5', 'l10', 'l20', 'season']) {
      if (has('min_' + w) && !(r['hit_' + w] != null && r['hit_' + w] >= num('min_' + w))) return false;
    }
    for (const w of ['l5', 'l10', 'l20', 'l30', 'season']) {
      if (has('minu_' + w) && !(r._und['und_' + w] != null && r._und['und_' + w] >= num('minu_' + w))) return false;
      if (has('either_' + w) && !(Math.max(r['hit_' + w] ?? -1, r._und['und_' + w] ?? -1) >= num('either_' + w))) return false;
    }
    if (q.get('alt') === 'main' && !r.is_main) return false;
    if (q.get('alt') === 'alt' && r.is_main) return false;
    if (q.get('wl') === '1' && !watch.has(wkey(r))) return false;
    if (has('game') && r.game !== q.get('game')) return false;
    if (has('from') && !(r.game_time >= q.get('from'))) return false;
    if (has('to') && !(r.game_time < q.get('to'))) return false;
    return true;
  });
  const key = q.get('sort') || 'hit_l10', sign = q.get('dir') === 'asc' ? 1 : -1;
  // a hit-rate sort follows the side being shown
  const val = r => {
    if (!key.startsWith('hit_') || side === 'over') return r[key];
    const u = r._und['und_' + key.slice(4)];
    return side === 'under' ? u : (r[key] == null && u == null ? null : Math.max(r[key] ?? -1, u ?? -1));
  };
  rows.sort((a, b) => {
    const x = val(a), y = val(b);
    if (x == null && y == null) return 0; if (x == null) return 1; if (y == null) return -1;
    return (typeof x === 'number' ? x - y : String(x).localeCompare(String(y))) * sign || a.player.localeCompare(b.player);
  });
  const limit = clamp(Number(q.get('limit')) || 200, 1, 500), offset = Math.max(0, Math.floor(Number(q.get('offset')) || 0));   // at most 500 rows a page, like the real server
  return { rows: rows.slice(offset, offset + limit).map(r => publicRow(r, side)), total: rows.length };
}

function detail(q) {
  const p = findPlayer(q.get('player'), q.get('sport')), stat = q.get('stat');
  if (!p) return { vals: [], meta: [], h2h: [], h2hMeta: [], prev: [], opp: null };
  const g = SCHEDULE.find(x => x.game === q.get('game'));
  const opp = g ? team(p.sport, p.team === g.away ? g.home : g.away) : null;
  if (SOCCER[p.sport] && !p.log.some(x => x.vals[stat] != null)) return { vals: [], meta: [], h2h: [], h2hMeta: [], prev: [], opp: opp ? opp.nick.toLowerCase() : null };   // passes, tackles: no numbers
  const sr = soccerRealDetail(p, stat, opp); if (sr) return sr;                // development: a real soccer player's games
  if (isHockeyExtra(p.sport, stat)) {   // the hockey job's rows: this season's games, head-to-head over this season and last, and last season
    const lg = (shortSeason > 0 ? p.log.slice(0, shortSeason) : p.log).filter(x => x.vals[stat] != null), oppKey = opp ? opp.nick.toLowerCase() : null;
    if (!lg.length) return { vals: [], meta: [], h2h: [], h2hMeta: [], prev: [], opp: oppKey };   // a goalie, or face-off wins of a skater who takes none
    const meet = opp ? p.log.filter(x => x.opp === opp.key && x.vals[stat] != null) : [], old = opp ? extraOld(p, stat, 2) : [];
    const rp = rng('prevx' + p.name + stat), [m, cv] = extraBase(p, stat);
    return { vals: lg.map(x => x.vals[stat]), meta: lg.map(x => x.meta),
      h2h: meet.map(x => x.vals[stat]).concat(old), h2hMeta: meet.map(x => x.meta).concat(old.map((_, i) => `${['3/14', '11/20', '10/9'][i % 3]}|${i % 2 ? '@' : 'vs'}|${opp.key}`)),   // last season's meetings, newest first
      prev: Array.from({ length: 60 }, () => Math.max(0, Math.round(normal(rp, m * 0.95, Math.max(0.7, m * cv))))), opp: oppKey };
  }
  const vsOpp = opp ? p.log.filter(x => x.opp === opp.key) : [];
  const old = opp ? oldMeetings(p, stat, 6) : [];
  const r = rng('prev' + p.name + stat), [m, cv] = statBase(p, stat);
  // a player just back from a long absence has a season of one or two games: /__short makes everyone look like that
  const log = shortSeason > 0 ? p.log.slice(0, shortSeason) : p.log;
  const cr = collegeRealDetail(p, stat); if (cr) return cr;                     // development: a real college player's games
  const real = realGames(p), keys = real && (REAL_STAT[p.sport] || {})[stat];   // development: this player's bars are a real player's games
  if (real && keys && real.games.length) {
    const st = x => x.gm.pl[real.gp.id].st;
    return { vals: real.games.map(x => keys.reduce((a, k) => a + (st(x)[k] ?? 0), 0)), meta: real.games.map(real.tag), h2h: [], h2hMeta: [], prev: [], opp: opp ? opp.nick.toLowerCase() : null };
  }
  return {
    vals: gameLogApi.extra(p, stat, log) ?? log.map(x => x.vals[stat] ?? 0), meta: log.map(x => x.meta),
    h2h: vsOpp.map(x => x.vals[stat] ?? 0).concat(old),
    h2hMeta: vsOpp.map(x => x.meta).concat(old.map((_, i) => `${1 + (i * 2) % 12}/${3 + i * 4}|${i % 2 ? '@' : 'vs'}|${opp.key}`)),
    prev: Array.from({ length: 60 }, () => Math.max(0, Math.round(normal(r, m * 0.92, Math.max(0.7, m * cv))))),
    opp: opp ? opp.nick.toLowerCase() : null,
  };
}

function lineHistory(q) {
  const row = ROWS.find(r => r.player === q.get('player') && r.stat === q.get('stat') && r.game === q.get('game') && r.is_main);
  if (!row) return { history: [] };
  const r = rng('lh' + row.player + row.stat), moves = r() < 0.7, drift = row.line >= 10 ? 1 : 0.5, out = [];
  const stamps = r() < 0.15 ? [-1] : [-30, -22, -14, -6, -1];
  stamps.forEach((h, i) => {
    for (const b of row.books.split(',')) {
      const [bk, odds] = b.split('|'), last = i === stamps.length - 1;
      const line = moves && !last ? row.line - drift * (i < 2 ? 2 : 1) + (bk === 'fanduel' && i === 2 ? drift : 0) : row.line;
      const o = odds.split('/').map(v => { const n = parseInt(v, 10) + (last ? 0 : Math.round((r() - 0.5) * 16)); return (n > 0 ? '+' : '') + (n === 0 ? -105 : Math.abs(n) < 100 ? (n < 0 ? -100 : 100) : n); });
      out.push({ book: bk, line: Math.max(0.5, line), over_odds: o.join('/'), seen_at: new Date(START + h * HOUR).toISOString() });
    }
  });
  return { history: out };
}

function oppStat(q) {
  const g = SCHEDULE.find(x => x.game === q.get('game')), sport = q.get('sport'), stat = q.get('stat');
  if (!g) return { rows: [], opp: '', n: 0, avg: 0, over: 0, under: 0 };
  const opp = team(sport, q.get('team') === g.away ? g.home : g.away), line = Number(q.get('line'));
  const r = rng('opp' + opp.key + stat), pool = PLAYERS.filter(p => p.sport === sport && p.team !== opp.ab && p.log[0] && p.log[0].vals[stat] != null);
  const rows = [];
  for (let i = 0; i < 44 && pool.length; i++) {
    const p = pool[Math.floor(r() * pool.length)], [m, cv] = statBase(p, stat);
    const d = new Date(Date.now() - (2 + Math.floor(r() * 50)) * 86400e3);
    rows.push({ player: i % 3 ? p.name : makeNameOnce('opp' + opp.key + i), val: Math.max(0, Math.round(normal(r, m, Math.max(0.7, m * cv)))), mt: `${d.getMonth() + 1}/${d.getDate()}|${r() < 0.5 ? 'vs' : '@'}|${opp.key}` });
  }
  const vals = rows.map(x => x.val);
  return { rows, opp: opp.key, n: rows.length, avg: round1(mean(vals)), over: vals.filter(v => v > line).length, under: vals.filter(v => v < line).length };
}
const extraNames = new Map();
function makeNameOnce(k) { if (!extraNames.has(k)) extraNames.set(k, makeName(k)); return extraNames.get(k); }

// Since round 20 the route also answers for football and hockey, which ask it for teammates (Filter By). Like the real
// route it reads the same four stat names for every sport, so football's `extra` is empty and hockey's holds only
// assists and points; a teammate is listed when he has a log in the stat asked for.
function nbaCard(q) {
  const p = findPlayer(q.get('player'), q.get('sport')), stat = q.get('stat');
  if (!p) return { pos: '', extra: {}, mates: [] };
  const hoops = ['NBA', 'WNBA', 'NCAAB', 'WNCAAB'].includes(p.sport);
  const series = k => ({ vals: p.log.map(x => k === 'minutes' ? x.min : (x.vals[k] ?? 0)), meta: p.log.map(x => x.meta) });
  const has = (m, k) => m.log.some(x => x.vals[k] !== undefined);
  const mates = PLAYERS.filter(m => m.sport === p.sport && m.team === p.team && (hoops || has(m, stat)))
    .map(m => ({ player: m.name, pos: m.pos, vals: m.log.map(x => x.vals[stat] ?? 0), meta: m.log.map(x => x.meta) }));
  const extra = {};
  for (const k of ['minutes', 'points', 'assists', 'threePointersMade']) if (hoops || (k !== 'minutes' && has(p, k))) extra[k] = series(k);
  return { pos: p.pos, extra, mates };
}

function lineup(q) {
  const keys = (q.get('teams') || '').split(','), sport = q.get('sport');
  const asof = new Date(START - 20 * HOUR).toISOString().slice(0, 16) + 'Z';
  return { lineups: keys.map(k => {
    const t = LEAGUE[sport] && LEAGUE[sport].find(x => norm(x.nick) === k || norm(x.name) === k);
    const ps = t ? PLAYERS.filter(p => p.sport === sport && p.team === t.ab) : [];
    return ps.length ? { team: t.key, asof, opp: '', kind: sport === 'NHL' ? 'lines' : sport === 'NFL' ? 'depth' : 'last', p: ps.slice(0, 5).map(p => ({ n: p.name, pos: p.pos })) } : null;
  }) };
}

// Shot zones come from two sources, as on the real board: NBA.com ("pz", "tdz") and ESPN ("pz2", "tdz2").
// Most players have both; a few have ESPN only, and a few have neither, so both fallbacks can be seen.
function zones(q) {
  const p = findPlayer(q.get('player'), 'NBA');
  if (!p) return {};
  const pcts = [0.64, 0.42, 0.41, 0.38, 0.35];
  const build = (label, scale) => {
    const r = rng(label + p.name), shots = [70, 55, 30, 28, 150].map(n => Math.round(n * scale * (0.5 + r())));
    const ranks = [...Array(5)].map(() => 1 + Math.floor(r() * 30));
    return {
      player: shots.map((a, i) => [Math.round(a * (pcts[i] + (r() - 0.5) * 0.1)), a]),
      team: { z: shots.map((a, i) => [Math.round(a * 5 * pcts[i]), a * 5, round1((pcts[i] + (r() - 0.5) * 0.04) * 1000) / 1000, ranks[i]]), la: pcts },
    };
  };
  const nba = build('zones', 1), espn = build('zones-espn', 1.1), kind = hash('zone-sources' + p.name) % 7;
  return {
    pz: kind <= 1 ? null : { n: p.name, t: p.key, z: nba.player, u: round1(15 + 12 * p.w) / 100, m: round1(18 + 18 * p.w), gp: p.log.length },
    tdz: nba.team,
    pz2: kind === 1 ? null : { n: p.name, t: p.key, z: espn.player, u: null, m: null, gp: null },
    tdz2: espn.team,
  };
}

// ---------- hockey: shot chart, shot outcomes, matchup tables ----------
// The same three tables the nightly hockey job posts, in the same shapes: a skater ("pz"), a club
// ("tdz") and the league table (dvp "nhlx"). Zone order everywhere: low left, low, low right,
// boards left, slot, boards right, left, point, right (as the shooter sees the attacking end).
const NHL_CODE = { C: 'C', LW: 'L', RW: 'R', D: 'D' };            // the feed's position letters
const NHL_GROUP = { C: 'C', L: 'W', R: 'W', D: 'D' };
const NHL_SHAPE = {                                                // where each kind of skater shoots from
  D: [0.03, 0.04, 0.01, 0.06, 0.30, 0.02, 0.30, 0.15, 0.09],
  C: [0.07, 0.22, 0.07, 0.05, 0.42, 0.05, 0.05, 0.03, 0.04],
  L: [0.10, 0.16, 0.04, 0.12, 0.36, 0.03, 0.12, 0.03, 0.04],
  R: [0.04, 0.16, 0.10, 0.03, 0.36, 0.12, 0.04, 0.03, 0.12],
};
const isoDay = daysAgo => new Date(Date.now() - daysAgo * 86400e3).toISOString().slice(0, 10);
const metaDay = meta => {                                          // "12/27|vs|TOR" -> this season's date
  const [m, d] = meta.split('|')[0].split('/').map(Number), now = new Date();
  const y = m > now.getMonth() + 2 ? now.getFullYear() - 1 : now.getFullYear();
  return `${y}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
};
const gameApi = makeGameApi({ PLAYERS, LEAGUE, rng, hash, clamp, metaDay, makeNameOnce, norm });   // /api/game: see game.mjs
const gameLogApi = makeGameLogApi({ PLAYERS, rng, normal, getShort: () => shortSeason });   // /api/gamelog and basketball minutes, turnovers and fouls in /api/detail: see gamelog.mjs
const posRankApi = makePosRankApi({ PLAYERS, NHL, rng, hash, norm, nhlId, START, photo: p => lentPhoto(p) });   // nhlrc, nhlrl, nhlrr, nhlrd, nhlrg in /api/dvp: see posrank.mjs
const collegeApi = makeCollegeApi({ PLAYERS, LEAGUE, SCHEDULE, rng, hash, clamp, metaDay, makeNameOnce, norm, getShort: () => shortSeason });   // college tables in /api/dvp: see college.mjs

const soccerApi = makeSoccerApi({ PLAYERS, SCHEDULE, rng, hash, metaDay, getShort: () => shortSeason });   // soccer tables in /api/dvp: see soccer.mjs

// Development: real soccer tables, to see the soccer job's --dry output in the app and on the page.
//   SOCCER_REAL_DIR=<folder of dvp_scx.json and dvp_scp<sport><name>.json>
//   SOCCER_REAL_AS="cal northcott=scpuclbukayosaka"      (mock player = table key; several, separated by ";")
// The mock player then stands in for the real one: his table is the real table and his bars are the real
// player's games. Every other mock player keeps his made-up table.
const SOCCER_REAL_DIR = process.env.SOCCER_REAL_DIR || '';
const soccerFiles = new Map();
const soccerFile = k => {
  if (!soccerFiles.has(k)) { let v = null; try { v = JSON.parse(fs.readFileSync(path.join(SOCCER_REAL_DIR, `dvp_${k}.json`), 'utf8')); } catch {} soccerFiles.set(k, v); }
  return soccerFiles.get(k);
};
const SOCCER_STANDINS = !SOCCER_REAL_DIR ? [] : (process.env.SOCCER_REAL_AS || '').split(';').filter(x => x.includes('=')).map(x => {
  const [mock, key] = x.split('=').map(v => v.trim());
  const p = PLAYERS.find(q => SOCCER[q.sport] && norm(q.name) === norm(mock)), table = soccerFile(norm(key));
  if (!p || !table) { console.log(`SOCCER_REAL_AS: nothing found for "${x}"`); return null; }
  return { p, table };
}).filter(Boolean);
function soccerReal(sportParam) {             // undefined = not a soccer key, no real folder, or a player without a stand-in
  const k = norm(sportParam);
  if (!SOCCER_REAL_DIR || !(k === 'scx' || k.startsWith('scp'))) return undefined;
  if (k === 'scx') return soccerFile('scx') ?? undefined;
  const s = SOCCER_STANDINS.find(q => soccerKey(q.p.sport, q.p.name) === k);
  return s ? { ...s.table, k } : undefined;
}
function soccerRealDetail(p, stat, opp) {     // the stand-in's bars: the real player's games, newest first
  const s = SOCCER_STANDINS.find(q => q.p === p); if (!s) return null;
  const f = SOCCER_LINE[stat], vals = [], meta = [];
  if (f) for (let i = s.table.g.length - 1; i >= 0; i--) { const g = s.table.g[i]; if (Array.isArray(g[9])) { vals.push(f(g[9])); meta.push(`${g[2]}|${g[3] === 'a' ? '@' : 'vs'}|${g[4]}`); } }
  return { vals, meta, h2h: [], h2hMeta: [], prev: [], opp: opp ? opp.nick.toLowerCase() : null };
}

// Development: real game tables for one mock player, to see a job's --dry output in the app and on the page.
//   GAME_REAL_DIR=<folder of gm_*.json and gp_*.json>  GAME_REAL_AS="dane sterling=lane hutson;avery northcott=jalen duren"
// The mock player's bars then come from the real player's games in that folder, and each bar opens its real game.
const GAME_REAL_DIR = process.env.GAME_REAL_DIR || '';
const GAME_REAL_AS = Object.fromEntries((process.env.GAME_REAL_AS || '').split(';').filter(x => x.includes('=')).map(x => x.split('=').map(norm)));
const realFile = name => { try { return JSON.parse(fs.readFileSync(path.join(GAME_REAL_DIR, name + '.json'), 'utf8')); } catch { return null; } };
const REAL_STAT = {
  NHL: { shots_onGoal: ['sog'], points: ['p'], 'goals+assists': ['p'], assists: ['a'], goals: ['g'], goalie_saves: ['sv'] },
  NBA: { points: ['pts'], rebounds: ['reb'], assists: ['ast'], threePointersMade: ['tpm'], steals: ['stl'], blocks: ['blk'], turnovers: ['to'], 'points+rebounds+assists': ['pts', 'reb', 'ast'],
         'points+rebounds': ['pts', 'reb'], 'points+assists': ['pts', 'ast'], 'rebounds+assists': ['reb', 'ast'], 'blocks+steals': ['blk', 'stl'] },
  NFL: { passing_yards: ['pass_yds'], passing_attempts: ['pass_att'], passing_completions: ['pass_cmp'], passing_touchdowns: ['pass_td'], passing_interceptions: ['pass_int'], rushing_yards: ['rush_yds'],
         rushing_attempts: ['rush_att'], receiving_yards: ['rec_yds'], receiving_receptions: ['rec'], touchdowns: ['td'], 'passing+rushing_yards': ['pass_yds', 'rush_yds'], 'rushing+receiving_yards': ['rush_yds', 'rec_yds'] },
};
function realGames(p) {   // the real player's table and those of his games that are in the folder, newest first
  const to = p && GAME_REAL_DIR && GAME_REAL_AS[norm(p.name)]; if (!to) return null;
  const sp = p.sport.toLowerCase(), gp = realFile(`gp_${sp}${to}`); if (!gp) return null;
  const games = gp.g.map(r => ({ r, gm: realFile(`gm_${sp}${String(r[0]).toLowerCase()}`) })).filter(x => x.gm && x.gm.pl[gp.id]).reverse();
  return { gp, games, tag: x => `${x.r[2]}|${x.gm.pl[gp.id].side === 'h' ? 'vs' : '@'}|${x.gm.pl[gp.id].side === 'h' ? x.r[3] : x.r[4]}` };
}
// Development: real college tables, to see the college job's --dry output in the app and on the page.
//   COLLEGE_REAL_DIR=<folder of dvp_cbx.json and dvp_cbt<team key>.json>
//   COLLEGE_REAL_AS="hale brannock=malik mack@providencefriars"      (several, separated by ";")
// The mock player then stands in for the real one: his bars are the real player's games, the mock game's two team
// names lead to the real player's team and to that team's next opponent, and the real player's row in the team
// table carries the mock player's name, so the app and the page find him.
const COLLEGE_REAL_DIR = process.env.COLLEGE_REAL_DIR || '';
const collegeFiles = new Map();
const collegeFile = k => {
  if (!collegeFiles.has(k)) { let v = null; try { v = JSON.parse(fs.readFileSync(path.join(COLLEGE_REAL_DIR, `dvp_${k}.json`), 'utf8')); } catch {} collegeFiles.set(k, v); }
  return collegeFiles.get(k);
};
const COLLEGE_LINE = { points: l => l[1], rebounds: l => l[2], assists: l => l[3], threePointersMade: l => l[4], turnovers: l => l[7],
  'points+rebounds+assists': l => l[1] + l[2] + l[3], 'points+rebounds': l => l[1] + l[2], 'points+assists': l => l[1] + l[3], 'rebounds+assists': l => l[2] + l[3] };
const COLLEGE_STANDINS = !COLLEGE_REAL_DIR ? [] : (process.env.COLLEGE_REAL_AS || '').split(';').filter(x => x.includes('=') && x.includes('@')).map(x => {
  const [mock, rest] = x.split('='), [real, key] = rest.split('@');
  const p = PLAYERS.find(q => q.sport === 'NCAAB' && norm(q.name) === norm(mock)), table = collegeFile('cbt' + norm(key));
  const row = table && (table.pl || []).find(r => norm(r[1]) === norm(real));
  const g = p && SCHEDULE.find(q => q.sport === 'NCAAB' && (q.away === p.team || q.home === p.team));
  if (!p || !row || !g) { console.log(`COLLEGE_REAL_AS: nothing found for "${x}"`); return null; }
  const last = [...table.g].reverse().find(r => r[4]);
  return { p, key: table.k, pid: row[0], oppKey: table.next && table.next[3] ? table.next[3] : last ? last[4] : '',
    ownName: team('NCAAB', p.team).name, oppName: team('NCAAB', p.team === g.away ? g.home : g.away).name };
}).filter(Boolean);
function collegeReal(sportParam) {            // undefined = not a college key or no real folder; null = no such table
  const k = norm(sportParam);
  if (!COLLEGE_REAL_DIR || !(k === 'cbx' || k.startsWith('cbt'))) return undefined;
  const t = collegeFile(k); if (!t) return null;
  if (k === 'cbx') {
    // the mock's team names lead to the stand-ins' real teams. A real team that happens to have the same name
    // as a mock team (Cornell Big Red is one) steps aside, or it would be found first.
    const alias = { ...t.alias }, teams = { ...t.teams };
    for (const s of COLLEGE_STANDINS) for (const [name, key] of [[s.ownName, s.key], [s.oppName, s.oppKey]]) {
      if (!key) continue;
      if (norm(name) !== key) delete teams[norm(name)];
      alias[norm(name)] = key;
    }
    return { ...t, teams, alias };
  }
  const mine = COLLEGE_STANDINS.filter(s => 'cbt' + s.key === k); if (!mine.length) return t;
  return { ...t, pl: t.pl.map(r => { const s = mine.find(q => q.pid === r[0]); if (!s) return r; const c = [...r], w = s.p.name.split(' '); c[1] = s.p.name; c[2] = w[0][0] + '. ' + w.slice(1).join(' '); return c; }) };
}
function collegeRealDetail(p, stat) {         // the stand-in's bars: the real player's games, newest first
  const s = COLLEGE_STANDINS.find(q => q.p === p); if (!s) return null;
  const t = collegeFile('cbt' + s.key), lines = t.log[s.pid] || [], f = COLLEGE_LINE[stat], vals = [], meta = [];
  for (let i = t.g.length - 1; i >= 0; i--) if (Array.isArray(lines[i])) { vals.push(f ? f(lines[i]) : 0); meta.push(`${t.g[i][2]}|${t.g[i][3] === 'a' ? '@' : 'vs'}|${t.g[i][5]}`); }
  return { vals, meta, h2h: [], h2hMeta: [], prev: [], opp: null };
}
function realGameAnswer(q) {
  if (!GAME_REAL_DIR) return null;
  const sp = String(q.get('sport') || '').toLowerCase();
  if (q.get('id')) { const gm = realFile(`gm_${sp}${String(q.get('id')).toLowerCase().replace(/[^a-z0-9]/g, '')}`); return gm ? { game: gm } : null; }
  const real = realGames(findPlayer(q.get('player'), q.get('sport'))); if (!real) return null;
  const hit = real.games.filter(x => x.r[2] === q.get('date'))[Number(q.get('n')) || 0];
  return { player: real.gp, gid: hit ? String(hit.r[0]) : null, game: hit ? hit.gm : null };
}

const GOAL_SHAPE = [0.03, 0.24, 0.03, 0.06, 0.48, 0.06, 0.04, 0.03, 0.03];   // goals come mostly from in close
function spread9(r, n, shape) {                                    // n attempts dropped into the nine zones
  const z = Array(9).fill(0);
  for (let i = 0; i < n; i++) { let u = r(), k = 0; while (k < 8 && (u -= shape[k]) > 0) k++; z[k]++; }
  return z;
}
function nhlSkater(p) {
  const code = NHL_CODE[p.pos]; if (!code) return null;
  const r = rng('nhl' + p.name), shape = NHL_SHAPE[code], isD = code === 'D';
  const g = p.log.map(x => {
    const on = x.vals.shots_onGoal ?? 0, bl = Math.round(on * (isD ? 0.85 : 0.4) + r() * 1.5), mi = Math.round(on * 0.5 + r() * 1.4);
    const a = Math.min(x.vals.assists ?? 0, x.vals.points ?? 0), goals = Math.min(on, Math.max(0, (x.vals.points ?? 0) - a));
    return [metaDay(x.meta), x.opp, x.meta.includes('|vs|') ? 1 : 0, (v => x.vals.toi != null ? Math.round(x.vals.toi * 60) : v)(Math.round(60 * (isD ? 19 + 6 * p.w : 14 + 6 * p.w) + (r() - 0.5) * 200)),   // his game log's time on ice, in seconds
      goals, a, on, (v => x.vals.blocks ?? v)(Math.round((isD ? 1.6 : 0.6) * 2 * r())), (v => x.vals.hits ?? v)(Math.round(2.4 * r())),   // his game log's blocks and hits (the draws are still made, so nothing else moves)
      spread9(r, on + bl + mi, shape), on, bl, mi, spread9(r, goals, GOAL_SHAPE)];
  });
  const opp = (SCHEDULE.find(s => s.sport === 'NHL' && (s.away === p.team || s.home === p.team)) || {});
  const foe = opp.away === p.team ? opp.home : opp.away;
  const old = Array.from({ length: 8 }, (_, i) => {
    const on = Math.round(1 + 3 * r()), bl = Math.round(on * (isD ? 0.8 : 0.4)), mi = Math.round(on * 0.5);
    return [isoDay(250 + i * 9), i % 3 === 0 && foe ? foe : NHL[Math.floor(r() * NHL.length)].ab, spread9(r, on + bl + mi, shape), on, bl, mi, spread9(r, r() < 0.3 ? 1 : 0, GOAL_SHAPE)];
  }).filter(x => x[1] !== p.team);
  return { sp: 'NHL', id: nhlId(p), n: p.name, t: p.team, pos: code, hs: '', u: isoDay(1), season: '26/27', g, p: old };
}
function nhlClub(t) {
  const r = rng('nhlclub' + t.ab), rk = () => 1 + Math.floor(r() * 32);
  const zt = base => ({ v: [2.4, 6.9, 2.5, 3.0, 21.0, 2.9, 6.9, 4.4, 6.8].map(v => round1(v * (0.85 + 0.3 * r()) * base * 10) / 10), r: Array.from({ length: 9 }, rk), n: 34 });
  const per = { ALL: { sog: 28.5, g: 3.0, a: 5.1, p: 8.1, blk: 14.2, hit: 21.0 }, D: { sog: 8.4, g: 0.45, a: 1.6, p: 2.05, blk: 7.6, hit: 6.9 },
    F: { sog: 20.1, g: 2.55, a: 3.5, p: 6.05, blk: 6.6, hit: 14.1 }, C: { sog: 7.4, g: 0.95, a: 1.5, p: 2.45, blk: 2.4, hit: 4.8 }, W: { sog: 12.7, g: 1.6, a: 2.0, p: 3.6, blk: 4.2, hit: 9.3 } };
  const venue = () => Object.fromEntries(Object.entries(per).map(([grp, st]) => [grp, Object.fromEntries(Object.entries(st).map(([k, v]) => [k, [Math.round(v * (0.85 + 0.3 * r()) * 100) / 100, rk()]]))]));
  // recent opponents come from the clubs that have skaters here, so the "recent games against" table has rows
  const staffed = new Set(PLAYERS.filter(p => p.sport === 'NHL').map(p => p.team));
  const others = NHL.filter(x => x.ab !== t.ab && staffed.has(x.ab)), game = SCHEDULE.find(s => s.sport === 'NHL' && (s.away === t.ab || s.home === t.ab));
  const past = Array.from({ length: 6 }, (_, i) => { const f = Math.floor(r() * 6), a = Math.floor(r() * 6); return [isoDay(2 + i * 2 + (i > 2 ? 1 : 0)), others[Math.floor(r() * others.length)].ab, r() < 0.5 ? 1 : 0, f === a ? f + 1 : f, a, f === a ? 'OT' : 'REG']; });
  const rec3 = past.slice(0, 3).flatMap(([d, o]) => PLAYERS.filter(p => p.sport === 'NHL' && p.team === o && NHL_CODE[p.pos]).map(p => {
    const a = Math.floor(r() * 2.2), goals = r() < 0.25 ? 1 : 0, parts = p.name.split(' ');
    return [`${parts[0][0]}. ${parts.slice(1).join(' ')}`, NHL_GROUP[NHL_CODE[p.pos]], o, `${+d.slice(5, 7)}/${+d.slice(8, 10)}`, goals, a, Math.floor(r() * 5), Math.floor(r() * 4), Math.floor(r() * 4)];
  }));
  const pct = round1(14 + 12 * r()), kill = round1(72 + 14 * r());
  return { sp: 'NHL', t: t.ab, n: t.name, c: t.nick === 'Leafs' ? 'Maple Leafs' : t.nick === 'Knights' ? 'Golden Knights' : t.nick, u: isoDay(1), season: '26/27', gp: 34,
    conf: ['EDM', 'VGK', 'WPG', 'NSH'].includes(t.ab) ? 'Western' : 'Eastern', confRank: 1 + Math.floor(r() * 16), div: '', divRank: 1 + Math.floor(r() * 8),
    rec: `${14 + Math.floor(r() * 9)}-${9 + Math.floor(r() * 8)}-${Math.floor(r() * 6)}`, past, dates: past.map(x => x[0]).concat([isoDay(15), isoDay(17), isoDay(19)]),
    up: game ? [[game.t.slice(0, 10), game.away === t.ab ? game.home : game.away, game.home === t.ab ? 1 : 0]] : [],
    pp: { g: 18, o: 98, pct, pg: round1(2.4 + r()), rk: rk() }, pk: { ga: 22, o: 95, pct: kill, pg: round1(2.3 + r()), rk: rk() },
    z: { szn: zt(1), l5: zt(1.02), l10: zt(0.99), l20: zt(1), two: zt(1.01) },
    zg: { szn: zt(0.06), l5: zt(0.065), l10: zt(0.058), l20: zt(0.06), two: zt(0.061) }, alw: { all: venue(), home: venue(), away: venue() }, rec3 };
}
const NHL_LEAGUE = (() => {
  const clubs = Object.fromEntries(NHL.map(t => [t.ab, nhlClub(t)]));
  return { clubs, league: { u: isoDay(1), season: '26/27', sid: 20262027, games: 612,
    pos: { D: { n: 22795, on: 42.3, bl: 32.3, mi: 25.4 }, F: { n: 47996, on: 51.4, bl: 19.6, mi: 29.0 }, C: { n: 17650, on: 52.6, bl: 19.1, mi: 28.3 }, W: { n: 30346, on: 50.7, bl: 19.9, mi: 29.4 } },
    teams: Object.fromEntries(NHL.map(t => [t.ab, { n: t.name, c: clubs[t.ab].c, k: [t.ab.toLowerCase(), norm(clubs[t.ab].c), norm(t.name)] }])),
    pp: Object.fromEntries(NHL.map(t => [t.ab, clubs[t.ab].pp])), pk: Object.fromEntries(NHL.map(t => [t.ab, clubs[t.ab].pk])) } };
})();
const GL = makeGameLinks({ PLAYERS, LEAGUE, NHL_LEAGUE, DVP, gameApi, isoDay });   // ids for the Past Games chips, nhla and hockey positions: see gamelinks.mjs
let nhlaTable = true;               // test helper: when off, `nhla` is missing, as on an older server (see /__dvp?nhla=0)
// Development only: NHL_REAL_DIR=<folder written by `nhl_shots.py --dry`> serves those real tables in place of
// the made-up ones, to see real numbers, long club names and headshots. The board stays made up, so
// NHL_REAL_AS="dane sterling=lane hutson" shows a real skater's table on a made-up skater's card.
const NHL_REAL_DIR = process.env.NHL_REAL_DIR || '';
const NHL_REAL_AS = Object.fromEntries((process.env.NHL_REAL_AS || '').split(';').filter(s => s.includes('=')).map(s => s.split('=').map(norm)));
const realTable = name => {
  if (!NHL_REAL_DIR || !/^[a-z_]+$/.test(name)) return null;
  try { return JSON.parse(fs.readFileSync(path.join(NHL_REAL_DIR, name + '.json'), 'utf8')); } catch { return null; }
};
// The photo a made-up NHL player is lent when the server is started with NHL_REAL_DIR: a skater's from the file there
// that is his own shot table (same name and id), a goalie's (he has no shot table) from faces.json in the same
// folder, { name in letters only: address }. '' without the folder. His row in the position tables carries it too
// (posrank.mjs), as on the real site, where both come from the NHL's feed.
let lentFaces;
const lentPhoto = p => {
  if (!NHL_REAL_DIR || !p || p.sport !== 'NHL') return '';
  const who = norm(p.name), real = realTable('pz_nhl' + who);
  if (real && !NHL_REAL_AS[who] && norm(real.n) === who && real.id === nhlId(p)) return typeof real.hs === 'string' ? real.hs : '';
  lentFaces ??= realTable('faces') ?? {};
  return typeof lentFaces[who] === 'string' ? lentFaces[who] : '';
};
// /api/zones for hockey: the page asks for "nhl <name>" and "nhl <club>", and the site keeps letters only
function nhlZones(q) {
  const who = norm(q.get('player')).slice(3), club = norm(q.get('opp')).slice(3).toUpperCase();
  const p = PLAYERS.find(x => x.sport === 'NHL' && norm(x.name) === who);
  // A file that is a made-up skater's own table (same name and id: props-board-site/devdata/simulator-real-hockey)
  // lends its photo only. The table itself is made fresh, so its dates never fall behind his game log's.
  const real = realTable('pz_nhl' + (NHL_REAL_AS[who] || who)), mine = p ? nhlSkater(p) : null;
  const photoOnly = real && mine && !NHL_REAL_AS[who] && norm(real.n) === norm(mine.n) && real.id === mine.id;
  return { pz: photoOnly ? { ...mine, hs: real.hs || '' } : real ?? mine,
    tdz: realTable('tdz_nhl' + club.toLowerCase()) ?? NHL_LEAGUE.clubs[club] ?? null, pz2: null, tdz2: null };
}

// ---------- accounts, sign-in with the made-up Discord, admin dashboard, chat ----------
// The test login is the admin unless the server is started with MOCK_ADMIN=0, which shows the app as an
// ordinary account sees it. Everything else about accounts is in discord.mjs.
const IS_ADMIN = process.env.MOCK_ADMIN !== '0';
const D = makeDiscord({ SEED, IS_ADMIN, PORT, send, readBody, ROWS, wkey });
const M = makeMovers({ PLAYERS, ROWS, rng, hash, american, implied, START });   // /api/movers and its helper: see movers.mjs
const L = makeLeaderboard({ SEED, send, readBody, ROWS, wkey, D, PORT });   // the leaderboard, slips, locks, search and its clock: see leaderboard.mjs

const server = http.createServer(async (req, res) => {
  const u = new URL(req.url, `http://localhost:${PORT}`), q = u.searchParams, route = u.pathname;
  await new Promise(r => setTimeout(r, 40));

  if (await D.publicRoute(req, res, u)) return;   // sign-in, the made-up Discord, its test helpers and pictures
  if (await L.publicRoute(req, res, u)) return;   // /__lb and /__clock
  if (M.helper(route, q, send, res)) return;   // /__movers?empty=&history=
  if (route === '/__oldcard') { oldCard = q.get('on') !== '0'; return send(res, 200, { ok: true, note: oldCard ? '/api/nbacard refuses NFL and NHL, like an older server (test helper)' : '/api/nbacard answers for NFL and NHL again' }); }
  if (route === '/__failwatch') { failWatch = Number(q.get('n')) || 1; return send(res, 200, { ok: true, note: `the next ${failWatch} watchlist save(s) will be refused (test helper)` }); }
  if (route === '/__short') {
    shortSeason = Math.max(0, Math.floor(Number(q.get('n')) || 0));
    return send(res, 200, { ok: true, note: shortSeason ? `every game log is cut to ${shortSeason} game(s) (test helper)` : 'game logs are back to full length (test helper)' });
  }
  if (route === '/__nosoccer') {
    noSoccerTables = q.get('on') !== '0';
    return send(res, 200, { ok: true, note: noSoccerTables ? 'the soccer tables are missing (test helper)' : 'the soccer tables are back (test helper)' });
  }
  if (route === '/__dvp') {
    if (q.has('nhla')) {   // /__dvp?nhla=0|1: the hockey grade table only; the football helper below is left alone
      nhlaTable = q.get('nhla') !== '0';
      return send(res, 200, { ok: true, note: nhlaTable ? 'the hockey grade table is present (test helper)' : 'the hockey grade table is missing (test helper)' });
    }
    nflTables = q.get('nfl') !== '0';
    return send(res, 200, { ok: true, note: nflTables ? 'the football defense tables are present (test helper)' : 'the football defense tables are missing (test helper)' });
  }
  if (route === '/__empty') {
    emptyBoard = q.get('on') !== '0';
    return send(res, 200, { ok: true, note: emptyBoard ? 'the board has no props (test helper)' : 'the board is back (test helper)' });
  }
  if (SITE_DIR && route === '/admin' && req.method === 'GET') {   // the Dashboard page, for an admin session only, as on the real server
    const sess = D.session(req);
    if (!sess || !D.isAdmin(sess.user)) { res.writeHead(302, { location: '/' }); return res.end(); }
    try {
      const file = path.join(SITE_DIR, 'admin_page.js'), html = (await import(pathToFileURL(file).href + '?t=' + fs.statSync(file).mtimeMs + '-' + Date.now())).default;
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' });
      return res.end(html);
    } catch (e) { return send(res, 500, { error: 'admin_page.js could not be loaded: ' + e.message }); }
  }
  if (SITE_DIR && req.method === 'GET' && !route.startsWith('/api/')) {
    const name = route === '/' ? 'index.html' : route.slice(1);
    if (/^[\w.-]+$/.test(name) && name !== 'sw.js' && !name.startsWith('_')) {
      try {
        const body = fs.readFileSync(path.join(SITE_DIR, name));
        res.writeHead(200, { 'content-type': SITE_TYPES[path.extname(name)] || 'application/octet-stream', 'cache-control': 'no-store' });
        return res.end(body);
      } catch {}
    }
  }
  if (!route.startsWith('/api/')) return send(res, 404, { error: 'not found' });

  const sess = D.session(req);
  if (!sess) return send(res, 401, { error: 'login required' });
  const user = sess.user, mine = D.stateOf(user), watch = mine.watch;
  if (await L.apiRoute(route, req, res, sess, u)) return;   // /api/lb, /api/search, /api/admin/lb
  if (await D.apiRoute(route, req, res, sess, u)) return;   // /api/me, link, admin and chat routes

  switch (route) {
    case '/api/meta': {
      const sports = [...new Set(ROWS.map(r => r.sport))].sort(), by = {};
      for (const s of sports) by[s] = [...new Set(ROWS.filter(r => r.sport === s).map(r => r.stat))].sort();
      return send(res, 200, { sports, books: [...BOOKS].sort(), stats: [...new Set(ROWS.map(r => r.stat))].sort(), teams: [...new Set(ROWS.map(r => r.team))].sort(), stats_by_sport: by, game_times: [...new Set(SCHEDULE.map(g => g.t))].sort(), last_updated: UPDATED });
    }
    case '/api/props': return send(res, 200, emptyBoard ? { rows: [], total: 0 } : propsQuery(q, watch));
    case '/api/players': {   // who is on the board in one sport, as [name, team] pairs, like the site
      const seen = new Map();
      if (!emptyBoard) for (const r of ROWS) if (r.sport === q.get('sport') && !seen.has(r.player)) seen.set(r.player, r.team);
      // football also sends the roster position as a third item; "" for a few players, so the app's fallbacks are used (see nfl.mjs)
      const list = [...seen.entries()].sort((a, b) => a[0] < b[0] ? -1 : 1);
      // hockey sends it too (C, LW, RW, D, G), blank for two players (gamelinks.mjs)
      return send(res, 200, { players: q.get('sport') === 'NFL' ? list.map(([n, t]) => [n, t, NFLT.rosterPos(n)]) : q.get('sport') === 'NHL' ? list.map(([n, t]) => [n, t, GL.position(n)]) : list });
    }
    case '/api/games': return send(res, 200, { games: SCHEDULE.filter(g => g.sport === q.get('sport')).flatMap(g => [g.away, g.home].map(t => ({ game: g.game, game_time: g.t, team: t }))) });
    case '/api/detail': if (q.get('own') !== '1') M.noteOpen(user, q); return send(res, 200, detail(q));   // an open counts for Most Researched (not a tab of the user's own: own=1)
    case '/api/movers': {   // Market Movers (props-board-site/tests/movers_contract.md, section 2)
      if (M.failing()) return send(res, 404, { error: 'Not found' });   // /__movers?fail=1: a server without the route
      if (!q.get('sport')) return send(res, 400, { error: 'missing params' });
      return send(res, 200, M.answer(q.get('sport'), emptyBoard, q.get('all') === '1'));
    }
    case '/api/gamelog': {   // every game of a player's season, one list per stat (props-board-site/tests/gamelog_contract.md, section 1)
      if (!q.get('player') || !q.get('sport')) return send(res, 400, { error: 'missing params' });
      return send(res, 200, gameLogApi.answer(q.get('player'), q.get('sport')));
    }
    case '/api/game': return send(res, 200, realGameAnswer(q) ?? gameApi(q));
    case '/api/linehistory': return send(res, 200, lineHistory(q));
    case '/api/oppstat': return send(res, 200, oppStat(q));
    case '/api/nbacard': {   // basketball, and since round 20 football and hockey; any other sport is refused, like the real route
      if (!['NBA', 'WNBA', 'NCAAB', 'WNCAAB', 'NFL', 'NHL'].includes(q.get('sport') || 'NBA') || (oldCard && ['NFL', 'NHL'].includes(q.get('sport')))) return send(res, 400, { error: 'bad sport' });
      return send(res, 200, nbaCard(q));
    }
    case '/api/zones': return send(res, 200, norm(q.get('player')).startsWith('nhl') || norm(q.get('opp')).startsWith('nhl') ? nhlZones(q) : zones(q));
    case '/api/lineup': return send(res, 200, lineup(q));
    case '/api/dvp': {
      if (!nflTables && /^nfl(vs)?$/.test(String(q.get('sport')))) return send(res, 200, { dvp: null });   // /__dvp?nfl=0
      if (norm(q.get('sport')) === 'nhla') return send(res, 200, { dvp: nhlaTable ? GL.nhla() : null });   // hockey grades for the board's rows
      const sp = q.get('sport'), real = collegeReal(sp), cb = real !== undefined ? real : collegeApi(sp);   // cbx and cbt<team>: the college tables
      const sr = soccerReal(sp), sc0 = sr !== undefined ? sr : soccerApi(sp), sc = noSoccerTables && sc0 !== undefined ? null : sc0;                               // scx and scp<sport><player>: the soccer tables
      const pr = posRankApi(sp);                                                                                                                                  // nhlr<c|l|r|d|g>: the NHL position tables
      return send(res, 200, { dvp: pr !== undefined ? realTable('dvp_' + norm(sp)) ?? pr : norm(sp) === 'nhlx' ? realTable('dvp_nhlx') ?? NHL_LEAGUE.league : cb !== undefined ? cb : sc !== undefined ? sc : DVP[sp] ?? null });
    }
    case '/api/grouppicks': {
      const picks = {};
      ROWS.filter(r => r.is_main && (!q.get('sport') || r.sport === q.get('sport'))).slice(0, 2)
        .forEach((r, i) => { picks[`${r.game}|${r.player}|${r.stat}|${r.line}`] = { n: i + 1, who: ['sam', 'alex'].slice(0, i + 1).map(D.nameOf) }; });
      return send(res, 200, { picks });
    }
    case '/api/watchlist': {
      if (req.method === 'POST') {
        const b = await readBody(req);
        if (failWatch > 0) { failWatch--; return send(res, 500, { error: 'could not save (test helper)' }); }
        if (!b.player || !b.stat) return send(res, 400, { error: 'player and stat are required' });
        const out = L.star(user, b, watch);   // saves or removes the pick, and answers with what the leaderboard says about it
        if (out.code !== 200) return send(res, out.code, out.body);
        if (!b.on) RECORD_SAMPLES.forEach(x => { if (wkey(x) === wkey(b)) x._deleted = true; });
        return send(res, 200, out.body);
      }
      return send(res, 200, { items: [...watch.values()].map(x => L.wide(user, x)) });
    }
    case '/api/watchlist/record': {
      const items = [...[...watch.values()].map(x => ({ ...L.wide(user, x), result: 'pending', actual: null })), ...RECORD_SAMPLES.filter(x => !x._deleted).map(x => L.wide(user, x))];
      const summary = { hit: 0, miss: 0, push: 0, dnp: 0, pending: 0 };
      items.forEach(x => { summary[x.result]++; });
      return send(res, 200, { items, summary });
    }
    case '/api/presets': {
      if (req.method === 'POST') {
        const b = await readBody(req), name = String(b.name || '').trim();
        if (!name) return send(res, 400, { error: 'name is required' });
        mine.presets = mine.presets.filter(p => p.name !== name);
        if (!b.del) mine.presets.push({ name, data: JSON.stringify(b.data || {}) });
        return send(res, 200, { ok: true });
      }
      return send(res, 200, { items: mine.presets });
    }
    default: return send(res, 404, { error: 'not found' });
  }
});

server.listen(PORT, '127.0.0.1', () => console.log(`mock props-board API on http://localhost:${PORT}  (${ROWS.length} props, ${PLAYERS.length} players)`));

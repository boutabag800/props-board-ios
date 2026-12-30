// Made-up soccer data for the mock board: a Champions League game (Arsenal at Real Betis) and an MLS game
// (Atlanta United FC at Charlotte FC), with invented players. The clubs, their ESPN ids and their colors are
// real, so logos load; every player and number is made up. The contract is
// props-board-site/tests/soccer_contract.md.
//
// server.mjs uses the first half (clubs, roles, one game's numbers) while it builds its players and board
// rows; the second half (makeSoccerApi) serves the tables the real soccer job writes: one "scp<sport><name>"
// table per board player and the small "scx" index, through the mock's /api/dvp. A bar on the card and the
// same game's line in the player's table always agree, because both come from the same mock game log.

const seasonLabels = sport => {                        // UCL runs summer to summer, MLS by calendar year
  const d = new Date(), y = d.getFullYear();
  if (sport === 'MLS') return { season: y, sn: String(y), pn: String(y - 1) };
  const s = d.getMonth() >= 6 ? y : y - 1, two = n => String(n).slice(2);
  return { season: s, sn: `${two(s)}/${two(s + 1)}`, pn: `${two(s - 1)}/${two(s)}` };
};

// clubs: ESPN id, name, the board's opponent word, color, competitions [slug, name], and past opponents
// [abbreviation, name, index into the club's competitions]
export const SOCCER = {
  UCL: {
    own: 'uefa.champions',
    clubs: {
      ARS: { id: '359', name: 'Arsenal', nick: 'arsenal', color: 'e20520',
        comps: [['eng.1', 'Premier League'], ['uefa.champions', 'Champions League'], ['eng.league_cup', 'League Cup']],
        opps: [['MAN', 'Manchester United', 0], ['CHE', 'Chelsea', 0], ['LIV', 'Liverpool', 0], ['MNC', 'Manchester City', 0], ['TOT', 'Tottenham Hotspur', 0], ['NEW', 'Newcastle United', 0], ['AVL', 'Aston Villa', 0], ['CRY', 'Crystal Palace', 0],
          ['RMA', 'Real Madrid', 1], ['DOR', 'Borussia Dortmund', 1], ['NAP', 'Napoli', 1], ['LILL', 'Lille', 1], ['BRE', 'Brentford', 2]] },
      BET: { id: '244', name: 'Real Betis', nick: 'betis', color: '288a00',
        comps: [['esp.1', 'LALIGA'], ['uefa.champions', 'Champions League'], ['esp.copa_del_rey', 'Copa del Rey']],
        opps: [['SEV', 'Sevilla', 0], ['BAR', 'Barcelona', 0], ['ATM', 'Atlético Madrid', 0], ['VAL', 'Valencia', 0], ['VIL', 'Villarreal', 0], ['RSO', 'Real Sociedad', 0], ['ATH', 'Athletic Club', 0], ['GIR', 'Girona', 0],
          ['PSG', 'Paris Saint-Germain', 1], ['MUN', 'Bayern Munich', 1], ['INT', 'Internazionale', 1], ['PSV', 'PSV Eindhoven', 1], ['CAD', 'Cádiz', 2]] },
    },
  },
  MLS: {
    own: 'usa.1',
    clubs: {
      ATL: { id: '18418', name: 'Atlanta United FC', nick: 'united', color: '9d2235',
        comps: [['usa.1', 'MLS'], ['usa.open', 'U.S. Open Cup']],
        opps: [['MIA', 'Inter Miami CF', 0], ['NYC', 'New York City FC', 0], ['ORL', 'Orlando City SC', 0], ['CIN', 'FC Cincinnati', 0], ['CLB', 'Columbus Crew', 0], ['NSH', 'Nashville SC', 0], ['PHI', 'Philadelphia Union', 0], ['TOR', 'Toronto FC', 0], ['CHS', 'Charleston Battery', 1]] },
      CLT: { id: '21300', name: 'Charlotte FC', nick: 'charlotte', color: '0085ca',
        comps: [['usa.1', 'MLS'], ['usa.open', 'U.S. Open Cup']],
        opps: [['MIA', 'Inter Miami CF', 0], ['NYC', 'New York City FC', 0], ['ORL', 'Orlando City SC', 0], ['CIN', 'FC Cincinnati', 0], ['CLB', 'Columbus Crew', 0], ['NSH', 'Nashville SC', 0], ['PHI', 'Philadelphia Union', 0], ['TOR', 'Toronto FC', 0], ['RIC', 'Richmond Kickers', 1]] },
    },
  },
};
for (const sp of Object.keys(SOCCER)) Object.assign(SOCCER[sp], seasonLabels(sp));

export const SOCCER_SCHEDULE = [{ sport: 'UCL', away: 'ARS', home: 'BET', h: 6 }, { sport: 'MLS', away: 'ATL', home: 'CLT', h: 7 }];
export const SOCCER_SEASON_GAMES = { UCL: 24, MLS: 30 }, SOCCER_GAP_DAYS = { UCL: 5, MLS: 6 };
// position and weight: two forwards, two midfielders, a defender, a goalkeeper
export const SOCCER_ROLES = [['F', 1], ['F', 0.6], ['M', 0.85], ['M', 0.5], ['D', 0.45], ['G', 0.6]];
// stats that are on the mock board without any numbers behind them (the real feed has none per player)
export const SOCCER_NO_NUMBERS = { passes: 30.5, tackles: 1.5 };

// the mock's league table for a sport: both clubs and every past opponent, as { ab, key, name, nick }
export function soccerLeague(sport) {
  const out = new Map();
  for (const [ab, c] of Object.entries(SOCCER[sport].clubs)) out.set(ab, { ab, key: ab, name: c.name, nick: c.nick });
  for (const c of Object.values(SOCCER[sport].clubs)) for (const [ab, name] of c.opps) if (!out.has(ab)) out.set(ab, { ab, key: ab, name, nick: name.split(' ').pop().toLowerCase() });
  return [...out.values()];
}
export const soccerPool = (sport, ab) => SOCCER[sport].clubs[ab].opps.map(o => o[0]);

// [mean, spread] of each board stat, for the mock's last season and old meetings
export function soccerBase(pos, w) {
  if (pos === 'G') return { saves: [3.2, 0.5] };
  const sh = pos === 'F' ? 1.3 + 2.2 * w : pos === 'M' ? 0.6 + 1.3 * w : 0.2 + 0.6 * w;
  return { shots_onTarget: [sh * 0.42, 1], shots: [sh, 0.6], goals: [sh * 0.14, 1.4], assists: [pos === 'D' ? 0.04 : 0.07 + 0.13 * w, 1.6], cards: [pos === 'F' ? 0.11 : 0.2, 1.4] };
}

const int = (r, lo, hi) => lo + Math.floor(r() * (hi - lo + 1));

// One game of one player. role = his place in SOCCER_ROLES, gi = the game's place in the schedule (0 = latest).
// Returns { miss: null | 0 } (not in the squad | on the bench all game) or { vals, min, sc } where sc is the
// table's LINE: [started, minutes, shots, shots on target, goals, assists, yellow, red, fouls, fouled, offsides, saves].
export function soccerGame(r, pos, w, role, gi) {
  if (role === 1 && gi < 3) return { miss: gi === 2 ? 0 : null };          // the second forward has been out for three games
  const unknown = role === 2 && gi === 4;                                   // one game where the feed gave no minute for his entrance
  const u = r();
  if (!unknown && u < 0.05) return { miss: null };
  if (!unknown && u < 0.1 && pos !== 'G') return { miss: 0 };
  if (pos === 'G') { const sv = int(r, 1, 6), yc = r() < 0.04 ? 1 : 0; return { vals: { saves: sv }, min: 90, sc: [1, 90, 0, 0, 0, 0, yc, 0, 0, int(r, 0, 1), 0, sv] }; }
  let started = role === 3 ? r() < 0.5 : r() < 0.93;                        // the second midfielder often comes off the bench
  let min = started ? (r() < 0.6 ? 90 : int(r, 58, 89)) : int(r, 8, 34);
  const rc = r() < 0.012 ? 1 : 0; if (rc && started) min = Math.min(min, int(r, 30, 85));
  if (unknown) { started = false; min = 25; }
  const k = min / 90, mean = (pos === 'F' ? 1.3 + 2.2 * w : pos === 'M' ? 0.6 + 1.3 * w : 0.2 + 0.6 * w) * k;
  let shots = 0; for (let i = 0; i < 9; i++) if (r() < mean / 9) shots++;
  let sot = 0; for (let i = 0; i < shots; i++) if (r() < 0.42) sot++;
  let goals = 0; for (let i = 0; i < sot; i++) if (r() < 0.32) goals++;
  const assists = r() < (pos === 'D' ? 0.04 : 0.07 + 0.13 * w) * (0.4 + k) ? 1 : 0;
  const yc = r() < (pos === 'F' ? 0.1 : 0.19) ? 1 : 0, fc = int(r, 0, 3), fs = int(r, 0, 3), off = pos === 'F' ? int(r, 0, 2) : 0;
  const m = unknown ? null : min;
  return { vals: { shots_onTarget: sot, shots, goals, assists, 'goals+assists': goals + assists, cards: yc + rc }, min: m,
    sc: [started ? 1 : 0, m, shots, sot, goals, assists, yc, rc, fc, fs, off, 0] };
}

// what a board stat is worth in a LINE (for the real-data mode: bars built from a real table)
export const SOCCER_LINE = { shots_onTarget: l => l[3], shots: l => l[2], goals: l => l[4], assists: l => l[5], 'goals+assists': l => l[4] + l[5], cards: l => l[6] + l[7], fouls: l => l[8], saves: l => l[11], offsides: l => l[10] };
export const soccerFold = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z]/g, '');
export const soccerKey = (sport, name) => 'scp' + String(sport).toLowerCase() + soccerFold(name).slice(0, 54);

// ---------- the tables ----------
export function makeSoccerApi({ PLAYERS, SCHEDULE, rng, hash, metaDay, getShort }) {
  const mine = () => PLAYERS.filter(p => SOCCER[p.sport]);
  const eid = (sport, ab, meta) => String(700000000 + hash('sc' + sport + ab + meta) % 90000000);

  function table(p) {
    const S = SOCCER[p.sport], club = S.clubs[p.team], game = SCHEDULE.find(g => g.sport === p.sport && (g.away === p.team || g.home === p.team));
    const today = game ? (game.away === p.team ? game.home : game.away) : null;
    const compOf = ab => ab === today ? club.comps.findIndex(c => c[0] === S.own) : (club.opps.find(o => o[0] === ab) || [0, 0, 0])[2];
    const nameOf = ab => (S.clubs[ab] || {}).name || (club.opps.find(o => o[0] === ab) || [0, ab])[1];
    // his played games by tag; /__short keeps only the latest n of them (and drops the team games before them)
    const short = getShort(), log = short > 0 ? p.log.slice(0, short) : p.log, played = new Map(log.map(e => [e.meta, e]));
    let tg = [...p.tg].reverse();                                           // oldest first
    if (short > 0) { const first = tg.findIndex(g => played.has(g.meta)); tg = first < 0 ? [] : tg.slice(first); }
    const c = [], ci = i => { const slug = club.comps[i][0]; let k = c.findIndex(x => x[0] === slug); if (k < 0) { c.push(club.comps[i]); k = c.length - 1; } return k; };
    const mates = PLAYERS.filter(q => q.sport === p.sport && q.team === p.team);
    const g = tg.map(t => {
      const [label, at, ab] = t.meta.split('|'), r = rng('scscore' + p.sport + p.team + t.meta), e = played.get(t.meta);
      const line = e ? e.sc : (p.miss.has(t.meta) ? p.miss.get(t.meta) : null);
      // the club's score is at least the goals its mock players scored that day (the same for every one of them)
      const scored = mates.reduce((a, q) => a + ((q.log.find(x => x.meta === t.meta) || { sc: [] }).sc[4] || 0), 0);
      return [eid(p.sport, p.team, t.meta), metaDay(t.meta), label, at === '@' ? 'a' : 'h', ab, nameOf(ab), ci(compOf(ab)), Math.max(scored, int(r, 0, 2)), int(r, 0, 3), line];
    });
    const own = c.findIndex(x => x[0] === S.own);
    const next = game ? [eid(p.sport, p.team, 'next'), game.t.slice(0, 16) + 'Z', game.home === p.team ? 'h' : 'a', S.clubs[today].id, today, S.clubs[today].name, own] : null;
    return { k: soccerKey(p.sport, p.name), sp: p.sport, asof: new Date(Date.now() - 3 * 3600e3).toISOString().replace(/\.\d+Z$/, 'Z'),
      id: String(300000 + hash('scpid' + p.name) % 90000), n: p.name, pos: p.pos, t: [club.id, p.team, club.name, club.color],
      sn: S.sn, pn: S.pn, c, g, left: p.sport === 'UCL' ? 22 : 9, next };
  }

  function index() {
    const sports = {}, teams = {}, unk = [];
    for (const sp of Object.keys(SOCCER)) {
      const S = SOCCER[sp];
      sports[sp] = { season: S.season, sn: S.sn, pn: S.pn, n: mine().filter(p => p.sport === sp).length };
      teams[sp] = Object.fromEntries(Object.entries(S.clubs).map(([ab, c]) => [ab.toLowerCase(), [c.id, ab, c.name, c.color]]));
      for (const st of Object.keys(SOCCER_NO_NUMBERS)) unk.push(`${sp}|${st}`);
    }
    return { asof: new Date(Date.now() - 3 * 3600e3).toISOString().replace(/\.\d+Z$/, 'Z'), sports, teams, miss: [], unk };
  }

  // undefined = not a soccer key; null = a soccer key with no table
  return function soccerApi(sportParam) {
    const k = String(sportParam || '').toLowerCase().replace(/[^a-z]/g, '');
    if (k === 'scx') return index();
    if (!k.startsWith('scp')) return undefined;
    const p = mine().find(q => soccerKey(q.sport, q.name) === k);
    return p ? table(p) : null;
  };
}

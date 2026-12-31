// Made-up football defense-vs-position tables for the mock, in the shape the nightly stats job writes
// (contract: props-board-site/tests/nfl_dvp_contract.md, sections 1 and 2): "nfl" (what each club's defense allowed to
// each group per game, the clubs' last six games, and the `names` map) and "nflvs" (the most recent players of each
// group who faced each defense). All 32 clubs are in "nfl"; the mock board's own players (its eight clubs) are the
// players in "nflvs", with their numbers from their made-up game logs, so a card's list and the board agree.

export const NFL32 = [
  ['ARI', 'Arizona', 'Cardinals'], ['ATL', 'Atlanta', 'Falcons'], ['BAL', 'Baltimore', 'Ravens'], ['BUF', 'Buffalo', 'Bills'],
  ['CAR', 'Carolina', 'Panthers'], ['CHI', 'Chicago', 'Bears'], ['CIN', 'Cincinnati', 'Bengals'], ['CLE', 'Cleveland', 'Browns'],
  ['DAL', 'Dallas', 'Cowboys'], ['DEN', 'Denver', 'Broncos'], ['DET', 'Detroit', 'Lions'], ['GB', 'Green Bay', 'Packers'],
  ['HOU', 'Houston', 'Texans'], ['IND', 'Indianapolis', 'Colts'], ['JAX', 'Jacksonville', 'Jaguars'], ['KC', 'Kansas City', 'Chiefs'],
  ['LAC', 'Los Angeles', 'Chargers'], ['LAR', 'Los Angeles', 'Rams'], ['LV', 'Las Vegas', 'Raiders'], ['MIA', 'Miami', 'Dolphins'],
  ['MIN', 'Minnesota', 'Vikings'], ['NE', 'New England', 'Patriots'], ['NO', 'New Orleans', 'Saints'], ['NYG', 'New York', 'Giants'],
  ['NYJ', 'New York', 'Jets'], ['PHI', 'Philadelphia', 'Eagles'], ['PIT', 'Pittsburgh', 'Steelers'], ['SEA', 'Seattle', 'Seahawks'],
  ['SF', 'San Francisco', '49ers'], ['TB', 'Tampa Bay', 'Buccaneers'], ['TEN', 'Tennessee', 'Titans'], ['WSH', 'Washington', 'Commanders'],
].map(([ab, city, nick]) => ({ ab, city, nick, name: `${city} ${nick}` }));

export const GROUPS = ['QB', 'RB', 'WR', 'TE'];
export const STATS = ['passing_yards', 'passing_attempts', 'passing_completions', 'passing_touchdowns', 'passing_interceptions',
  'rushing_yards', 'rushing_attempts', 'receiving_yards', 'receiving_receptions', 'receiving_targets', 'touchdowns',
  'rushing+receiving_yards', 'passing+rushing_yards'];
// what a vs row carries for each group (a stat that is not in a row is zero for that player)
export const VS_STATS = {
  QB: ['passing_yards', 'passing_attempts', 'passing_completions', 'passing_touchdowns', 'passing_interceptions', 'rushing_yards', 'rushing_attempts', 'touchdowns', 'passing+rushing_yards'],
  RB: ['rushing_yards', 'rushing_attempts', 'receiving_yards', 'receiving_receptions', 'receiving_targets', 'touchdowns', 'rushing+receiving_yards'],
  WR: ['rushing_yards', 'rushing_attempts', 'receiving_yards', 'receiving_receptions', 'receiving_targets', 'touchdowns', 'rushing+receiving_yards'],
  TE: ['rushing_yards', 'rushing_attempts', 'receiving_yards', 'receiving_receptions', 'receiving_targets', 'touchdowns', 'rushing+receiving_yards'],
};
const RANGE = {   // what a defense allows per game to the whole group: [low, high]
  QB: { passing_yards: [195, 285], passing_attempts: [29, 39], passing_completions: [18, 26], passing_touchdowns: [1.1, 2.3], passing_interceptions: [0.5, 1.3], rushing_yards: [12, 32], rushing_attempts: [3, 6], touchdowns: [1.3, 2.6] },
  RB: { rushing_yards: [82, 138], rushing_attempts: [20, 30], receiving_yards: [20, 52], receiving_receptions: [3, 6.5], receiving_targets: [4, 8], touchdowns: [0.6, 1.5] },
  WR: { rushing_yards: [2, 9], rushing_attempts: [0.4, 1.2], receiving_yards: [115, 195], receiving_receptions: [10, 17], receiving_targets: [17, 27], touchdowns: [0.8, 1.7] },
  TE: { rushing_yards: [0, 1], rushing_attempts: [0, 0.2], receiving_yards: [38, 78], receiving_receptions: [4, 7.5], receiving_targets: [6, 11], touchdowns: [0.3, 0.9] },
};
const alnum = s => String(s || '').toLowerCase().replace(/[^a-z0-9]/g, '');

export function makeNflTables({ PLAYERS, rng, round1 }) {
  const teams = {}, recent = {}, names = {};
  for (const t of NFL32) {
    const r = rng('nfl' + t.ab);
    const g = {};
    for (const pos of GROUPS) {
      g[pos] = { n: 16 };
      for (const [k, [lo, hi]] of Object.entries(RANGE[pos])) g[pos][k] = round1(lo + r() * (hi - lo));
      if (pos === 'QB') g[pos]['passing+rushing_yards'] = round1(g[pos].passing_yards + g[pos].rushing_yards);
      else g[pos]['rushing+receiving_yards'] = round1(g[pos].rushing_yards + g[pos].receiving_yards);
    }
    teams[t.ab] = g;
    recent[t.ab] = Array.from({ length: 6 }, (_, i) => {
      const o = NFL32[Math.floor(r() * NFL32.length)], f = 10 + Math.floor(r() * 25), a = 10 + Math.floor(r() * 25);
      return { d: new Date(Date.now() - (3 + i * 7) * 86400e3).toISOString().slice(0, 10), o: o.ab === t.ab ? NFL32[(NFL32.indexOf(o) + 1) % 32].ab : o.ab, h: r() < 0.5 ? 'home' : 'away', f, a: f === a ? a + 3 : a, w: f > (f === a ? a + 3 : a) };
    });
    names[alnum(t.name)] = t.ab; names[alnum(t.nick)] = t.ab; names[alnum(t.city)] = names[alnum(t.city)] || t.ab;   // two clubs share a city: the first one listed keeps it
  }
  const nfl = { games: 256, pos: GROUPS, stats: STATS, teams, recent, names };

  // the vs table: every mock football player's games, against the club he faced (the mock's board uses WAS for Washington)
  const key = k => k === 'WAS' ? 'WSH' : k;
  const vs = {};
  for (const t of NFL32) vs[t.ab] = { QB: [], RB: [], WR: [], TE: [] };
  for (const p of PLAYERS.filter(x => x.sport === 'NFL' && GROUPS.includes(x.pos))) {
    const r = rng('nflvs' + p.name);
    p.log.slice(0, 8).forEach((g, i) => {
      const opp = key(g.opp);
      if (!vs[opp]) return;
      const v = g.vals, row = {};
      if (p.pos === 'QB') {
        const att = Math.max(1, Math.round((v.passing_yards || 0) / 7.1));
        Object.assign(row, { passing_yards: v.passing_yards || 0, passing_attempts: att, passing_completions: Math.round(att * 0.64), passing_touchdowns: v.passing_touchdowns || 0,
          passing_interceptions: r() < 0.3 ? 1 : 0, rushing_yards: v.rushing_yards || 0, rushing_attempts: Math.round((v.rushing_yards || 0) / 5) });
        row.touchdowns = row.passing_touchdowns + (r() < 0.12 ? 1 : 0);
        row['passing+rushing_yards'] = row.passing_yards + row.rushing_yards;
      } else {
        Object.assign(row, { rushing_yards: v.rushing_yards || 0, rushing_attempts: Math.round((v.rushing_yards || 0) / 4.2), receiving_yards: v.receiving_yards || 0,
          receiving_receptions: v.receiving_receptions || 0, receiving_targets: (v.receiving_receptions || 0) + Math.floor(r() * 3) });
        row.touchdowns = r() < (p.pos === 'RB' ? 0.35 : 0.25) ? 1 : 0;
        row['rushing+receiving_yards'] = row.rushing_yards + row.receiving_yards;
      }
      // a player is listed when he had at least one pass attempt, rush attempt or target
      if (!(row.passing_attempts > 0 || row.rushing_attempts > 0 || row.receiving_targets > 0)) return;
      const d = new Date(Date.now() - (2 + i * 7 + Math.floor(r() * 3)) * 86400e3).toISOString().slice(0, 10);
      const out = { n: p.name, p: p.pos, t: key(p.key), d };
      for (const k of VS_STATS[p.pos]) out[k] = row[k];
      vs[opp][p.pos].push(out);
    });
  }
  for (const o of Object.values(vs)) for (const pos of GROUPS) o[pos] = o[pos].sort((a, b) => a.d < b.d ? 1 : a.d > b.d ? -1 : a.n < b.n ? -1 : 1).slice(0, 12);
  // the board's football list: the roster position of each mock player ("" for a few, so the app falls back to the vs rows),
  // and a fullback listed as FB (the app counts him a running back); the kicker's K is no group
  const fb = PLAYERS.filter(x => x.sport === 'NFL' && x.pos === 'RB').map(x => x.name).sort()[0];
  const blank = new Set(['WR', 'TE', 'QB'].map(g => PLAYERS.filter(x => x.sport === 'NFL' && x.pos === g).map(x => x.name).sort()[0]));
  const rosterPos = name => { const p = PLAYERS.find(x => x.sport === 'NFL' && x.name === name); return !p || blank.has(name) ? '' : name === fb ? 'FB' : p.pos; };
  return { nfl, nflvs: { vs }, rosterPos, blank: [...blank], fullback: fb };
}

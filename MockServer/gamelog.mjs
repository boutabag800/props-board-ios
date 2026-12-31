// Made-up answer of GET /api/gamelog for the mock board (the contract is props-board-site/tests/gamelog_contract.md,
// section 1). It is read off the same made-up game logs as /api/detail, so for any player the list of a stat here is
// the `vals` of /api/detail for that player and stat, and `games` is its `meta`: newest game first, one number per game.
//
// Basketball (NBA and NCAAB) has the stats the real server keeps per game: the six the board's logs keep, the five
// combined stats (the sums of their parts, game by game; the college logs keep three of them, the other two are summed
// here) and minutes, which the board's logs hold beside `vals` (the same series /api/nbacard gives as extra.minutes).
// /api/detail answers the same numbers for minutes (`extra`, below), so the rule "the log's column is /api/detail's
// vals" holds for it as well. There are no turnovers: the real server does not keep them per game, so the column
// the list knows for them stays hidden here as it does there.
//
// One player carries gaps, on purpose, so the app meets a log with nulls and a stat that is missing: Ugo Ashby, the
// first NBA player the mock builds (GAPS below picks him by that rule; the names are made up from fixed seeds, so he
// stays the same). His rebounds are null in three games (the 3rd, 6th and 10th, newest first), so every combined stat
// with rebounds in it is null in those games too, and he has no steals at all, so blocks+steals is missing as well.
// Everyone else is complete.

export function makeGameLogApi({ PLAYERS, getShort }) {
  const BASKETBALL = new Set(['NBA', 'NCAAB']);
  const COMBOS = { 'points+rebounds+assists': ['points', 'rebounds', 'assists'], 'points+rebounds': ['points', 'rebounds'], 'points+assists': ['points', 'assists'], 'rebounds+assists': ['rebounds', 'assists'], 'blocks+steals': ['blocks', 'steals'] };

  const seasonLog = p => { const n = getShort(); return n > 0 ? p.log.slice(0, n) : p.log; };

  // Basketball minutes, which the board's logs do not hold under `vals`, for /api/detail: null for any other stat.
  // College players' logs keep only three of the five combined stats; the other two are summed here.
  function extra(p, stat, log) {
    if (!BASKETBALL.has(p.sport)) return null;
    if (stat === 'minutes') return log.map(x => x.min);
    if (COMBOS[stat] && log.length && log[0].vals[stat] === undefined) return log.map(x => COMBOS[stat].reduce((a, k) => a + x.vals[k], 0));
    return null;
  }

  const GAPS = PLAYERS.find(p => p.sport === 'NBA');   // Ugo Ashby
  const GAP_GAMES = [2, 5, 9];                         // the games (0 = newest) with no rebounds
  const HAS_REBOUNDS = new Set(['rebounds', ...Object.keys(COMBOS).filter(k => COMBOS[k].includes('rebounds'))]);
  const NO_STEALS = new Set(['steals', 'blocks+steals']);

  function answer(player, sport) {
    const p = PLAYERS.find(x => x.name === player && x.sport === sport);
    if (!p) return { games: [], stats: {} };
    const log = seasonLog(p);
    if (!log.length) return { games: [], stats: {} };
    const stats = {};
    const keys = [];
    for (const x of log) for (const k of Object.keys(x.vals)) if (!keys.includes(k)) keys.push(k);
    for (const k of keys) stats[k] = log.map(x => x.vals[k] ?? null);
    if (BASKETBALL.has(sport)) {
      stats.minutes = extra(p, 'minutes', log);
      for (const k of Object.keys(COMBOS)) if (!stats[k]) stats[k] = extra(p, k, log);
    }
    if (p === GAPS) {
      for (const k of NO_STEALS) delete stats[k];
      for (const k of HAS_REBOUNDS) if (stats[k]) for (const i of GAP_GAMES) if (i < log.length) stats[k][i] = null;
    }
    return { games: log.map(x => x.meta), stats };
  }

  return { answer, extra, gapPlayer: () => (GAPS ? { name: GAPS.name, sport: GAPS.sport, gamesWithoutRebounds: GAP_GAMES } : null) };
}

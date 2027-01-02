// Made-up NHL position tables for the mock board: one per position ("nhlrc", "nhlrl", "nhlrr", "nhlrd", "nhlrg"),
// in the shape of the real hockey job's tables (the contract is props-board-site/tests/posrank_contract.md,
// section 1). They are served by the mock's /api/dvp.
//
// Every NHL player the mock board has is in the table of his position, with the same id and position as in his
// made-up shot table, and his totals are the sums of his mock game log (newest game first), so his card and the
// rank list agree. Everyone else is invented, but each table agrees with itself: a last-5 total is part of the
// last-10 total, which is part of the last 20, which is part of the season. The tables hold the cases the app
// has to handle: exact ties (twin players with the same numbers), players with 3, 7 and 15 games (so some lack
// l5, l10 or l20), players with no last season, a club whose rank is missing, and one player whose name on the
// board is spelled differently (listed in "al").
//
// A row's photo (hs) is '' unless the server lends its made-up players real ones (photo(p), see lentPhoto in
// server.mjs): then a board player's row carries the same address as his shot table, as on the real site. The
// app and the page read the photos for the cards that lead to a player card from these rows.

export function makePosRankApi({ PLAYERS, NHL, rng, hash, norm, nhlId, START, photo = () => '' }) {
  const HOUR = 3600e3;
  const LETTER = { C: 'c', L: 'l', R: 'r', D: 'd', G: 'g' };
  const BOARD_POS = { C: 'C', LW: 'L', RW: 'R', D: 'D', G: 'G' };            // the mock's roles -> the table's letters
  const SKATER_STATS = ['sog', 'g', 'a', 'p', 'ppp', 'hit', 'blk'], GOALIE_STATS = ['sv', 'ga', 'sa'];
  const COUNT = { C: 50, L: 46, R: 44, D: 58, G: 25 };                        // players per table, the board's players included
  const FIRST = 'Aksel Bram Callum Dmitri Emeric Fredrik Goran Heikki Ilari Jarek Kasimir Lennart Mattis Niklas Oskar Pavel Radek Soren Tomas Ulrik Viktor Wendell Yannick Zdenek Anton Bjorn Casimir Dusan Egon Florian Gunnar Henrik Ivar Jonas Kristof Leif Marek Nils Olli'.split(' ');
  const LAST = 'Albrecht Bergstrom Caldwell Dvorak Engstrom Falkner Gunderson Hallberg Ivanov Jorgensen Kallio Lindqvist Moravec Nygaard Ostrowski Petrov Quist Rasmussen Strand Tkachenko Ullman Vesely Wahlberg Yeager Zielinski Aronsen Brandt Cerny Dahl Erikson Fiala Grahn Holm Isaksen Jelinek Kask Lund Mikkola Norberg Olsen'.split(' ');
  const CLUBS = NHL.map(t => t.ab);
  const SEASON_GAMES = 34, LAST_SEASON = 82;
  const fold = s => norm(s);
  const day = ms => new Date(ms).toISOString().slice(0, 10);

  const boardNames = new Set(PLAYERS.filter(p => p.sport === 'NHL').map(p => fold(p.name)));
  const used = new Set(boardNames);
  const makeName = (r, seed) => {
    for (let i = 0; i < 400; i++) {
      const n = `${FIRST[Math.floor(r() * FIRST.length)]} ${LAST[Math.floor(r() * LAST.length)]}`;
      if (!used.has(fold(n))) { used.add(fold(n)); return n; }
    }
    const n = `Skater${seed}`; used.add(fold(n)); return n;
  };

  // one game's numbers, per position, from a random stream
  const poisson = (r, m) => { let l = Math.exp(-m), k = 0, p = 1; do { k++; p *= r(); } while (p > l); return k - 1; };
  const skaterGame = (r, pos, w) => {
    const d = pos === 'D';
    const sog = poisson(r, d ? 1.4 + w : 2.2 + 1.6 * w), g = Math.min(sog, poisson(r, d ? 0.06 + 0.04 * w : 0.18 + 0.2 * w));
    const a = poisson(r, d ? 0.22 + 0.2 * w : 0.28 + 0.3 * w), p = g + a;
    return { sog, g, a, p, ppp: Math.min(p, poisson(r, 0.1 + 0.1 * w)), hit: poisson(r, d ? 1.8 : 1.4 + w), blk: poisson(r, d ? 1.9 + w : 0.6 + 0.4 * w) };
  };
  const goalieGame = r => { const sa = Math.max(14, Math.round(27 + (r() - 0.5) * 12)), ga = Math.min(sa, poisson(r, 2.7)); return { sv: sa - ga, ga, sa }; };
  const totals = (games, n, keys) => keys.map(k => games.slice(0, n).reduce((a, x) => a + x[k], 0));

  // a player from a game log (newest first) and last season's log
  function entry(id, n, t, hs, log, prevLog, keys) {
    const o = { id, n, t, hs, gp: log.length, s: totals(log, log.length, keys) };
    for (const [k, c] of [['l5', 5], ['l10', 10], ['l20', 20]]) if (log.length >= c) o[k] = totals(log, c, keys);   // fewer games than the window: no list
    if (prevLog && prevLog.length) { o.pg = prevLog.length; o.p = totals(prevLog, prevLog.length, keys); }
    return o;
  }

  function build(pos) {
    const goalie = pos === 'G', keys = goalie ? GOALIE_STATS : SKATER_STATS, r = rng('posrank' + pos);
    const game = (rr, w) => goalie ? goalieGame(rr) : skaterGame(rr, pos, w);
    const pl = [];
    // the board's own players first: their mock games, so the card and the table agree
    const mine = PLAYERS.filter(p => p.sport === 'NHL' && BOARD_POS[p.pos] === pos);
    for (const p of mine) {
      const rr = rng('posrankboard' + p.name);
      const log = p.log.map(x => {
        const v = x.vals;
        if (goalie) { const sv = v.goalie_saves ?? 25, ga = Math.round(2 + rr() * 2); return { sv, ga, sa: sv + ga }; }
        const a = Math.min(v.assists ?? 0, v.points ?? 0), pts = v.points ?? 0, g = Math.min(pts - a, v.shots_onGoal ?? 0);
        const ppp = Math.min(pts, poisson(rr, 0.2)), hit = poisson(rr, 1.5), blk = poisson(rr, 1);   // (drawn in this order, as before)
        return { sog: v.shots_onGoal ?? 0, g, a, p: pts, ppp, hit: v.hits ?? hit, blk: v.blocks ?? blk };   // hits and blocks: his game log's
      });
      const prev = Array.from({ length: LAST_SEASON - Math.floor(rr() * 12) }, () => game(rr, p.w));
      pl.push(entry(goalie ? 8478000 + hash(p.name) % 1000 : nhlId(p), p.name, p.team, photo(p) || '', log, prev, keys));
    }
    // the rest, in club order, with the odd games-played counts the app must handle
    const GP = [3, 7, 15, 34, 33, 31, 29, 34, 32, 28, 34, 30, 34, 26, 22, 34, 33, 18];
    let i = 0;
    while (pl.length < COUNT[pos]) {
      const rr = rng('posrankfill' + pos + i), w = 0.2 + rr() * 0.9;
      const name = makeName(rr, pos + i), gp = GP[i % GP.length];
      const log = Array.from({ length: gp }, () => game(rr, w));
      const rookie = i % 7 === 3;                                                              // no last season
      const prev = rookie ? null : Array.from({ length: LAST_SEASON - Math.floor(rr() * 30) }, () => game(rr, w));
      pl.push(entry(8480000 + (pos.charCodeAt(0) - 64) * 1000 + i, name, CLUBS[i % CLUBS.length], '', log, prev, keys));
      i++;
    }
    // exact ties: twin players with the same numbers in every range, at the top of the list and in the middle
    for (const [a, b] of [[mine.length + 4, mine.length + 5], [mine.length + 12, mine.length + 13]]) {
      if (!pl[b] || !pl[a]) continue;
      const { id, n, t, hs } = pl[b];
      pl[b] = { ...JSON.parse(JSON.stringify(pl[a])), id, n, t, hs };
    }
    pl.sort((x, y) => x.n.localeCompare(y.n));
    // one player is spelled differently on the board: the table lists the board's spelling in "al"
    const al = {};
    const odd = pos === 'L' ? mine[0] : null;
    if (odd) {
      const row = pl.find(x => x.id === nhlId(odd)), [first, ...rest] = odd.name.split(' ');
      if (row) { row.n = `${first}ius ${rest.join(' ')}`; al[String(row.id)] = [fold(odd.name)]; }
    }
    pl.sort((x, y) => x.n.localeCompare(y.n));
    const dvp = {};
    keys.forEach((k, si) => {                                                                  // each club's league rank in what it allows: a spread of 1..32
      const ranks = Array.from({ length: 32 }, (_, j) => j + 1), rd = rng('posrankdvp' + pos + k);
      for (let j = ranks.length - 1; j > 0; j--) { const m = Math.floor(rd() * (j + 1)); [ranks[j], ranks[m]] = [ranks[m], ranks[j]]; }
      CLUBS.forEach((c, ci) => { (dvp[c] ||= [])[si] = ranks[ci]; });
    });
    dvp[CLUBS[CLUBS.length - 1]][keys.length - 1] = null;                                      // a rank that is missing
    return { sp: 'NHL', pos, u: day(START - 24 * HOUR), sid: 20262027, season: '26/27', prev: '25/26', stats: keys,
      min: { l5: 5, l10: 10, l20: 20, s: Math.ceil(SEASON_GAMES / 2), p: Math.ceil(LAST_SEASON / 2) }, pl, al, dvp, up: UP };
  }

  // the games of the next four days, the first one two hours from now like the board's own
  const SLOTS = [[2, 0, 1], [2.5, 2, 3], [4, 6, 7], [27, 5, 0], [28, 1, 4], [30.5, 3, 2], [52, 7, 6], [53, 4, 5], [75, 0, 3], [76.5, 2, 1]];
  const UP = SLOTS.map(([h, a, b]) => [new Date(START + h * HOUR).toISOString().replace(/\.\d+Z$/, 'Z'), CLUBS[a], CLUBS[b]]);

  const tables = {};
  return function posrank(sportParam) {                                                        // undefined: not a position key
    const m = /^nhlr([clrdg])$/.exec(norm(sportParam));
    if (!m) return undefined;
    const pos = m[1].toUpperCase();
    return tables[pos] ||= build(pos);
  };
}

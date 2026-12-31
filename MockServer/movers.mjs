// Made-up answer of GET /api/movers?sport=<S> for the mock board (the contract is
// props-board-site/tests/movers_contract.md, section 2). Nothing in an answer is typed in: every list is COMPUTED by the
// contract's rules from the mock's own board rows (ROWS), its made-up game logs (PLAYERS, newest game first) and a made-up
// saved line history, so each number on screen can be checked by hand (movers_check.mjs does exactly that).
//
// Two things are shaped on purpose, because random games leave most lists empty:
//  - plantStories() is run by server.mjs BEFORE the board is built. It rewrites the newest games of a few players (an
//    over and an under performer just past and just short of the 10 percent line, streaks of different lengths, a heater,
//    big minutes jumps), so the board's lines and hit rates already agree with the games. Everything else is left alone.
//  - the saved line history (one entry per book and change, as the real server keeps it) holds a single price for most
//    props, as on the real board today; a few props in each sport have moved lines and moved prices.
// Most Researched is counted from real opens of /api/detail (once per account per prop per day) on top of seeded made-up
// counts that give the ranks moves up, down, none and "new".
//
// Test helpers (server.mjs sends /__movers here): ?empty=1|0 (every list empty, or back) and ?history=1|0 (line and odds
// movement absent, or present; present is the default).

const HOUR = 3600e3;
const BASKETBALL = new Set(['NBA', 'NCAAB', 'WNBA']);
const SHORTEST = 350 / 450;                 // implied chance of -350: a side priced shorter is left out of streaks and the heater

const TABS = {
  NBA: [['points', 'Points'], ['assists', 'Assists'], ['rebounds', 'Rebs'], ['threePointersMade', '3PTM']],
  NHL: [['shots_onGoal', 'SOG'], ['goals', 'Goals'], ['points', 'Points'], ['assists', 'Assists']],
  NFL: [['passing_yards', 'Pass Yds'], ['rushing_yards', 'Rush Yds'], ['receiving_yards', 'Rec Yds'], ['touchdowns', 'TDs']],
  UCL: [['shots', 'Shots'], ['shots_onTarget', 'SOT'], ['goals', 'Goals'], ['assists', 'Assists']],
};
TABS.NCAAB = TABS.WNBA = TABS.NBA; TABS.MLS = TABS.UCL;

const mean = a => a.length ? a.reduce((p, c) => p + c, 0) / a.length : 0;
const round1 = v => Math.round(v * 10) / 10;
const median = a => { if (!a.length) return 0; const b = [...a].sort((x, y) => x - y), m = b.length >> 1; return b.length % 2 ? b[m] : (b[m - 1] + b[m]) / 2; };

// ---------- the stories (run before the board is built) ----------
export function plantStories({ PLAYERS, rng, combos }) {
  const mainLine = (p, stat) => {                                           // the board's own rule (server.mjs, props)
    const med = median(p.log.map(x => x.vals[stat]).slice(0, 20));
    return Math.max(0.5, Math.floor(med) + (rng('prop' + p.name + stat)() < 0.55 ? 0.5 : -0.5));
  };
  const setVal = (p, i, stat, v) => {                                       // one number, with the game's other numbers kept possible
    const x = p.log[i]; if (!x) return;
    v = Math.max(0, Math.round(v));
    x.vals[stat] = v;
    if (p.sport === 'NHL') {
      if (stat === 'points') x.vals.assists = Math.min(x.vals.assists ?? 0, v);
      if (stat === 'assists') x.vals.points = Math.max(x.vals.points ?? 0, v);
      if (x.vals.shots_onGoal != null) x.vals.shots_onGoal = Math.max(x.vals.shots_onGoal, (x.vals.points ?? 0) - (x.vals.assists ?? 0));
    }
    if (x.vals.threePointersMade != null && x.vals.points != null) x.vals.threePointersMade = Math.min(x.vals.threePointersMade, Math.floor(x.vals.points / 3));
    combos(p.sport, x.vals);
  };
  // the last 5 games average about `pct` (0.24 = 24 percent) past the line; the line follows the games, so it is found again
  const aim = (p, stat, pct) => {
    for (let it = 0; it < 12; it++) {
      const line = mainLine(p, stat), sum = Math.round(line * (1 + pct) * 5), base = Math.floor(sum / 5), rem = sum - base * 5;
      const amp = Math.min(2, Math.floor(base / 3)), swing = [1, -1, 0, 2, -2];
      for (let i = 0; i < 5; i++) setVal(p, i, stat, base + (i < rem ? 1 : 0) + Math.round(amp * swing[i] / 2));
      if (mainLine(p, stat) === line) break;
    }
  };
  // the newest n games finish past the line (over) or short of it, and the game before does not
  const streak = (p, stat, n, over) => {
    for (let it = 0; it < 12; it++) {
      const line = mainLine(p, stat);
      for (let i = 0; i < n; i++) {
        const k = Math.round(line * 0.12 * (1 + (i % 3)) / 2);
        setVal(p, i, stat, over ? Math.ceil(line) + k : Math.max(0, Math.floor(line) - k));
      }
      setVal(p, n, stat, over ? Math.max(0, Math.floor(line) - 1) : Math.ceil(line) + 2);
      if (mainLine(p, stat) === line) break;
    }
  };
  const minutes = (p, list) => list.forEach((m, i) => { if (p.log[i]) p.log[i].min = m; });
  const of = sport => PLAYERS.filter(p => p.sport === sport);

  const nba = of('NBA');
  aim(nba[0], 'points', 0.24);               // the heater: over the line in each of the last 5, the biggest gap on the board
  aim(nba[3], 'rebounds', 0.15);
  aim(nba[7], 'points', 0.106);              // just past the 10 percent line
  aim(nba[9], 'assists', 0.094);             // just short of it: not listed
  aim(nba[1], 'points', -0.22);
  aim(nba[10], 'points', -0.104);            // just past, on the Under side
  aim(nba[13], 'rebounds', -0.092);          // just short: not listed
  streak(nba[14], 'assists', 7, true); streak(nba[15], 'points', 5, true); streak(nba[16], 'rebounds', 9, true);
  streak(nba[21], 'points', 6, false); streak(nba[22], 'rebounds', 5, false); streak(nba[23], 'assists', 8, false);
  minutes(nba[29], [42, 40, 43]); minutes(nba[36], [38, 36, 39]); minutes(nba[44], [30, 31, 29]);   // the first is the card; the last is a small jump

  const nhl = of('NHL');
  aim(nhl[0], 'shots_onGoal', 0.34);         // the heater of the NHL
  aim(nhl[4], 'goalie_saves', 0.102); aim(nhl[9], 'goalie_saves', 0.094);
  aim(nhl[1], 'shots_onGoal', 0.12);
  aim(nhl[2], 'shots_onGoal', -0.2); aim(nhl[14], 'goalie_saves', -0.104); aim(nhl[3], 'shots_onGoal', -0.092);
  streak(nhl[5], 'points', 5, true); streak(nhl[7], 'points', 7, true); streak(nhl[10], 'assists', 6, true);
  streak(nhl[11], 'points', 5, false); streak(nhl[12], 'points', 8, false); streak(nhl[16], 'assists', 6, false);

  const nc = of('NCAAB');
  if (nc.length >= 8) { aim(nc[0], 'points', 0.2); aim(nc[4], 'points', -0.18); streak(nc[1], 'assists', 5, true); minutes(nc[2], [43, 42, 44]); }
  const nfl = of('NFL');
  if (nfl.length >= 12) { aim(nfl[0], 'passing_yards', 0.14); aim(nfl[6], 'passing_yards', -0.15); }
}

// ---------- the answer ----------
export function makeMovers({ PLAYERS, ROWS, rng, hash, american, implied, START }) {
  let emptyAll = false, historyOn = true, failing = false, CAP = 10;                         // CAP: 10 rows a list; the mock's own check asks for every row with all=1 (not in the contract)
  const key = r => [r.sport, r.player, r.stat].join('|');
  const mainRows = ROWS.filter(r => r.is_main);
  const playerOf = new Map(PLAYERS.map(p => [p.sport + '|' + p.name, p]));
  const logOf = (sport, name, stat) => { const p = playerOf.get(sport + '|' + name); return p ? p.log.map(x => x.vals[stat]).filter(v => v != null) : []; };

  // a row's prices, one entry per book: { book, over, under }
  const prices = r => r.books.split(',').map(b => { const [bk, odds] = b.split('|'), [o, u] = (odds || '').split('/'); return { book: bk, over: o || null, under: u || null }; });
  const best = (r, side) => {                                               // the best price a side has: the longest, with its book
    let top = null;
    for (const x of prices(r)) { const v = x[side]; if (v && (!top || implied(v) < implied(top.price))) top = { price: v, book: x.book }; }
    return top;
  };

  // ---- saved line history: per prop, per book, in time order [{ t (ms), line, over }] ----
  const hist = new Map();
  const histKey = r => [r.game, r.player, r.stat].join('\u0001');
  for (const r of ROWS) if (r.is_main) hist.set(histKey(r), Object.fromEntries(prices(r).map(x => [x.book, [{ t: START - 1 * HOUR, line: r.line, over: x.over }]])));
  const stamps = [-30, -22, -14, -6, -1];
  const orderBy = (sport, tag) => mainRows.filter(r => r.sport === sport && prices(r).length >= 1 && r.player && r.avg_l10 != null).sort((a, b) => hash(tag + a.player + a.stat) - hash(tag + b.player + b.stat));
  for (const sport of [...new Set(ROWS.map(r => r.sport))]) {
    const pool = orderBy(sport, 'mv'), nLines = sport === 'NBA' ? 8 : sport === 'NHL' ? 7 : 2, nOdds = sport === 'NBA' ? 7 : sport === 'NHL' ? 6 : 2;
    const usedPlayers = new Set(), pick = n => { const out = []; for (const r of pool) { if (out.length >= n) break; if (usedPlayers.has(r.player)) continue; usedPlayers.add(r.player); out.push(r); } return out; };
    pick(nLines).forEach((r, i) => {                                         // line moves: the larger change is at one book, a smaller one at another
      const bks = prices(r), step = r.line >= 20 ? 1 : 0.5, small = r.line >= 20 ? 0.5 : 0.5;
      const down = r.line >= 2.5 ? i % 3 === 2 : true;                      // a line of 0.5 or 1.5 can only have come down; one in three of the rest did
      const big = (1 + (i % 3)) * step * (down ? -1 : 1), little = small * (down ? -1 : 1);
      const h = hist.get(histKey(r));
      bks.forEach((x, bi) => {
        const first = Math.max(0.5, r.line - (bi === 0 ? big : bi === 1 ? little : 0));   // the book's first line; the later books posted the present one
        if (first === r.line) return;
        h[x.book] = stamps.map((hrs, k) => ({ t: START + hrs * HOUR, line: k < 3 ? first : r.line, over: x.over }));
      });
    });
    pick(nOdds).forEach((r, i) => {                                         // odds moves: the line stays, the Over price walks
      const x = prices(r)[i % prices(r).length], now = implied(x.over), dir = i % 2 ? 1 : -1;   // dir -1: the chance fell (the Over pays more)
      const open = Math.min(0.9, Math.max(0.1, now - dir * (0.04 + 0.025 * (i % 4))));
      const n = 3 + (i % 3), steps = stamps.slice(-n), h = hist.get(histKey(r));
      h[x.book] = steps.map((hrs, k) => {
        const p = k === 0 ? open : k === n - 1 ? now : open + (now - open) * (k / (n - 1)) + (k % 2 ? 0.012 : -0.008);
        return { t: START + hrs * HOUR, line: r.line, over: k === n - 1 ? x.over : american(p) };
      });
    });
  }

  // ---- Most Researched ----
  const SEEDED = { today: new Map(), yesterday: new Map(), prior: new Map() };   // prop key -> number of made-up people
  const opens = new Map();                                                       // 'YYYY-MM-DD|prop key' -> Set of accounts
  const day = off => new Date(Date.now() - off * 24 * HOUR).toISOString().slice(0, 10);
  for (const sport of [...new Set(ROWS.map(r => r.sport))]) {
    const rows = mainRows.filter(r => r.sport === sport).sort((a, b) => hash('mr' + key(a)) - hash('mr' + key(b)));
    const top = [], seenPlayer = new Set();
    for (const r of rows) { if (top.length >= 8) break; if (!seenPlayer.has(r.player)) { seenPlayer.add(r.player); top.push(r); } }
    // today's ranks R0..R7; the two days before ranked R1, R0, R2, R4, R6, R7 (R3 and R5 new): moves +1, -1, 0, new, -1
    const todayScores = [14, 12, 11, 9, 8, 6, 5, 4], priorOrder = [1, 0, 2, 4, 6, 7], priorScores = [10, 9, 8, 7, 6, 5];
    top.forEach((r, i) => { SEEDED.today.set(key(r), todayScores[i]); });
    priorOrder.forEach((ri, i) => { if (top[ri]) SEEDED.prior.set(key(top[ri]), priorScores[i]); });
    if (top[5]) SEEDED.yesterday.set(key(top[5]), 1);                        // one of yesterday's people: still below the top five
    for (const [stat] of TABS[sport] || []) {                                    // every stat tab gets a few props to rank
      rows.filter(r => r.stat === stat && !SEEDED.today.has(key(r))).slice(0, 5).forEach((r, i) => SEEDED.today.set(key(r), [3, 3, 2, 2, 1][i]));
    }
  }
  const people = (k, offs) => { const s = new Set(); for (const o of offs) for (const a of opens.get(day(o) + '|' + k) || []) s.add(a); return s.size; };
  const score = (r, now) => now ? (SEEDED.today.get(key(r)) || 0) + (SEEDED.yesterday.get(key(r)) || 0) + people(key(r), [0, 1])
                              : (SEEDED.prior.get(key(r)) || 0) + people(key(r), [2, 3]);
  function noteOpen(user, q) {                                                   // GET /api/detail: once per account per prop per day
    const sport = q.get('sport'), player = q.get('player'), stat = q.get('stat');
    if (!user || !sport || !player || !stat) return;
    const k = day(0) + '|' + [sport, player, stat].join('|');
    if (!opens.has(k)) opens.set(k, new Set());
    opens.get(k).add(user);
  }
  const rankRow = (r, rank, move) => ({ rank, move, player: r.player, team: r.team, stat: r.stat, line: r.line, game: r.game, game_time: r.game_time });
  const order = (a, b) => b.s - a.s || (a.r.game_time < b.r.game_time ? -1 : a.r.game_time > b.r.game_time ? 1 : 0) || (a.r.player < b.r.player ? -1 : a.r.player > b.r.player ? 1 : 0);
  function researched(sport) {
    const live = mainRows.filter(r => r.sport === sport && r.game_time > new Date().toISOString());
    const now = live.map(r => ({ r, s: score(r, true) })).filter(x => x.s > 0).sort(order);
    if (!now.length) return { tabs: [] };
    const before = live.map(r => ({ r, s: score(r, false) })).filter(x => x.s > 0).sort(order);
    const was = new Map(before.map((x, i) => [key(x.r), i + 1]));
    const tabs = [{ key: 'trends', label: 'Trends', rows: now.slice(0, 5).map((x, i) => rankRow(x.r, i + 1, was.has(key(x.r)) ? was.get(key(x.r)) - (i + 1) : null)) }];
    for (const [stat, label] of TABS[sport] || []) {
      const rows = now.filter(x => x.r.stat === stat).slice(0, 5).map((x, i) => rankRow(x.r, i + 1, null));
      if (rows.length) tabs.push({ key: stat, label, rows });
    }
    return { tabs };
  }

  // ---- the lists ----
  const rowOf = (r, side, o) => ({ player: r.player, team: r.team, stat: r.stat, line: r.line, side, game: r.game, game_time: r.game_time, avg: null, pct: null, n: null, of: null, price: o.price, book: o.book });
  const live = sport => mainRows.filter(r => r.sport === sport && r.game_time > new Date().toISOString());

  const tie = (a, b) => a.player < b.player ? -1 : a.player > b.player ? 1 : a.stat < b.stat ? -1 : a.stat > b.stat ? 1 : 0;   // equal numbers: by name, then stat
  function performers(sport) {
    const over = [], under = [];
    for (const r of live(sport)) {
      const log = logOf(sport, r.player, r.stat);
      if (r.line < 1.5 || log.length < 5) continue;
      const avg = round1(mean(log.slice(0, 5))), pct = round1((avg - r.line) / r.line * 100);
      if (pct >= 10) { const o = best(r, 'over'); if (o) over.push({ ...rowOf(r, 'over', o), avg, pct }); }
      if (pct <= -10) { const o = best(r, 'under'); if (o) under.push({ ...rowOf(r, 'under', o), avg, pct }); }
    }
    const oneEach = (list, sign) => {                                          // one row per player: his strongest
      const m = new Map();
      for (const x of list.sort((a, b) => sign * (b.pct - a.pct) || tie(a, b))) if (!m.has(x.player)) m.set(x.player, x);
      return [...m.values()].slice(0, CAP);
    };
    return { over: oneEach(over, 1), under: oneEach(under, -1) };
  }

  function streaks(sport) {
    const hot = [], cold = [];
    for (const r of live(sport)) {
      const log = logOf(sport, r.player, r.stat);
      for (const side of ['over', 'under']) {
        let n = 0;
        while (n < log.length && (side === 'over' ? log[n] > r.line : log[n] < r.line)) n++;
        if (n < 5) continue;
        const o = best(r, side);
        if (!o || implied(o.price) > SHORTEST) continue;
        const avg = round1(mean(log.slice(0, n)));
        (side === 'over' ? hot : cold).push({ ...rowOf(r, side, o), avg, n, gap: side === 'over' ? avg - r.line : r.line - avg });
      }
    }
    const fin = list => {
      const m = new Map();
      for (const x of list.sort((a, b) => b.n - a.n || b.gap - a.gap || tie(a, b))) if (!m.has(x.player)) m.set(x.player, x);
      return [...m.values()].slice(0, CAP).map(({ gap, ...x }) => x);
    };
    return { hot: fin(hot), cold: fin(cold) };
  }

  function heater(sport) {
    let top = null;
    for (const r of live(sport)) {
      const log = logOf(sport, r.player, r.stat);
      if (r.line < 1.5 || log.length < 5) continue;
      const l5 = log.slice(0, 5), n = l5.filter(v => v > r.line).length;
      const o = best(r, 'over');
      if (n < 4 || !o || implied(o.price) > SHORTEST) continue;
      const avg = round1(mean(l5)), ratio = avg / r.line;
      if (!top || ratio > top.ratio) top = { ratio, row: { ...rowOf(r, 'over', o), avg, pct: round1((avg - r.line) / r.line * 100), n, of: 5 } };
    }
    return top ? top.row : null;
  }

  // hockey ice time per game, in minutes with two decimals, newest first: made up once from the player's name (the real
  // server reads the table dvp:nhlu). Four skaters (the 2nd, 7th, 12th and 4th the board has) have their last 3 games
  // lifted so the season-to-last-3 jump is 5.4, 3.1, 2.15 (just over the 2.0 line) and 1.8 (just under it).
  const toiMemo = new Map();
  const skaters = PLAYERS.filter(p => p.sport === 'NHL' && p.pos !== 'G');
  const TOI_JUMP = new Map([[skaters[1], 5.4], [skaters[6], 3.1], [skaters[11], 2.15], [skaters[3], 1.8]]);
  const toiLog = p => {
    if (!toiMemo.has(p)) {
      const r = rng('toi' + p.name), base = (p.pos === 'D' ? 19 : 14) + 6 * p.w;
      const v = p.log.map(() => Math.round((base + (r() - 0.5) * 3) * 100) / 100);
      const J = TOI_JUMP.get(p);
      if (J && v.length >= 8) {                                                // jump = to - from, from over every game: to = rest + J * N / (N - 3)
        const N = v.length, rest = mean(v.slice(3)), to = rest + J * N / (N - 3);
        for (let i = 0; i < 3; i++) v[i] = Math.round((to + (i - 1) * 0.3) * 100) / 100;
      }
      toiMemo.set(p, v);
    }
    return toiMemo.get(p);
  };
  const round2 = v => Math.round(v * 100) / 100;

  function usage(sport) {
    const bball = BASKETBALL.has(sport), hockey = sport === 'NHL';
    if (!bball && !hockey) return { card: null, rows: [] };
    const onBoard = new Set(live(sport).map(r => r.player)), list = [];
    for (const p of PLAYERS.filter(x => x.sport === sport && onBoard.has(x.name) && !(hockey && x.pos === 'G'))) {
      if (p.log.length < 8) continue;
      const series = hockey ? toiLog(p) : p.log.map(x => x.min), dp = hockey ? round2 : round1;
      const fromRaw = mean(series), toRaw = mean(series.slice(0, 3)), jump = dp(toRaw - fromRaw);
      if (jump < (hockey ? 2.0 : 4.0)) continue;
      const g = live(sport).find(r => r.player === p.name);
      list.push({ p, player: p.name, team: p.team, game: g.game, game_time: g.game_time, unit: hockey ? 'toi' : 'min', from: dp(fromRaw), to: dp(toRaw), jump });
    }
    list.sort((a, b) => b.jump - a.jump || (a.player < b.player ? -1 : 1));
    if (!list.length) return { card: null, rows: [] };
    const rows = list.slice(0, 5).map(({ p, ...x }) => ({ ...x, stat: null, line: null, avg3: null }));
    const top = list[0], mine = live(sport).filter(r => r.player === top.player);
    const pr = hockey ? (mine.find(r => r.stat === 'shots_onGoal') || mine.find(r => r.stat === 'points')) : (mine.find(r => r.stat === 'points') || mine[0]);
    const card = pr ? { ...rows[0], stat: pr.stat, line: pr.line, avg3: round1(mean(top.p.log.slice(0, 3).map(x => x.vals[pr.stat] ?? 0))) } : rows[0];
    rows[0] = card;
    return { card, rows };
  }

  function movement(sport) {                                                    // line and odds movement, from the saved history
    const lines = [], odds = [];
    for (const r of live(sport)) {
      const h = hist.get(histKey(r)); if (!h) continue;
      let bestLine = null;
      for (const [book, pts] of Object.entries(h)) {
        if (pts.length < 2) continue;
        const a = pts[0], z = pts[pts.length - 1];
        if (a.line !== z.line) { const d = Math.abs(z.line - a.line); if (!bestLine || d > bestLine.d) bestLine = { d, row: { player: r.player, team: r.team, stat: r.stat, game: r.game, game_time: r.game_time, book, from: a.line, to: z.line } }; }
      }
      if (bestLine) { lines.push(bestLine); continue; }
      let bestOdds = null;
      for (const [book, pts] of Object.entries(h)) {
        if (pts.length < 2) continue;
        const a = pts[0], z = pts[pts.length - 1];
        if (a.over && z.over && a.over !== z.over) { const d = Math.abs(implied(z.over) - implied(a.over)); if (!bestOdds || d > bestOdds.d) bestOdds = { d, row: { player: r.player, team: r.team, stat: r.stat, line: r.line, game: r.game, game_time: r.game_time, book, open: a.over, now: z.over, points: pts.map(x => [new Date(x.t).toISOString(), x.over]) } }; }
      }
      if (bestOdds) odds.push(bestOdds);
    }
    lines.sort((a, b) => b.d - a.d || (a.row.player < b.row.player ? -1 : 1));
    odds.sort((a, b) => b.d - a.d || (a.row.player < b.row.player ? -1 : 1));
    return { lines: lines.slice(0, 6).map(x => x.row), odds: odds.slice(0, 5).map(x => x.row) };
  }

  function answer(sport, boardEmpty = false, all = false) {
    CAP = all ? 1e9 : 10;
    const base = { sport, asof: new Date().toISOString(), heater: null, over: [], under: [], hot: [], cold: [], usage: { card: null, rows: [] }, lines: [], odds: [], researched: { tabs: [] } };
    if (emptyAll || boardEmpty || !ROWS.some(r => r.sport === sport)) return base;
    const mv = historyOn ? movement(sport) : { lines: [], odds: [] };
    return { ...base, heater: heater(sport), ...performers(sport), ...streaks(sport), usage: usage(sport), lines: mv.lines, odds: mv.odds, researched: researched(sport) };
  }

  // /__movers?empty=1|0 and ?history=1|0; true when the request was this helper's
  function helper(route, q, send, res) {
    if (route !== '/__movers') return false;
    if (q.get('toi') === '1') { const o = {}; for (const p of skaters) o[p.name] = toiLog(p); send(res, 200, { toi: o }); return true; }   // the made-up ice times (the check reads this)
    if (q.get('opens') === '1') {                                              // how many accounts opened each prop today (the check reads this)
      const out = {}, t = day(0) + '|';
      for (const [k, set] of opens) if (k.startsWith(t)) out[k.slice(t.length)] = set.size;
      send(res, 200, { opens: out }); return true;
    }
    if (q.has('empty')) emptyAll = q.get('empty') !== '0';
    if (q.has('history')) historyOn = q.get('history') !== '0';
    if (q.has('fail')) failing = q.get('fail') !== '0';
    send(res, 200, { ok: true, empty: emptyAll, history: historyOn, note: `every list is ${emptyAll ? 'empty' : 'back'}, line and odds movement are ${historyOn ? 'present' : 'absent'}, /api/movers ${failing ? 'answers 404 like a server without the route' : 'answers'} (test helper)` });
    return true;
  }

  return { answer, noteOpen, helper, failing: () => failing, tabsOf: sport => (TABS[sport] || []).map(x => x[0]) };
}

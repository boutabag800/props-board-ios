// Made-up college basketball tables for the mock board: the league index ("cbx") and one table per mock
// college team ("cbt<team key>"), in the shape of the real job's tables (the contract is
// props-board-site/tests/college_contract.md). They are served by the mock's /api/dvp.
//
// The players who are on the mock board keep the numbers of their mock game logs, so a bar on the card and
// the same game's line in a team table agree. Everything else (teammates, opponents, ranks, odds) is invented,
// but each table agrees with itself: averages are the averages of the lines, records follow the scores, and a
// team's ranks in the index are the ranks in its own table.

export function makeCollegeApi({ PLAYERS, LEAGUE, SCHEDULE, rng, hash, clamp, metaDay, makeNameOnce, norm, getShort }) {
  const ST = ['pts', 'reb', 'ast', 'tpm', 'pra', 'pr', 'pa', 'ra', 'tov'];
  const N = 362;                                       // a pretend league, so ranks and letters look like real ones
  const NPOS = { G: 2700, F: 1900, C: 430 };
  const TEAMS = LEAGUE.NCAAB;                          // { ab, key, name, nick }
  const INFO = {                                       // conference, color, ESPN id (for the logo), short name
    COR: ['Ivy', 'b31b1b', '172', 'Cornell'], WASH: ['Big Ten', '4b2e83', '264', 'Washington'], GONZ: ['WCC', '041e42', '2250', 'Gonzaga'],
    ARIZ: ['Big 12', 'ab0520', '12', 'Arizona'], UCLA: ['Big Ten', '2d68c4', '26', 'UCLA'], ORE: ['Big Ten', '154733', '2483', 'Oregon'],
  };
  const keyOf = t => norm(t.name).slice(0, 48);
  const shortTeam = t => (INFO[t.ab] && INFO[t.ab][3]) || t.name;
  const byAb = ab => TEAMS.find(t => t.ab === ab);
  const int = (r, lo, hi) => lo + Math.floor(r() * (hi - lo + 1));
  const sum = a => a.reduce((p, c) => p + c, 0);
  const r1 = v => Math.round(v * 10) / 10;
  const pid = name => String(4000000 + hash('cbpid' + name) % 900000);
  const shortName = name => { const p = name.split(' '); return p[0][0] + '. ' + p.slice(1).join(' '); };
  const label = meta => meta.split('|')[0];
  const season = (() => { const d = new Date(), y = d.getMonth() >= 6 ? d.getFullYear() : d.getFullYear() - 1; return String(y).slice(2) + '/' + String(y + 1).slice(2); })();
  const sums = l => { const [, pts, reb, ast, tpm, , , tov] = l; return [pts, reb, ast, tpm, pts + reb + ast, pts + reb, pts + ast, reb + ast, tov]; };

  // ---- a team's schedule, oldest first: [{ meta, date, where, opp (abbreviation) }] ----
  function scheduleOf(t) {
    const mine = PLAYERS.filter(p => p.sport === 'NCAAB' && p.team === t.ab);
    const seen = new Map();
    for (const p of mine) for (const e of p.log) if (!seen.has(e.meta)) seen.set(e.meta, e);
    let games = [...seen.values()].map(e => ({ meta: e.meta, date: metaDay(e.meta), where: e.meta.split('|')[1] === 'vs' ? 'h' : 'a', opp: e.opp }));
    if (!games.length) {                               // a team with nobody on the board: an invented schedule
      const r = rng('cbsched' + t.ab), pool = TEAMS.filter(x => x.ab !== t.ab);
      let day = 2;
      for (let i = 0; i < 12; i++) {
        const d = new Date(Date.now() - day * 86400e3), o = pool[Math.floor(r() * pool.length)], home = r() < 0.5;
        const meta = `${d.getMonth() + 1}/${d.getDate()}|${home ? 'vs' : '@'}|${o.key}`;
        games.push({ meta, date: metaDay(meta), where: i === 5 ? 'n' : home ? 'h' : 'a', opp: o.ab });
        day += int(r, 3, 5);
      }
    }
    return games.sort((a, b) => a.date < b.date ? -1 : a.date > b.date ? 1 : 0);
  }

  // ---- one invented line: [minutes, points, rebounds, assists, threes, field goals tried, threes tried, turnovers, started] ----
  function line(r, pos, min, started) {
    const k = min / 30;
    const tpm = pos === 'C' ? (r() < 0.15 ? 1 : 0) : int(r, 0, Math.round(3 * k));
    const pts = Math.max(tpm * 3, Math.round(k * (pos === 'G' ? 13 : pos === 'F' ? 11 : 10) * (0.5 + r())));
    const reb = Math.round(k * (pos === 'C' ? 8 : pos === 'F' ? 6 : 3) * (0.4 + 1.2 * r()));
    const ast = Math.round(k * (pos === 'G' ? 4.5 : 2) * (0.3 + 1.4 * r()));
    const fga = Math.max(tpm + 1, Math.round(pts / 1.2) + int(r, 0, 3)), tpa = Math.min(fga, tpm + int(r, 0, 3));
    return [min, pts, reb, ast, tpm, fga, tpa, int(r, 0, Math.max(1, Math.round(3 * k))), started ? 1 : 0];
  }
  const boardLine = (r, e) => {                        // a board player's line: his mock game log, plus invented attempts
    const v = e.vals, tpm = v.threePointersMade ?? 0, pts = v.points ?? 0;
    const fga = Math.max(tpm + 1, Math.round(pts / 1.2) + int(r, 0, 3));
    return [e.min, pts, v.rebounds ?? 0, v.assists ?? 0, tpm, fga, Math.min(fga, tpm + int(r, 0, 3)), int(r, 0, 4), 1];
  };

  const built = new Map();
  function teamTable(t) {
    if (built.has(t.ab)) return built.get(t.ab);
    const key = keyOf(t), [conf, color, id] = INFO[t.ab] || ['', '777777', '', ''];
    const games = scheduleOf(t), n = games.length, r = rng('cbteam' + t.ab);
    const cut = getShort ? getShort() : 0;             // the mock's /__short helper: the board players have only their latest games

    // the roster: the board's players first, then invented teammates
    const roster = PLAYERS.filter(p => p.sport === 'NCAAB' && p.team === t.ab).map(p => ({ name: p.name, pos: p.pos, board: p }));
    const want = ['F', 'G', 'C', 'F', 'G', 'G', 'F', 'C', 'G'];
    // minutes add up to about 200 a game: next to the board's four starters a fifth regular and a short bench,
    // or, for a team with nobody on the board, a whole rotation
    const share = roster.length ? [0.72, 0.45, 0.3, 0.2, 0.1] : [0.85, 0.8, 0.78, 0.72, 0.65, 0.45, 0.35, 0.25, 0.15];
    for (let i = 0; roster.length < 9; i++) roster.push({ name: makeNameOnce(`cb${t.ab}${i}`), pos: want[i % want.length], w: share[i] ?? 0.1 });
    const out = roster.find(p => !p.board);            // the first invented teammate: a regular who has missed the latest three games
    const log = {}, starters = new Set(roster.slice(0, 5).map(p => p.name));
    for (const p of roster) {
      const pr = rng('cbline' + t.ab + p.name);
      log[pid(p.name)] = games.map((g, gi) => {
        if (p.board) {
          const at = p.board.log.findIndex(e => e.meta === g.meta);
          if (at < 0) return 0;                        // on the team's list, did not play
          if (cut > 0 && at >= cut) return null;       // /__short: he was not with the team yet
          return boardLine(pr, p.board.log[at]);
        }
        if (p === out && gi >= n - 3) return 0;
        if (p !== out && roster.indexOf(p) === 8 && gi < 2) return null;      // the last man joined late: not on the first two lists
        if (pr() < 0.07) return 0;
        return line(pr, p.pos, Math.round(clamp(40 * p.w + (pr() - 0.5) * 8, 3, 36)), starters.has(p.name));
      });
    }

    // the other side of every game: nine invented opposing players, and the score
    const opp = games.map((g, gi) => {
      const o = byAb(g.opp), gr = rng('cbopp' + t.ab + g.meta), pos = ['G', 'G', 'F', 'F', 'C', 'G', 'F', 'G', 'C'];
      const mins = [35, 33, 31, 29, 26, 19, 14, 8, 5];
      return pos.map((ps, i) => {                      // short name, position, minutes, points, rebounds, assists, threes, turnovers
        const l = line(gr, ps, mins[i], i < 5);
        return [shortName(makeNameOnce(`cbo${o ? o.ab : 'x'}${i}`)), ps, l[0], l[1], l[2], l[3], l[4], l[7]];
      });
    });
    const own = games.map((_, gi) => sum(roster.map(p => { const l = log[pid(p.name)][gi]; return l ? l[1] : 0; })));
    const theirs = opp.map((ls, gi) => { const s = sum(ls.map(l => l[3])); return s === own[gi] ? s + 1 : s; });
    const g = games.map((x, gi) => {
      const o = byAb(x.opp), confGame = o && INFO[o.ab] && INFO[o.ab][0] === conf ? 1 : 0;
      return [`mock${t.ab}${x.date.replace(/-/g, '')}`.toLowerCase(), x.date, label(x.meta), x.where, o ? keyOf(o) : '', o ? o.ab : x.opp, own[gi], theirs[gi], confGame];
    });
    const wl = rows => { const w = rows.filter(x => x[6] > x[7]).length; return `${w}-${rows.length - w}`; };
    const rec = [wl(g), wl(g.filter(x => x[8])), wl(g.filter(x => x[3] === 'h')), wl(g.filter(x => x[3] === 'a'))];

    // what this team allows: averages of the opposing lines; ranks are invented, the same ones the index carries
    const allowed = (idx, posOnly) => idx.length ? ST.map((_, si) => r1(sum(idx.map(gi => sum(opp[gi].filter(l => !posOnly || l[1] === posOnly).map(l => sums([0, l[3], l[4], l[5], l[6], 0, 0, l[7]])[si])))) / idx.length)) : ST.map(() => null);
    const all = g.map((_, i) => i), rank = (tag, si) => 1 + hash('cbrank' + t.ab + tag + ST[si]) % N;
    const vAll = allowed(all), vH = allowed(all.filter(i => g[i][3] === 'h')), vA = allowed(all.filter(i => g[i][3] === 'a'));
    vAll[0] = r1(sum(theirs) / Math.max(1, n));        // points allowed is the average score against
    const def = ST.map((_, si) => [vAll[si], rank('all', si), vH[si], vH[si] == null ? 0 : rank('home', si), vA[si], vA[si] == null ? 0 : rank('away', si)]);
    const dvp = {};
    for (const ps of ['G', 'F', 'C']) { const v = allowed(all, ps); dvp[ps] = ST.map((_, si) => [v[si], rank(ps, si)]); }

    // the players: averages of their own lines
    const pl = roster.map(p => {
      const lines = log[pid(p.name)].filter(Boolean), gp = lines.length;
      if (!gp) return null;
      const avg = ST.map((_, si) => r1(sum(lines.map(l => sums(l)[si])) / gp));
      return { mins: sum(lines.map(l => l[0])), row: [pid(p.name), p.name, shortName(p.name), p.pos, String(1 + hash('cbno' + p.name) % 55), gp, r1(sum(lines.map(l => l[0])) / gp),
        ...avg.map((a, si) => [a, gp >= 3 ? 1 + hash('cbprank' + p.name + ST[si]) % NPOS[p.pos] : 0]), r1(sum(lines.map(l => l[5])) / gp), r1(sum(lines.map(l => l[6])) / gp)] };
    }).filter(Boolean).sort((a, b) => b.mins - a.mins).map(x => x.row);
    const keep = new Set(pl.map(x => x[0]));
    for (const k of Object.keys(log)) if (!keep.has(k)) delete log[k];

    const vs = [];
    for (let gi = n - 1; gi >= Math.max(0, n - 10); gi--) for (const l of opp[gi]) vs.push([gi, l[0], l[1], l[2], l[3], l[4], l[5], l[6], l[7]]);

    // today's game on the mock board, with odds that mirror on both teams' tables
    const today = SCHEDULE.find(x => x.sport === 'NCAAB' && (x.away === t.ab || x.home === t.ab));
    let next = null, odds = null;
    if (today) {
      const home = today.home === t.ab, o = byAb(home ? today.away : today.home), h = hash('cbodds' + today.game);
      const spreadHome = -(1.5 + (h % 12) / 2) * (h % 5 === 0 ? -1 : 1), mine = home ? spreadHome : -spreadHome, fav = mine < 0;
      next = [`mock${today.away}${today.home}`.toLowerCase(), today.t.replace(/\.\d+Z$/, 'Z'), home ? 'h' : 'a', keyOf(o), o.ab];
      odds = { by: 'DraftKings', spread: mine, spo: [-110, -110], total: 140.5 + (h % 20), tot: [-112, -108], ml: fav ? [-(150 + h % 90), 130 + h % 70] : [130 + h % 70, -(150 + h % 90)] };
    }
    const table = { k: key, id, ab: t.ab, n: t.name, sn: shortTeam(t), conf, color, rec, tg: n + 14, g, next, odds, def, dvp, pl, log, vs };
    built.set(t.ab, table);
    return table;
  }

  function index() {
    const teams = {}, alias = {};
    let asof = '';
    for (const t of TEAMS) {
      const tb = teamTable(t), [conf, , id] = INFO[t.ab] || ['', '', ''];
      teams[tb.k] = [t.ab, t.name, tb.sn, conf, id, tb.def.map(x => x[1]), tb.dvp.G.map(x => x[1]), tb.dvp.F.map(x => x[1]), tb.dvp.C.map(x => x[1])];
      for (const a of [tb.k, norm(tb.sn)]) alias[a] = tb.k;
      const last = tb.g.length ? tb.g[tb.g.length - 1][1] : '';
      if (last > asof) asof = last;
    }
    return { asof, season, n: N, st: ST, npos: NPOS, teams, alias };
  }

  // "cbx" -> the index; "cbt<team key>" -> that team's table; anything else -> undefined (not a college key)
  return function college(sportParam) {
    const k = norm(sportParam);
    if (k === 'cbx') { built.clear(); return index(); }
    if (!k.startsWith('cbt')) return undefined;
    const t = TEAMS.find(x => keyOf(x) === k.slice(3));
    if (!t) return null;
    built.delete(t.ab);                                // /__short can change between requests
    return teamTable(t);
  };
}

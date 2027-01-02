// A made-up but self-consistent game page for any bar of a mock player's card: GET /api/game (see server.mjs).
// It answers in the same shape as the site's real game tables. The numbers of the players who are on the mock
// board come from their mock game logs, so the bar that was tapped and the page that opens agree.

export function makeGameApi({ PLAYERS, LEAGUE, rng, hash, clamp, metaDay, makeNameOnce, norm }) {
  const PER = { NHL: [20, 20, 20], NBA: [12, 12, 12, 12], NFL: [15, 15, 15, 15] };
  const OT_LEN = { NHL: 5, NBA: 5, NFL: 10 };
  const pid = name => 'm' + (hash('pid' + name) % 100000000);
  const short = name => { const p = name.split(' '); return p[0][0] + '. ' + p.slice(1).join(' '); };
  const int = (r, lo, hi) => lo + Math.floor(r() * (hi - lo + 1));
  const sum = a => a.reduce((p, c) => p + c, 0);
  const clock = min => { const s = Math.round(min * 60); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };
  const cache = new Map();          // game id -> { game, mins }
  const where = new Map();          // game id -> [sport, team, meta]
  // One id for one game of a club: its day, the opponent and the side. (With the day alone, a club's made-up "past game" and a
  // player's logged game on the same date shared one page, whichever was asked for first: after 6 PM Central, when the two
  // lists fall on the same dates, a Game Log row could open a game the player was not in.)
  const gameId = (sport, teamAb, meta) => { const p = String(meta).split('|'); return (sport + teamAb + metaDay(meta).replace(/-/g, '') + (p[1] === '@' ? 'at' : 'vs') + (p[2] || '')).toLowerCase().replace(/[^a-z0-9]/g, ''); };

  // ---- running totals: flat pairs [minute, total after that minute] ----
  const minutes = (r, n, mins) => Array.from({ length: n }, () => int(r, 1, mins)).sort((a, b) => a - b);
  const steps = (mins, amounts) => {            // one amount per minute in `mins`; equal minutes are merged
    const out = []; let t = 0;
    mins.forEach((m, i) => { t += amounts ? amounts[i] : 1; if (out.length && out[out.length - 2] === m) out[out.length - 1] = t; else out.push(m, t); });
    return out;
  };
  const highest = (mins, amounts) => {          // running maximum (longest rush, longest catch)
    const out = []; let top = 0;
    mins.forEach((m, i) => { if (amounts[i] > top) { top = amounts[i]; if (out.length && out[out.length - 2] === m) out[out.length - 1] = top; else out.push(m, top); } });
    return out;
  };
  const split = (r, total, k) => {              // k plays that add up to `total` yards
    if (k <= 0) return [];
    const w = Array.from({ length: k }, () => 0.3 + r()), s = sum(w);
    const parts = w.map(x => Math.round(total * x / s)); parts[0] += total - sum(parts);
    return parts;
  };
  const expand = (ser, len) => { const out = new Array(len + 1).fill(0); let v = 0, j = 0; for (let m = 0; m <= len; m++) { while (j < ser.length && ser[j] <= m) { v = ser[j + 1]; j += 2; } out[m] = v; } return out; };

  // ---- one team's lines ----
  function filler(sport, team, i) { return makeNameOnce(`gm${sport}${team.ab}${i}`); }

  function nhlTeam(team, known, meta, r) {
    const rows = [], want = ['C', 'LW', 'RW', 'D', 'C', 'LW', 'RW', 'D', 'C', 'LW', 'RW', 'D', 'C', 'LW', 'RW', 'D', 'D', 'D'];
    let goalie = null;
    for (const q of known) {
      const e = meta ? q.log.find(x => x.meta === meta) : null;
      if (meta && !e) continue;                                  // he missed this game
      if (q.pos === 'G') { goalie = { name: q.name, sv: e ? e.vals.goalie_saves : int(r, 20, 36) }; continue; }
      const p = e ? e.vals.points : (r() < 0.45 ? (r() < 0.25 ? 2 : 1) : 0), a = e ? Math.min(e.vals.assists, p) : (p ? int(r, 0, Math.min(p, 2)) : 0);
      rows.push({ name: q.name, pos: q.pos, g: p - a, a, sog: Math.max(e ? e.vals.shots_onGoal : int(r, 0, 4), p - a), toi: clamp(8 + (e ? e.min : int(r, 14, 40)) * 0.36, 8, 27),
        logHit: e ? e.vals.hits : undefined, logBlk: e ? e.vals.blocks : undefined, logPim: e ? e.vals.penaltyMinutes : undefined });   // his game log's hits, blocks and penalty minutes for this game, so the box score and the Game Log agree
    }
    for (let i = 0; rows.length < 18; i++) {
      const pos = want[rows.length], p = r() < 0.3 ? (r() < 0.2 ? 2 : 1) : 0, a = p ? int(r, 0, p) : 0;
      rows.push({ name: filler('NHL', team, i), pos, g: p - a, a, sog: p - a + int(r, 0, 3), toi: pos === 'D' ? 14 + r() * 10 : 9 + r() * 11 });
    }
    if (!goalie) goalie = { name: filler('NHL', team, 'g'), sv: int(r, 20, 36) };
    // every goal has at most two assists: add goals where the assists would not fit
    while (sum(rows.map(x => x.a)) > 2 * sum(rows.map(x => x.g))) { const x = rows[int(r, 4, rows.length - 1)]; x.g++; x.sog = Math.max(x.sog, x.g); }
    for (const x of rows) {
      x.p = x.g + x.a; x.toi = Math.round(x.toi * 60) / 60;
      x.ppp = x.p && r() < 0.35 ? int(r, 1, Math.min(x.p, 2)) : 0; x.blk = (v => x.logBlk ?? v)(int(r, 0, x.pos === 'D' ? 3 : 1)); x.hit = (v => x.logHit ?? v)(int(r, 0, 4)); x.pim = (v => x.logPim ?? v)(r() < 0.12 ? 2 : 0);
    }
    return { rows, goalie, score: sum(rows.map(x => x.g)) };
  }

  function nbaTeam(team, known, meta, r) {
    const rows = [];
    const shoot = x => {                                         // made shots that add up to his points
      x.tpm = Math.min(x.tpm, Math.floor(x.pts / 3));
      let rest = x.pts - 3 * x.tpm, ft = Math.min(rest, int(r, 0, 7)); if ((rest - ft) % 2) ft += ft < rest ? 1 : -1;
      x.ftm = ft; x.fg2 = (rest - ft) / 2; x.fgm = x.fg2 + x.tpm;
      const miss3 = int(r, 0, 4); x.tpa = x.tpm + miss3; x.fga = x.fgm + miss3 + int(r, 0, 6); x.fta = x.ftm + int(r, 0, 2);
    };
    for (const q of known) {
      const e = meta ? q.log.find(x => x.meta === meta) : null;
      if (meta && !e) continue;
      const v = e ? e.vals : null, b = q.base, pick = k => v ? (v[k] ?? 0) : Math.max(0, Math.round(b[k][0] * (0.5 + r())));
      rows.push({ name: q.name, pos: q.pos, min: e ? e.min : int(r, 14, 36), pts: pick('points'), reb: pick('rebounds'), ast: pick('assists'), tpm: pick('threePointersMade'), stl: pick('steals'), blk: pick('blocks') });
    }
    const POS = ['PG', 'SG', 'SF', 'PF', 'C'];
    for (let i = 0; rows.length < 11; i++) {
      const first = rows.length < 5;                             // a team with nobody on the board still needs a starting five that scores
      rows.push({ name: filler('NBA', team, i), pos: POS[i % 5], min: first ? int(r, 26, 36) : int(r, 4, 22), pts: first ? int(r, 9, 27) : int(r, 0, 13), reb: int(r, 0, first ? 10 : 6), ast: int(r, 0, first ? 8 : 4), tpm: int(r, 0, first ? 4 : 2), stl: int(r, 0, 2), blk: int(r, 0, 1) });
    }
    for (const x of rows) { shoot(x); x.to = int(r, 0, 4); x.pf = int(r, 0, 5); }
    rows.sort((a, b) => b.min - a.min);
    return { rows, score: sum(rows.map(x => x.pts)) };
  }

  function nflTeam(team, known, meta, r) {
    const P = {};                                                // by role
    const take = (pos, n) => known.filter(q => q.pos === pos).slice(0, n).map(q => ({ q, e: meta ? q.log.find(x => x.meta === meta) : null })).filter(x => !meta || x.e);
    const val = (x, k, fb) => x && x.e ? (x.e.vals[k] ?? fb()) : fb();
    const qbK = take('QB', 1)[0], rbK = take('RB', 1)[0], wrK = take('WR', 2), teK = take('TE', 1)[0], kK = take('K', 1)[0];
    const qb = { name: qbK ? qbK.q.name : filler('NFL', team, 'qb'), pos: 'QB', pass_yds: val(qbK, 'passing_yards', () => int(r, 160, 310)), pass_td: val(qbK, 'passing_touchdowns', () => int(r, 0, 3)), rush_yds: val(qbK, 'rushing_yards', () => int(r, 0, 28)) };
    qb.pass_cmp = clamp(Math.round(qb.pass_yds / 11.2), 6, 36); qb.pass_att = Math.round(qb.pass_cmp / (0.58 + r() * 0.14)); qb.pass_int = r() < 0.35 ? 1 : 0;
    qb.rush_att = qb.rush_yds ? Math.max(1, Math.round(qb.rush_yds / 5)) : int(r, 0, 2); qb.rush_td = qb.rush_att > 0 && r() < 0.12 ? 1 : 0;
    const back = (x, name) => { const o = { name, pos: 'RB', rush_yds: val(x, 'rushing_yards', () => int(r, 8, 70)), rec_yds: val(x, 'receiving_yards', () => int(r, 0, 30)), rec: val(x, 'receiving_receptions', () => int(r, 0, 4)) };
      o.rush_att = Math.max(o.rush_yds ? 1 : 0, Math.round(o.rush_yds / 4.3) + int(r, 0, 2)); o.rush_td = o.rush_att > 0 && r() < 0.4 ? 1 : 0; if (!o.rec) o.rec_yds = 0; else o.rec_yds = Math.max(o.rec_yds, 1); return o; };
    const catcher = (x, name, pos) => { const o = { name, pos, rec_yds: val(x, 'receiving_yards', () => int(r, 8, 80)), rec: val(x, 'receiving_receptions', () => int(r, 1, 6)) };
      if (!o.rec) o.rec_yds = 0; else o.rec_yds = Math.max(o.rec_yds, 1); return o; };
    const backs = [back(rbK, rbK ? rbK.q.name : filler('NFL', team, 'rb1')), back(null, filler('NFL', team, 'rb2'))];
    backs[1].rush_yds = int(r, 0, 30); backs[1].rush_att = Math.round(backs[1].rush_yds / 4) + 1; backs[1].rush_td = 0;
    const ends = [0, 1].map(i => catcher(wrK[i], wrK[i] ? wrK[i].q.name : filler('NFL', team, 'wr' + i), 'WR'))
      .concat([catcher(null, filler('NFL', team, 'wr2'), 'WR'), catcher(teK, teK ? teK.q.name : filler('NFL', team, 'te0'), 'TE')]);
    const recv = [...ends, ...backs];
    let tds = qb.pass_td; for (const x of recv) x.rec_td = 0;
    while (tds-- > 0) { const c = recv.filter(x => x.rec > x.rec_td); if (!c.length) break; c[int(r, 0, c.length - 1)].rec_td++; }
    for (const x of recv) { x.tgt = x.rec + int(r, 0, 3); }
    const defs = ['LB', 'LB', 'CB', 'CB', 'SAF', 'SAF', 'DE', 'DE', 'DT', 'DT', 'LB'].map((pos, i) => ({ name: filler('NFL', team, 'd' + i), pos, tck: int(r, 0, 8), ast: int(r, 0, 4), sck: r() < 0.15 ? 1 : 0, int: r() < 0.06 ? 1 : 0, pd: r() < 0.2 ? 1 : 0 }))
      .sort((a, b) => b.tck + b.ast - a.tck - a.ast);
    const touch = qb.pass_td + qb.rush_td + sum(backs.map(x => x.rush_td));
    const kp = val(kK, 'kicking_totalPoints', () => int(r, 3, 12)), xp = Math.min(touch, kp), fg = Math.floor((kp - xp) / 3);
    const k = { name: kK ? kK.q.name : filler('NFL', team, 'k'), pos: 'K', fg, fga: fg + (r() < 0.3 ? 1 : 0), lg: fg ? int(r, 24, 54) : 0, xp, xpa: touch, kpts: 3 * fg + xp };
    return { qb, backs, ends, recv, defs, k, score: 6 * touch + xp + 3 * fg };
  }

  // ---- one game ----
  function build(sport, teamAb, meta) {
    const id = gameId(sport, teamAb, meta);
    if (cache.has(id)) return cache.get(id);
    where.set(id, [sport, teamAb, meta]);
    const r = rng('game' + id), [, av, oppKey] = meta.split('|');
    const T = LEAGUE[sport].find(t => t.ab === teamAb), O = LEAGUE[sport].find(t => t.key === oppKey) || { ab: oppKey, key: oppKey, name: oppKey };
    const mk = sport === 'NHL' ? nhlTeam : sport === 'NBA' ? nbaTeam : nflTeam;
    const mine = mk(T, PLAYERS.filter(q => q.sport === sport && q.team === T.ab), meta, r);
    const theirs = mk(O, PLAYERS.filter(q => q.sport === sport && q.team === O.ab), null, r);
    let end = 'REG';
    if (mine.score === theirs.score) {                           // no ties: the opponent wins it late
      end = sport === 'NHL' && r() < 0.4 ? 'SO' : 'OT';
      const w = theirs;                                          // the opponent's numbers are all made up, so no logged stat moves
      if (sport === 'NHL') { if (end === 'OT') { const x = w.rows[int(r, 0, 5)]; x.g++; x.p++; x.sog++; } w.score++; }
      else if (sport === 'NBA') { const x = w.rows[0]; x.pts += 2; x.fg2++; x.fgm++; x.fga++; w.score += 2; }
      else { w.k.fg++; w.k.fga++; w.k.kpts += 3; w.k.lg = Math.max(w.k.lg, 33); w.score += 3; }
    }
    const per = PER[sport].slice(); if (end === 'OT') per.push(OT_LEN[sport]);
    const mins = sum(per), reg = sum(PER[sport]);
    if (sport === 'NHL') { mine.goalie.ga = theirs.score - (end === 'SO' && theirs.score > mine.score ? 1 : 0); theirs.goalie.ga = mine.score - (end === 'SO' && mine.score > theirs.score ? 1 : 0); }
    const home = av === 'vs', A = home ? theirs : mine, H = home ? mine : theirs, At = home ? O : T, Ht = home ? T : O;
    const pl = {}, box = [];
    for (const [side, tm] of [['a', A], ['h', H]]) box.push({ side, tables: tables(sport, tm, side, pl, r, mins, reg, id) });
    const d = metaDay(meta), hour = int(r, 17, 21);
    const game = { id, sport, d, t: new Date(Date.parse(d + 'T00:00:00Z') + (hour + 6) * 3600e3).toISOString().replace('.000Z', 'Z'),
      a: { ab: At.ab, n: At.name, s: A.score }, h: { ab: Ht.ab, n: Ht.name, s: H.score }, end, mins, per, box, pl };
    const out = { game, reg };
    cache.set(id, out);
    return out;
  }

  const last = name => name.split(' ').slice(1).join(' ');
  const words = ['no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven'];
  const num = n => words[n] ?? String(n);

  function tables(sport, tm, side, pl, r0, mins, reg, id) {
    const row = (x, cells) => [pid(x.name), short(x.name), x.name, x.pos, ...cells.map(String)];
    const rp = name => rng('ser' + id + name);
    if (sport === 'NHL') {
      const sk = tm.rows.slice().sort((a, b) => b.p - a.p || b.sog - a.sog || b.toi - a.toi);
      for (const x of tm.rows) {
        const r = rp(x.name), sogM = minutes(r, x.sog, mins), gM = sogM.slice().sort(() => r() - 0.5).slice(0, x.g).sort((a, b) => a - b), aM = minutes(r, x.a, mins);
        const pM = [...gM, ...aM].sort((a, b) => a - b), per = [];
        let left = x.toi; for (let m = 1; m <= mins; m++) { const share = m === mins ? left : Math.min(left, Math.max(0, (x.toi / mins) * (0.2 + 1.6 * r()))); left -= share; per.push(share); }
        const toi = []; let t = 0; per.forEach((s, i) => { t += s; toi.push(i + 1, Math.round(t * 100) / 100); });
        const head = x.g >= 3 ? `${last(x.name)} scored a hat trick.` : x.g === 2 ? `${last(x.name)} scored twice.` : x.g === 1 && x.a ? `${last(x.name)} had a goal and ${num(x.a)} assist${x.a > 1 ? 's' : ''}.`
          : x.g === 1 ? `${last(x.name)} scored once.` : x.a ? `${last(x.name)} had ${num(x.a)} assist${x.a > 1 ? 's' : ''}${x.ppp ? `, ${num(Math.min(x.ppp, x.a))} on the power play` : ''}.`
          : x.sog ? `${last(x.name)} put ${num(x.sog)} shot${x.sog > 1 ? 's' : ''} on goal without a point.` : `${last(x.name)} was held without a shot on goal.`;
        pl[pid(x.name)] = { side, pos: x.pos, st: { sog: x.sog, g: x.g, a: x.a, p: x.p, toi: Math.round(x.toi * 100) / 100, ppp: x.ppp, blk: x.blk, hit: x.hit, pim: x.pim },
          ser: { sog: steps(sogM), g: steps(gM), a: steps(aM), p: steps(pM), toi }, head, line: `${x.g} G, ${x.a} A, ${x.sog} SOG, ${clock(x.toi)} TOI` };
      }
      const g = tm.goalie, sa = g.sv + g.ga, r = rp(g.name), saM = minutes(r, sa, reg), gaM = saM.slice().sort(() => r() - 0.5).slice(0, g.ga).sort((a, b) => a - b), svM = saM.slice(); gaM.forEach(m => svM.splice(svM.indexOf(m), 1));
      const pct = sa ? (g.sv / sa).toFixed(3).replace(/^0/, '') : '–';
      pl[pid(g.name)] = { side, pos: 'G', st: { sv: g.sv, ga: g.ga, sa, toi: mins }, ser: { sv: steps(svM), ga: steps(gaM) },
        head: g.ga === 0 ? `${last(g.name)} stopped all ${sa} shots.` : `${last(g.name)} made ${g.sv} saves.`, line: `${g.sv} saves on ${sa} shots, ${pct}` };
      return [{ t: 'Skaters', cols: ['TOI', 'G', 'A', 'PTS', 'SOG', 'HIT', 'BLK', 'PIM'], rows: sk.map(x => row(x, [clock(x.toi), x.g, x.a, x.p, x.sog, x.hit, x.blk, x.pim])) },
        { t: 'Goalies', cols: ['TOI', 'SA', 'SV', 'GA', 'SV%'], rows: [[pid(g.name), short(g.name), g.name, 'G', clock(mins), String(sa), String(g.sv), String(g.ga), pct]] }];
    }
    if (sport === 'NBA') {
      for (const x of tm.rows) {
        const r = rp(x.name), shots = [...Array(x.tpm).fill(3), ...Array(x.fg2).fill(2), ...Array(x.ftm).fill(1)].sort(() => r() - 0.5), sm = minutes(r, shots.length, mins);
        const three = []; shots.forEach((v, i) => { if (v === 3) three.push(sm[i]); });
        const big = [x.pts >= 10, x.reb >= 10, x.ast >= 10].filter(Boolean).length;
        const head = big === 3 ? `${last(x.name)} had a triple-double.` : big === 2 ? `${last(x.name)} had a double-double.` : x.pts >= 30 ? `${last(x.name)} scored ${x.pts}.`
          : x.pts ? `${last(x.name)} scored ${x.pts} on ${x.fgm} of ${x.fga} shooting.` : `${last(x.name)} did not score.`;
        pl[pid(x.name)] = { side, pos: x.pos, st: { pts: x.pts, reb: x.reb, ast: x.ast, tpm: x.tpm, stl: x.stl, blk: x.blk, to: x.to, min: x.min },
          ser: { pts: steps(sm, shots), reb: steps(minutes(r, x.reb, mins)), ast: steps(minutes(r, x.ast, mins)), tpm: steps(three), stl: steps(minutes(r, x.stl, mins)), blk: steps(minutes(r, x.blk, mins)), to: steps(minutes(r, x.to, mins)) },
          head, line: `${x.pts} pts, ${x.reb} reb, ${x.ast} ast, ${x.stl} stl, ${x.blk} blk · ${x.fgm}/${x.fga} FG` };
      }
      const cols = ['MIN', 'PTS', 'FG', '3PT', 'FT', 'REB', 'AST', 'STL', 'BLK', 'TO', 'PF'];
      const cells = x => row(x, [x.min, x.pts, `${x.fgm}-${x.fga}`, `${x.tpm}-${x.tpa}`, `${x.ftm}-${x.fta}`, x.reb, x.ast, x.stl, x.blk, x.to, x.pf]);
      return [{ t: 'Starters', cols, rows: tm.rows.slice(0, 5).map(cells) }, { t: 'Bench', cols, rows: tm.rows.slice(5).map(cells), fold: true }];
    }
    // NFL
    const { qb, backs, ends, recv, defs, k } = tm, rate = q => { const c = v => clamp(v, 0, 2.375), a = c((q.pass_cmp / q.pass_att - 0.3) * 5), b = c((q.pass_yds / q.pass_att - 3) * 0.25), t = c(q.pass_td / q.pass_att * 20), i = c(2.375 - q.pass_int / q.pass_att * 25); return ((a + b + t + i) / 6 * 100).toFixed(1); };
    const carry = x => { const r = rp(x.name + 'r'), m = minutes(r, x.rush_att, mins), y = split(r, x.rush_yds, x.rush_att); x.rush_lng = y.length ? Math.max(...y) : 0; const tdM = m.slice(-x.rush_td || m.length); return { rush_yds: steps(m, y), rush_att: steps(m), rush_lng: highest(m, y), tdM: x.rush_td ? tdM : [] }; };
    const catches = x => { const r = rp(x.name + 'c'), m = minutes(r, x.rec, mins), y = split(r, x.rec_yds, x.rec); x.rec_lng = y.length ? Math.max(...y) : 0; return { rec_yds: steps(m, y), rec: steps(m), rec_lng: highest(m, y), tdM: m.slice(0, x.rec_td), m, y }; };
    const allCatch = [];
    for (const x of recv) {
      const c = catches(x), rsh = x.rush_att != null ? carry(x) : null, tdM = [...c.tdM, ...(rsh ? rsh.tdM : [])].sort((a, b) => a - b), td = tdM.length;
      c.m.forEach((m, i) => allCatch.push([m, c.y[i]]));
      const st = { rec_yds: x.rec_yds, rec: x.rec, rec_lng: x.rec_lng, tgt: x.tgt, td }, ser = { rec_yds: c.rec_yds, rec: c.rec, rec_lng: c.rec_lng, td: steps(tdM) };
      if (rsh) { Object.assign(st, { rush_yds: x.rush_yds, rush_att: x.rush_att, rush_lng: x.rush_lng }); Object.assign(ser, { rush_yds: rsh.rush_yds, rush_att: rsh.rush_att, rush_lng: rsh.rush_lng }); }
      const head = td >= 2 ? `${last(x.name)} scored ${num(td)} touchdowns.` : td === 1 ? `${last(x.name)} scored a touchdown.` : rsh ? `${last(x.name)} ran ${x.rush_att} times for ${x.rush_yds} yards.` : `${last(x.name)} caught ${x.rec} of ${x.tgt} targets for ${x.rec_yds} yards.`;
      const line = rsh ? `${x.rush_att} car, ${x.rush_yds} yds, ${x.rush_td} TD; ${x.rec} rec, ${x.rec_yds} yds` : `${x.rec} rec, ${x.rec_yds} yds, ${x.rec_td} TD (${x.tgt} targets)`;
      pl[pid(x.name)] = { side, pos: x.pos, st, ser, head, line };
    }
    allCatch.sort((a, b) => a[0] - b[0]);
    const qr = carry(qb), r = rp(qb.name + 'p'), attM = minutes(r, qb.pass_att, mins), cmpM = attM.slice().sort(() => r() - 0.5).slice(0, qb.pass_cmp).sort((a, b) => a - b), py = split(r, qb.pass_yds, qb.pass_cmp);
    qb.pass_lng = py.length ? Math.max(...py) : 0; qb.td = qb.rush_td;
    pl[pid(qb.name)] = { side, pos: 'QB', st: { pass_yds: qb.pass_yds, pass_att: qb.pass_att, pass_cmp: qb.pass_cmp, pass_td: qb.pass_td, pass_int: qb.pass_int, pass_lng: qb.pass_lng, rush_yds: qb.rush_yds, rush_att: qb.rush_att, rush_lng: qb.rush_lng, td: qb.rush_td },
      ser: { pass_yds: steps(cmpM, py), pass_att: steps(attM), pass_cmp: steps(cmpM), pass_td: steps(cmpM.slice(0, qb.pass_td)), pass_int: steps(minutes(r, qb.pass_int, mins)), pass_lng: highest(cmpM, py), rush_yds: qr.rush_yds, rush_att: qr.rush_att, rush_lng: qr.rush_lng, td: steps(qr.tdM) },
      head: qb.pass_td >= 3 ? `${last(qb.name)} threw ${num(qb.pass_td)} touchdown passes.` : `${last(qb.name)} completed ${qb.pass_cmp} of ${qb.pass_att} passes for ${qb.pass_yds} yards.`,
      line: `${qb.pass_cmp}/${qb.pass_att}, ${qb.pass_yds} yds, ${qb.pass_td} TD, ${qb.pass_int} INT; ${qb.rush_att} car, ${qb.rush_yds} yds` };
    for (const x of defs) pl[pid(x.name)] = { side, pos: x.pos, st: { tck: x.tck, ast: x.ast, sck: x.sck }, ser: {}, head: `${last(x.name)} made ${x.tck + x.ast} tackles.`, line: `${x.tck} solo, ${x.ast} assisted, ${x.sck} sacks` };
    pl[pid(k.name)] = { side, pos: 'K', st: { fg: k.fg, xp: k.xp, kpts: k.kpts }, ser: {}, head: `${last(k.name)} made ${k.fg} of ${k.fga} field goals.`, line: `${k.fg}/${k.fga} FG, ${k.xp}/${k.xpa} XP, ${k.kpts} pts` };
    const rushers = [...backs, qb].filter(x => x.rush_att > 0).sort((a, b) => b.rush_yds - a.rush_yds), catchers = recv.filter(x => x.tgt > 0).sort((a, b) => b.rec_yds - a.rec_yds);
    return [
      { t: 'Passing', cols: ['C', 'ATT', 'YDS', 'TD', 'INT', 'RTG'], rows: [row(qb, [qb.pass_cmp, qb.pass_att, qb.pass_yds, qb.pass_td, qb.pass_int, rate(qb)])] },
      { t: 'Rushing', cols: ['ATT', 'YDS', 'AVG', 'TD', 'LG'], rows: rushers.map(x => row(x, [x.rush_att, x.rush_yds, (x.rush_yds / x.rush_att).toFixed(1), x.rush_td, x.rush_lng])) },
      { t: 'Receiving', cols: ['REC', 'TGT', 'YDS', 'TD', 'LG'], rows: catchers.map(x => row(x, [x.rec, x.tgt, x.rec_yds, x.rec_td, x.rec ? x.rec_lng : '–'])) },
      { t: 'Defense', cols: ['TCK', 'AST', 'SCK', 'INT', 'PD'], rows: defs.map(x => row(x, [x.tck, x.ast, x.sck, x.int, x.pd])) },
      { t: 'Kicking', cols: ['FG', 'LG', 'XP', 'PTS'], rows: [row(k, [`${k.fg}-${k.fga}`, k.lg || '–', `${k.xp}-${k.xpa}`, k.kpts])] },
    ];
  }

  // ---- the player's own table: his games, his averages and his season-average pace ----
  const tableOf = new Map();
  function playerTable(p) {
    if (tableOf.has(p.name)) return tableOf.get(p.name);
    const id = pid(p.name), reg = sum(PER[p.sport]), tot = {}, n = {}, list = [];
    for (const e of p.log.slice().reverse()) {                   // oldest first
      const { game } = build(p.sport, p.team, e.meta), me = game.pl[id];
      list.push([game.id, game.d, e.meta.split('|')[0], game.a.ab, game.h.ab, game.a.s, game.h.s, game.end]);
      if (!me) continue;
      for (const [k, ser] of Object.entries(me.ser)) {
        const full = expand(ser, game.mins), a = tot[k] || (tot[k] = new Array(reg + 1).fill(0)); n[k] = (n[k] || 0) + 1;
        for (let m = 0; m <= reg; m++) a[m] += m === reg ? full[game.mins] : full[m];   // overtime counts at the last regulation minute
      }
    }
    const pace = {}, avg = {};
    for (const k of Object.keys(tot)) { pace[k] = tot[k].map(v => Math.round(v / p.log.length * 100) / 100); avg[k] = Math.round(pace[k][reg] * 10) / 10; }
    const out = { id, n: p.name, t: p.team, pos: p.pos, avg, pace, gp: p.log.length, g: list };
    tableOf.set(p.name, out);
    return out;
  }

  // ---- GET /api/game ----
  // gameApi.forMeta(sport, teamAb, meta): the game of that club on that day, built and findable by its id (gamelinks.mjs)
  const gameApi = function (q) {
    const sport = q.get('sport');
    if (!PER[sport]) return { player: null, gid: null, game: null };
    if (q.get('id')) { const k = where.get(q.get('id')); return { game: k ? build(...k).game : null }; }
    const p = PLAYERS.find(x => x.name === q.get('player') && x.sport === sport);
    if (!p) return { player: null, gid: null, game: null };
    const player = playerTable(p), date = q.get('date') || '', opp = norm(q.get('opp')), n = Number(q.get('n')) || 0;
    const hits = q.get('w') === 'prev' ? [] : p.log.filter(e => e.meta.split('|')[0] === date && (!opp || norm(e.opp) === opp));   // newest first
    const e = hits[Math.min(n, hits.length - 1)];
    if (!e) return { player, gid: null, game: null };
    const { game } = build(sport, p.team, e.meta);
    return { player, gid: game.id, game };
  };
  gameApi.forMeta = (sport, teamAb, meta) => build(sport, teamAb, meta).game;
  return gameApi;
}

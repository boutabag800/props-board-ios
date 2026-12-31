// A made-up leaderboard for the mock server: starring with a typed price, slips, locks, the day, week and
// all-time boards, the weekly finale guess, a person's card with milestones, and search across every sport
// (props-board-site/tests/leaderboard_contract.md, sections 1 to 7, 9 and 10: Follow and Copy). Everything here is made up: a dozen
// people, three weeks of results, all computed from entries by the contract's rules, never typed as totals.
// The mock has its own clock (`/__clock`), and every "now" below reads the one function `now()`.

export function makeLeaderboard({ SEED, send, readBody, ROWS, wkey, D, PORT }) {
  const HOUR = 3600e3;

  // ---------- the clock, days and weeks (Central = UTC minus 6 hours; weeks run Tuesday to Monday) ----------
  let clockH = 0;
  const now = () => Date.now() + clockH * HOUR;
  const dayOf = ms => (Number.isFinite(ms) ? new Date(ms - 6 * HOUR).toISOString().slice(0, 10) : null);
  const today = () => dayOf(now());
  const addDays = (d, n) => new Date(Date.parse(d + 'T00:00:00Z') + n * 86400e3).toISOString().slice(0, 10);
  const weekOf = d => addDays(d, -((new Date(d + 'T00:00:00Z').getUTCDay() + 5) % 7));    // the Tuesday on or before
  const dayStart = d => Date.parse(d + 'T00:00:00Z') + 6 * HOUR;                            // Central midnight, in ms
  const okDay = d => typeof d === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(d) && !isNaN(Date.parse(d + 'T00:00:00Z'));
  const MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const shortDay = d => MON[Number(d.slice(5, 7)) - 1] + ' ' + Number(d.slice(8, 10));
  const r2 = x => Math.round((Number(x) || 0) * 100 + (x < 0 ? -1e-9 : 1e-9)) / 100;
  const iso = ms => new Date(ms).toISOString();
  const five = ms => Math.round(ms / 300e3) * 300e3;                                         // made-up game times sit on 5-minute marks
  const originOf = req => `http://${req.headers.host || 'localhost:' + PORT}`;
  const abs = (o, p) => (p && p.startsWith('/') ? o + p : p ?? null);

  // ---------- prices ----------
  const BOOKS = { draftkings: 'DK', fanduel: 'FD', betmgm: 'MGM', caesars: 'CZR', espnbet: 'ESPN' };
  const amPay = a => (a > 0 ? a / 100 : 100 / -a);
  // what a person typed: cents (5 to 95) or American odds (100 to 2000 either way). null = nothing typed, false = unreadable.
  // Pay is kept to two decimals, so every unit on a board is a two-decimal number and the boards add up exactly.
  function parsePrice(x) {
    if (x == null || x === '') return null;
    const s = String(x).trim().replace(/\u2212/g, '-').toLowerCase();
    let m = /^([+-])\s*(\d+(?:\.\d+)?)$/.exec(s);
    if (m) { const a = Number(m[2]); if (!(a >= 100 && a <= 2000)) return false; return m[1] === '+' ? { pay: r2(a / 100), txt: '+' + a } : { pay: r2(100 / a), txt: '-' + a }; }
    m = /^(\d*\.?\d+)\s*(c|¢|cents?)?$/.exec(s);
    if (!m) return false;
    let n = Number(m[1]);
    if (!Number.isFinite(n)) return false;
    if (!m[2] && n >= 100) return n <= 2000 ? { pay: r2(n / 100), txt: '+' + n } : false;   // a bare 150 reads as +150
    if (!m[2] && n > 0 && n < 1) n = n * 100;                                                 // 0.35 of a dollar
    n = Math.round(n * 10) / 10;
    if (!(n >= 5 && n <= 95)) return false;
    return { pay: r2((100 - n) / n), txt: n + '¢' };
  }
  // the board's best price for one side, from a row's "book|over/under,book|over/under" text
  function bestPrice(books, side) {
    let best = null;
    for (const b of String(books || '').split(',')) {
      const [bk, odds] = b.split('|'); if (!odds) continue;
      const parts = odds.split('/'), a = parseInt(side === 'under' ? parts[1] : parts[0], 10);
      if (!Number.isFinite(a) || Math.abs(a) < 100) continue;
      const pay = r2(amPay(a));
      if (!best || pay > best.pay) best = { pay, txt: (BOOKS[bk] || bk.toUpperCase().slice(0, 5)) + ' ' + (a > 0 ? '+' : '') + a };
    }
    return best;
  }
  const textPay = t => { const m = /([+-]\d+)\s*$/.exec(t || ''); return m ? r2(amPay(Number(m[1]))) : null; };

  const ROW_BY_KEY = new Map(); for (const r of ROWS) { const k = wkey(r); if (!ROW_BY_KEY.has(k)) ROW_BY_KEY.set(k, r); }
  const MAIN = ROWS.filter(r => r.is_main);
  const hasUnder = r => r.books.split(',').some(b => (b.split('|')[1] || '').includes('/'));

  // ---------- state ----------
  const DEFAULT_MULTS = { 2: 3, 3: 5, 4: 10, 5: 20, 6: 37.5 };
  let MULTS = { ...DEFAULT_MULTS };
  const entries = [];                     // everything on a board: single picks (also the legs of a slip, marked slipId) and slips
  const picks = new Map();                // user -> Map(key -> pick record); counted picks are also in entries
  const slips = new Map();                // id -> slip entry
  const guesses = new Map();              // week -> Map(user -> guess)
  const pastFinales = new Map();          // week -> { game, game_time, sport, total }
  const FIN = { mode: 'open', t: null };  // the current week's finale: open | started | final | none (see /__lb)
  let emptyBoards = false;
  let seq = 0;

  const mulOf = e => (e.lk === 'd' ? 2 : e.lk === 'w' ? 3 : 1);
  const stateOf = e => {
    if (e.kind === 'pick') { const r = e.legs[0].result; return r === 'hit' ? 'hit' : r === 'miss' ? 'miss' : r === 'push' || r === 'dnp' ? 'void' : 'pending'; }
    const L = e.legs;
    if (L.some(l => l.result === 'miss')) return 'miss';
    if (L.some(l => l.result === 'pending')) return 'pending';
    return L.filter(l => l.result === 'hit').length >= 2 ? 'hit' : 'void';
  };
  const payOf = e => (e.kind === 'pick' ? e.pay : (e.mults[e.legs.length] || 1) - 1);
  const unitOf = e => {                    // what one unit staked came to, before the lock: null while pending
    const s = stateOf(e);
    if (s === 'pending') return null;
    if (s === 'miss') return -1;
    if (s === 'void') return 0;
    return e.kind === 'pick' ? e.pay : (e.mults[e.legs.filter(l => l.result === 'hit').length] || 1) - 1;
  };
  const unitsOf = e => { const u = unitOf(e); return u == null ? null : r2(u * mulOf(e)); };
  const active = () => entries.filter(e => !e.slipId);

  function totals(list) {
    let net = 0, risked = 0, w = 0, l = 0, v = 0, pending = 0, best = 0, ups = 0;
    for (const e of list) {
      const u = unitOf(e), m = mulOf(e);
      if (u == null) { pending++; continue; }
      net += u * m;
      if (u > 0) { w++; best = Math.max(best, u * m); if (payOf(e) > 1) ups++; risked += m; }
      else if (u < 0) { l++; risked += m; }
      else v++;
    }
    return { net: r2(net), roi: risked ? Math.round((net / risked) * 100) : null, risked: r2(risked), w, l, v, pending, best: r2(best), ups };
  }

  // ---------- the people ----------
  // u is the account id. The Discord people (ids after "d") are the made-up Discord's own; when one of them signs in,
  // their account has the same id, so the board shows them as themselves.
  const FOLK = [
    { u: 'riley.b', name: 'Riley Brooks', handle: 'rileyb', av: 11, g: 'AB', side: 0, skill: 0.07 },
    { u: 'alex', name: 'Alex Rivera', handle: 'alexr', av: 10, g: 'AB', side: 1, skill: 0.07 },
    { u: 'd482910374655120975', name: 'Cass Whitfield', handle: 'casswhitfield', av: 4, g: 'CD', skill: 0.03 },
    { u: 'd482910374655120976', name: 'Dax Ferrow', handle: 'daxferrow', av: 5, g: 'CD', skill: 0.03 },
    { u: 'd482910374655120938', name: 'Rowan Pike', handle: 'rowanpike', av: 0, g: 'EF', skill: 0.05 },
    { u: 'd482910374655120977', name: 'Lio Brandt', handle: null, av: 6, g: 'EF', skill: 0.05 },
    { u: 'd482910374655120978', name: 'Ember Quill', handle: 'emberquill', av: 7, g: 'EM', only: 'pending' },
    { u: 'd482910374655120979', name: 'Nova Kessler', handle: 'novak', av: 8, g: 'NK', skill: -0.03 },
    { u: 'd482910374655120941', name: 'Sage Marlow', handle: 'sagemarlow', av: 1, g: 'SM', skill: 0.08 },
    { u: 'd482910374655120957', name: 'Indigo Thorne', handle: 'indigothorne', av: 2, g: 'IT', skill: 0.01 },
    { u: 'jules.o', name: 'Jules Okafor', handle: null, av: 3, g: 'JO', skill: -0.05 },
    { u: 'd482910374655120980', name: 'Wren Calloway', handle: 'wrencalloway', av: 9, g: 'WC', only: 'losses' },
    { u: SEED.username, name: null, handle: null, av: null, g: 'ME', skill: 0.01, me: true },
  ];
  function whoIs(u, o) {
    const a = D.userOf(u), f = FOLK.find(x => x.u === u);
    const linked = a && a.discordId;
    const name = (linked && a.name) || (f && f.name) || (a && (a.name || a.username)) || u;
    const handle = linked && a.handle ? '@' + a.handle : f && f.handle ? '@' + f.handle : null;
    const av = linked && a.avatar ? a.avatar : f && f.av != null ? `/__img/avatar-${f.av}.png` : a && a.avatar ? a.avatar : null;
    return { name, handle, avatar: abs(o, av), known: !!(a || f) };
  }

  // ---------- building entries ----------
  const mkLeg = (row, side, t, result = 'pending') => ({ game: row.game, player: row.player, stat: row.stat, line: row.line, game_time: iso(five(t)), side, sport: row.sport, team: row.team, result });
  function mkPick(u, leg, o = {}) {
    const start = Date.parse(leg.game_time);
    return { id: 'e' + (++seq), u, kind: 'pick', legs: [leg], key: wkey(leg), priceText: o.text ?? null, typed: !!o.typed, pay: o.pay ?? 0.91, counted: o.counted !== false, why: o.why ?? null,
      lk: o.lk ?? null, slipId: null, start, day: dayOf(start), live: !!o.live };
  }
  function mkSlip(u, legs, o = {}) {
    const times = legs.map(l => Date.parse(l.game_time)), id = o.id || 's' + (++seq);
    const e = { id, u, kind: 'slip', legs, mults: { ...(o.mults || MULTS) }, lk: o.lk ?? null, slipId: null, start: Math.min(...times), day: dayOf(Math.max(...times)), live: !!o.live, typed: false };
    e.priceText = (e.mults[legs.length] || 1) + 'x';
    return e;
  }
  const userPicks = u => { if (!picks.has(u)) picks.set(u, new Map()); return picks.get(u); };

  // ---------- made-up history ----------
  const mulberry = s => { let a = s >>> 0; return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; };
  const strHash = s => { let h = 2166136261; for (const c of String(s)) { h ^= c.charCodeAt(0); h = Math.imul(h, 16777619); } return h >>> 0; };
  const rngOf = k => mulberry(strHash('lb:' + k));
  const TYPED = ['35¢', '+150', '40¢', '-120', '+200', '25¢'].map(parsePrice);
  const T0 = today();                                          // the day the server started: history is made up around it
  const W0 = weekOf(T0), W1 = addDays(W0, -7), W2 = addDays(W0, -14), W3 = addDays(W0, -21);

  function histPick(R, u, f, t, o = {}) {
    const row = MAIN[Math.floor(R() * MAIN.length)], side = R() < 0.3 && hasUnder(row) ? 'under' : 'over';
    const b = bestPrice(row.books, side);
    let text = b ? b.txt : '-110', pay = b ? b.pay : 0.91, typed = false;
    if (R() < 0.12) { const ty = TYPED[Math.floor(R() * TYPED.length)]; text = ty.txt; pay = ty.pay; typed = true; }
    const x = R(), y = R(), pHit = Math.min(0.85, Math.max(0.12, 1 / (1 + pay) + (f.skill || 0)));
    const result = o.pending ? 'pending' : y < 0.03 ? 'push' : y < 0.045 ? 'dnp' : x < pHit ? 'hit' : 'miss';
    return mkPick(u, mkLeg(row, side, t, result), { text, pay, typed });
  }
  // one lock a day and one Lock Of The Week for this person, giving up whatever held it before
  const hold = (list, e, kind) => {
    const scope = x => (kind === 'd' ? x.day : weekOf(x.day));
    for (const x of list) if (x !== e && !x.slipId && x.lk === kind && scope(x) === scope(e)) x.lk = null;
    e.lk = kind;
  };
  const pendingStart = i => Math.max(Date.now() + 5 * 60e3, Math.min(Date.now() + (2 + i) * HOUR, dayStart(T0) + 24 * HOUR - 60e3));

  function history(f) {
    const u = f.u, R = rngOf(f.g), out = [], twinSkip = f.g === 'AB' ? W1 : null;
    const addSlip = (day, n, i) => {
      const legs = Array.from({ length: n }, (_, k) => histPick(R, u, f, dayStart(day) + (13 + i + k * 0.5 + R()) * HOUR).legs[0]);
      out.push(mkSlip(u, legs, { mults: DEFAULT_MULTS }));
    };
    for (let off = -21; off <= -1; off++) {
      const day = addDays(T0, off);
      if (twinSkip && weekOf(day) === twinSkip) continue;
      if (R() < 0.68) { const n = 1 + Math.floor(R() * 3); for (let i = 0; i < n; i++) out.push(histPick(R, u, f, dayStart(day) + (13 + i * 2 + R() * 1.5) * HOUR)); }
      if (R() < 0.12) addSlip(day, 2 + Math.floor(R() * 3), 3);
    }
    // today: some graded already, some still to play
    const n = Math.floor(R() * 3);
    for (let i = 0; i < n; i++) { const pend = R() < 0.4; out.push(histPick(R, u, f, pend ? pendingStart(i) : dayStart(T0) + (i + 1) * 60e3, { pending: pend })); }
    // locks: a daily lock on about half the days, a Lock Of The Week on most weeks
    const days = [...new Set(out.map(e => e.day))].sort();
    for (const d of days) if (R() < 0.5) { const c = out.filter(e => e.day === d); hold(out, c[Math.floor(R() * c.length)], 'd'); }
    for (const w of [...new Set(days.map(weekOf))].sort()) if (R() < 0.6) { const c = out.filter(e => weekOf(e.day) === w && !e.lk); if (c.length) hold(out, c[Math.floor(R() * c.length)], 'w'); }
    return out;
  }

  // hand-made entries on top: every state the screens draw
  const sp = rngOf('specials');
  const rowAt = i => MAIN[(i * 37 + 11) % MAIN.length];
  const sing = (u, day, hour, i, result, price, o = {}) => {
    const row = rowAt(i), t = o.t ?? dayStart(day) + hour * HOUR, p = typeof price === 'string' ? parsePrice(price) : price;
    return mkPick(u, mkLeg(row, o.side || 'over', t, result), { text: p.txt, pay: p.pay, typed: !!o.typed, lk: o.lk });
  };
  const slipOf = (u, day, results, o = {}) => mkSlip(u, results.map((r, k) => mkLeg(rowAt(60 + k * 7 + (o.salt || 0)), 'over', dayStart(day) + (16 + k) * HOUR, r)), { mults: DEFAULT_MULTS, lk: o.lk });

  const demo = process.env.MOCK_LB_DEMO !== '0';
  for (const f of FOLK) {
    if (f.only === 'pending') continue;
    if (f.only === 'losses') {                               // picks in four sports and a slip, none of them won: a card with nothing to list under the wins
      const lost = [[1, 'miss', '-110'], [2, 'miss', '+120'], [3, 'push', '-105'], [4, 'miss', '+150'], [5, 'miss', '-115']].map(([k, r, pr], i) => sing(f.u, addDays(T0, -k), 17, 500 + i * 13, r, pr));
      entries.push(...lost, slipOf(f.u, addDays(T0, -6), ['miss', 'hit'], { salt: 9 }));
      continue;
    }
    const list = history(f);
    if (f.me) for (const e of list) if (e.lk === 'w' && weekOf(e.day) === W0) e.lk = null;    // this week's lock is free to set
    if (f.g === 'SM') {                                      // a long run of wins in a row (a full Hot Streak bar)
      for (let i = list.length - 1; i >= 0; i--) if (list[i].day >= addDays(T0, -20) && list[i].day <= addDays(T0, -8)) list.splice(i, 1);
      for (let off = -20; off <= -8; off++) list.push(sing(f.u, addDays(T0, off), 15, 400 + off, 'hit', '-110'));
    }
    if (f.g === 'AB') {                                      // level on units, apart in the best single win (and plus-money wins)
      const pr = f.side === 0 ? [['+200', 'hit', 1], ['-110', 'miss', 2]] : [['-100', 'hit', 1], ['-100', 'hit', 2], ['-100', 'miss', 3]];
      pr.forEach(([p, r, d], i) => list.push(sing(f.u, addDays(W1, d), 17, 200 + i, r, p)));
    }
    if (f.g === 'SM') {                                      // a slip that hit, a Lock Of The Day that hit today
      list.push(slipOf(f.u, addDays(W1, 3), ['hit', 'hit', 'hit']));
      list.push(slipOf(f.u, addDays(W1, 5), ['hit', 'hit', 'push', 'hit'], { salt: 5 }));   // made at 10x, paid 5x: a leg pushed, and it ties the slip above
      const d = sing(f.u, T0, 0, 300, 'hit', '+150', { t: dayStart(T0) + 2 * 60e3 }); list.push(d); hold(list, d, 'd');
    }
    if (f.g === 'IT') {                                      // a Lock Of The Week that hit; today's Lock Of The Day still to play
      const w = sing(f.u, addDays(W1, 4), 19, 310, 'hit', '+180'); list.push(w); hold(list, w, 'w');
      const d = sing(f.u, T0, 0, 311, 'pending', '-115', { t: pendingStart(1) }); list.push(d); hold(list, d, 'd');
    }
    if (f.g === 'NK') {                                      // a daily lock that lost, yesterday and today (locked in: both games are over)
      const y = sing(f.u, addDays(T0, -1), 18, 320, 'miss', '-120'); list.push(y); hold(list, y, 'd');
      const d = sing(f.u, T0, 0, 321, 'miss', '+110', { t: dayStart(T0) + 3 * 60e3 }); list.push(d); hold(list, d, 'd');
    }
    if (f.g === 'JO') {                                      // a slip that lost, a typed-price win, a daily lock that pushed
      list.push(slipOf(f.u, addDays(W1, 2), ['hit', 'miss'], { salt: 3 }));
      list.push(sing(f.u, addDays(T0, -1), 19, 330, 'hit', '35¢', { typed: true }));
      const d = sing(f.u, T0, 0, 331, 'push', '-110', { t: dayStart(T0) + 4 * 60e3 }); list.push(d); hold(list, d, 'd');
    }
    entries.push(...list);
  }
  // a person with only pending picks: three games still to come today
  {
    const f = FOLK.find(x => x.only === 'pending'), R = rngOf(f.g);
    for (let i = 0; i < 3; i++) entries.push(histPick(R, f.u, f, pendingStart(i), { pending: true }));
  }

  // round 14: picks and slips of other people that have not started, on lines that are on the board (so Copy works on them)
  const FUT = MAIN.filter(r => Date.parse(r.game_time) > Date.now() + 20 * 60e3);
  const futRow = i => FUT[(i * 29 + 5) % FUT.length];
  const livePick = (g, i, side = 'over') => {
    const row = futRow(i), b = bestPrice(row.books, side), e = mkPick(FOLK.find(x => x.g === g).u, mkLeg(row, side, Date.parse(row.game_time)), { text: b ? b.txt : '-110', pay: b ? b.pay : 0.91 });
    entries.push(e); return e;
  };
  const liveSlip = (g, rows) => { const e = mkSlip(FOLK.find(x => x.g === g).u, rows.map(i => mkLeg(futRow(i), 'over', Date.parse(futRow(i).game_time))), { mults: DEFAULT_MULTS }); entries.push(e); return e; };
  const HELD = livePick('NK', 1);                        // the signed-in accounts start out holding this one (below)
  livePick('NK', 2, 'under'); livePick('SM', 3); livePick('SM', 4); livePick('JO', 5); livePick('WC', 6); livePick('AB', 7); livePick('IT', 8);
  liveSlip('SM', [10, 11]); liveSlip('AB', [12, 13, 14]); liveSlip('IT', [15, 16]);

  // finales: one for each past week, with everybody's guess; the current week's follows /__lb
  const NBA_LAST = ROWS.filter(r => r.sport === 'NBA').sort((a, b) => (a.game_time < b.game_time ? 1 : -1))[0];
  const PAST_GAMES = ['Denver Nuggets @ Boston Celtics', 'Phoenix Suns @ Toronto Raptors', 'Cleveland Cavaliers @ Utah Jazz'];
  const CUR_TOTAL = 221;
  [W1, W2, W3].forEach((w, i) => pastFinales.set(w, { game: PAST_GAMES[i], game_time: iso(dayStart(addDays(w, 6)) + 20 * HOUR), sport: 'NBA', total: 209 + i * 9 }));
  const guessFor = (f, total, salt) => {
    if (f.g === 'CD' || f.only) return null;                                  // level on everything: no guess either
    if (f.g === 'EF') return f.u === FOLK[4].u ? total : total + 9;           // level apart from the guess: the closer one is ahead
    return total + Math.round((mulberry(strHash(f.u + salt))() - 0.5) * 44);
  };
  for (const w of [W0, W1, W2, W3]) {
    const m = new Map(), total = w === W0 ? CUR_TOTAL : pastFinales.get(w).total;
    for (const f of FOLK) { if (f.me) continue; const g = guessFor(f, total, w); if (g != null && entries.some(e => e.u === f.u && weekOf(e.day) === w)) m.set(f.u, g); }
    guesses.set(w, m);
  }

  // the signed-in test account: mid-table, with pending picks it can lock and build slips from
  function seedDemo() {
    const user = SEED.username, watch = D.stateOf(user).watch;
    const games = [...new Map(MAIN.map(r => [r.game, r])).values()].sort((a, b) => (a.game_time < b.game_time ? -1 : 1));
    const of = (sport, n) => games.filter(g => g.sport === sport)[n].game;
    const rowIn = (game, k, under) => { const c = MAIN.filter(r => r.game === game && (!under || hasUnder(r))); return c[Math.min(k, c.length - 1)]; };
    const put = (row, side, t0, lk) => {
      const t = five(t0);
      const item = { game: row.game, player: row.player, stat: row.stat, line: row.line, sport: row.sport, team: row.team, books: row.books, side, game_time: iso(t), on: true };
      const b = bestPrice(row.books, side), P = mkPick(user, mkLeg(row, side, t), { text: b ? b.txt : '-110', pay: b ? b.pay : 0.91, live: true, lk });
      watch.set(P.key, item); userPicks(user).set(P.key, P); entries.push(P);
      if (lk) hold(entries.filter(x => x.u === user), P, lk);
      return P;
    };
    const t = r => Date.parse(r.game_time);
    const r1 = rowIn(of('NBA', 0), 0), r2_ = rowIn(of('NBA', 1), 2, true), r3 = rowIn(of('NBA', 2), 4);
    const r4 = rowIn(of('NCAAB', 0), 3);
    put(r1, 'over', t(r1), 'd'); put(r2_, 'under', t(r2_)); put(r3, 'over', t(r3)); put(r4, 'over', t(r4));
    const s1 = rowIn(of('NHL', 0), 2), s2 = rowIn(of('NBA', 3), 0);
    const L1 = put(s1, 'over', t(s1)), L2 = put(s2, 'over', t(s2));
    makeSlipOf(user, [L1, L2]);
    const n1 = rowIn(of('NFL', 0), 1), h1 = rowIn(of('NHL', 1), 3);
    put(n1, 'over', now() + 40 * 60e3);                                       // inside the hour: its lock is closed
    put(h1, 'over', now() - 25 * 60e3);                                       // its game has started: locked in
  }
  function makeSlipOf(user, ps) {
    const s = mkSlip(user, ps.map(p => ({ ...p.legs[0] })), { live: true });
    for (const p of ps) p.slipId = s.id;
    slips.set(s.id, s); entries.push(s);
    return s;
  }
  function breakSlip(id) {
    const s = slips.get(id); if (!s) return;
    for (const p of picks.get(s.u)?.values() || []) if (p.slipId === id) p.slipId = null;
    slips.delete(id); const i = entries.indexOf(s); if (i >= 0) entries.splice(i, 1);
  }
  if (demo) seedDemo();

  // ---------- starring: the whole of POST /api/watchlist ----------
  function star(user, b, watch) {
    const key = wkey(b), mine = userPicks(user), P = mine.get(key), gt = Date.parse(b.game_time), late = !(gt > now());
    if (P && P.counted && late) return { code: 409, body: { error: 'locked' } };
    if (P && P.slipId) { const s = slips.get(P.slipId); if (s && !(s.start > now())) return { code: 409, body: { error: 'locked' } }; }
    if (!b.on) {
      if (P) { if (P.slipId) breakSlip(P.slipId); mine.delete(key); const i = entries.indexOf(P); if (i >= 0) entries.splice(i, 1); }
      watch.delete(key);
      return { code: 200, body: { ok: true } };
    }
    const side = b.side === 'under' ? 'under' : 'over', typed = parsePrice(b.price);
    if (typed === false) return { code: 400, body: { error: 'price' } };
    const row = ROW_BY_KEY.get(key), best = row ? bestPrice(row.books, side) : null, counted = !!row && !late;
    watch.set(key, b);
    if (P && P.counted && !counted) {                          // keeps counting if the line has left the board; a typed price still refreshes
      if (typed) Object.assign(P, { priceText: typed.txt, typed: true, pay: typed.pay });
      return { code: 200, body: { ok: true, counted: true, why: null, price: P.priceText, typed: P.typed } };
    }
    const pay = typed ? typed.pay : best ? best.pay : 0.91, text = typed ? typed.txt : best ? best.txt : '-110', why = counted ? null : !row ? 'unlisted' : 'late';
    const leg = { game: b.game, player: b.player, stat: b.stat, line: b.line, game_time: b.game_time, side, sport: (row && row.sport) || b.sport || '', team: (row && row.team) || b.team || '', result: 'pending' };
    if (P) {
      Object.assign(P, { priceText: text, typed: !!typed, pay, counted, why }); P.legs[0].side = side;
      if (counted && !entries.includes(P)) entries.push(P);
    } else {
      const N = mkPick(user, leg, { text, typed: !!typed, pay, counted, why, live: true });
      mine.set(key, N); if (counted) entries.push(N);
    }
    return { code: 200, body: { ok: true, counted, why, price: text, typed: !!typed } };
  }
  function wide(user, x) {
    const P = picks.get(user)?.get(wkey(x));
    if (P) return { ...x, counted: P.counted, price: P.priceText, typed: P.typed, pay: P.pay, lk: P.lk, slip: P.slipId };
    const best = bestPrice(x.books, x.side === 'under' ? 'under' : 'over');
    return { ...x, counted: false, price: best ? best.txt : null, typed: false, pay: best ? best.pay : 0.91, lk: null, slip: null };
  }

  // ---------- slips and locks ----------
  function makeSlip(user, b) {
    const list = b && Array.isArray(b.picks) ? b.picks : null;
    if (!list || list.length < 2 || list.length > 6) return { code: 400, body: { error: 'count' } };
    const keys = list.map(p => wkey(p || {}));
    if (new Set(keys).size !== keys.length) return { code: 400, body: { error: 'count' } };
    const ps = keys.map(k => picks.get(user)?.get(k));
    if (ps.some(p => !p || !p.counted)) return { code: 409, body: { error: 'uncounted' } };
    if (ps.some(p => !(p.start > now()))) return { code: 409, body: { error: 'started' } };
    if (ps.some(p => p.slipId)) return { code: 409, body: { error: 'inslip' } };
    if (ps.some(p => p.lk)) return { code: 409, body: { error: 'locked' } };
    return { code: 200, body: { id: makeSlipOf(user, ps).id } };
  }
  function breakRoute(user, b) {
    const s = slips.get(String((b && b.id) || ''));
    if (!s || s.u !== user) return { code: 404, body: { error: 'not found' } };
    if (!(s.start > now())) return { code: 409, body: { error: 'started' } };
    breakSlip(s.id);
    return { code: 200, body: { ok: true } };
  }
  function lockRoute(user, b) {
    const kind = b ? b.kind : null;
    if (kind !== 'd' && kind !== 'w' && kind !== '') return { code: 400, body: { error: 'kind' } };
    let e;
    if (b.slip != null) { e = slips.get(String(b.slip)); if (!e || e.u !== user) return { code: 404, body: { error: 'not found' } }; }
    else {
      e = picks.get(user)?.get(wkey(b.pick || {}));
      if (!e || !e.counted) return { code: 409, body: { error: 'uncounted' } };
      if (e.slipId) return { code: 409, body: { error: 'slip' } };
    }
    if (!(e.start - now() > HOUR)) return { code: 409, body: { error: 'late' } };        // set, move or remove: all close an hour before the start
    if (kind === '') { e.lk = null; return { code: 200, body: { ok: true } }; }
    const scope = x => (kind === 'd' ? x.day : weekOf(x.day)), want = scope(e);
    const holders = active().filter(x => x.u === user && x !== e && x.lk === kind && scope(x) === want);
    if (holders.some(h => !(h.start - now() > HOUR))) return { code: 409, body: { error: 'used' } };
    holders.forEach(h => { h.lk = null; });
    e.lk = kind;
    return { code: 200, body: { ok: true } };
  }

  // ---------- the finale ----------
  const LAST_GT = NBA_LAST ? Date.parse(NBA_LAST.game_time) : now() + 6 * HOUR;
  function finaleOf(week, user) {
    if (week === weekOf(today())) {
      if (FIN.mode === 'none') return null;
      const gt = FIN.mode === 'open' ? LAST_GT : FIN.t, open = now() < gt, mine = guesses.get(week)?.get(user);
      return { game: NBA_LAST ? NBA_LAST.game : 'Denver Nuggets @ Boston Celtics', game_time: iso(gt), sport: 'NBA', open, mine: mine ?? null, total: FIN.mode === 'final' && !open ? CUR_TOTAL : null };
    }
    const p = pastFinales.get(week); if (!p) return null;
    return { game: p.game, game_time: p.game_time, sport: p.sport, open: false, mine: guesses.get(week)?.get(user) ?? null, total: p.total };
  }

  // ---------- boards ----------
  const dataStart = () => entries.reduce((m, e) => (e.day < m ? e.day : m), T0);
  function round(kind, date0) {
    const t0 = today();
    let date = okDay(date0) && date0 <= t0 ? date0 : t0, start, end, title, prev = null, next = null, live = true;
    if (kind === 'day') { start = end = date; title = date === t0 ? 'Today' : date === addDays(t0, -1) ? 'Yesterday' : shortDay(date); prev = addDays(date, -1); next = date < t0 ? addDays(date, 1) : null; live = date === t0; }
    else if (kind === 'week') { start = weekOf(date); end = addDays(start, 6); const cur = start === weekOf(t0); title = cur ? 'This Week' : shortDay(start) + ' - ' + shortDay(end); prev = addDays(start, -1); next = cur ? null : addDays(end, 1); live = cur; }
    else { start = '0000-01-01'; end = '9999-12-31'; title = 'All Time'; }
    if (prev && prev < dataStart()) prev = null;                                  // nothing earlier was ever made up
    return { start, end, title, prev, next, live };
  }
  const lockMark = e => { const s = stateOf(e); return s === 'pending' ? 'pending' : s === 'void' ? 'void' : s === 'hit' ? 'hit' : 'miss'; };
  function board(user, q, o) {
    const kind = ['day', 'week', 'all'].includes(q.get('board')) ? q.get('board') : 'day', R = round(kind, q.get('date'));
    const f = kind === 'week' ? finaleOf(R.start, user) : null, started = f && !f.open;
    const gs = guesses.get(R.start) || new Map(), by = new Map();
    for (const e of active()) if (e.day >= R.start && e.day <= R.end) { if (!by.has(e.u)) by.set(e.u, []); by.get(e.u).push(e); }
    let list = [...by].map(([u, es]) => {
      const w = whoIs(u, o), lk = kind === 'all' ? null : es.find(e => e.lk === (kind === 'day' ? 'd' : 'w')), g = started && gs.has(u) ? gs.get(u) : null;
      return { u, name: w.name, avatar: w.avatar, me: u === user, ...totals(es), lock: lk ? lockMark(lk) : null, guess: g, gap: f && f.total != null && g != null ? Math.abs(g - f.total) : Infinity };
    });
    if (emptyBoards) list = [];
    const cmp = (a, b) => b.net - a.net || b.best - a.best || b.ups - a.ups || (a.gap === b.gap ? 0 : a.gap < b.gap ? -1 : 1);
    list.sort((a, b) => cmp(a, b) || a.name.localeCompare(b.name));
    list.forEach((r, i) => { r.rank = i && cmp(list[i - 1], r) === 0 ? list[i - 1].rank : i + 1; });
    return { board: kind, title: R.title, start: kind === 'all' ? null : R.start, end: kind === 'all' ? null : R.end, prev: R.prev, next: R.next, live: R.live,
      rows: list.map(r => ({ rank: r.rank, u: r.u, name: r.name, avatar: r.avatar, me: r.me, net: r.net, roi: r.roi, risked: r.risked, w: r.w, l: r.l, v: r.v, pending: r.pending, best: r.best, ups: r.ups, lock: r.lock, guess: r.guess })),
      finale: f, updated: iso(now()) };
  }

  // ---------- a person's card ----------
  const MILESTONES = [
    ['wins', '🎯', 'Winners', 'Picks and slips won', [1, 10, 25, 50, 100, 250, 500]],
    ['streak', '🔥', 'Hot Streak', 'Best run of wins in a row', [3, 5, 8, 12]],
    ['locks', '🔒', 'Lock Master', 'Locks that hit', [1, 5, 10, 25]],
    ['ups', '🐶', 'Underdog Hunter', 'Plus-money wins', [1, 5, 15, 30, 60]],
    ['slips', '🎰', 'Slip Slayer', 'Slips won', [1, 3, 10, 25]],
    ['bank', '💰', 'Bankroll', 'All-time units won', [5, 10, 25, 50, 100]],
    ['days', '🏆', 'Day Winner', 'Days finished first', [1, 5, 15, 30]],
    ['weeks', '👑', 'Week Winner', 'Weeks finished first', [1, 3, 5, 10]],
    ['graded', '📈', 'Grinder', 'Entries graded', [10, 50, 100, 250, 500]],
  ];
  function winners() {                                                           // who finished first on each finished day and week
    const tally = (keyOf, before) => {
      const rounds = new Map(), out = new Map();
      for (const e of active()) { const k = keyOf(e.day); if (k >= before) continue; if (!rounds.has(k)) rounds.set(k, new Map()); const m = rounds.get(k); if (!m.has(e.u)) m.set(e.u, []); m.get(e.u).push(e); }
      for (const m of rounds.values()) {
        const played = [...m].map(([u, es]) => [u, totals(es), es.filter(e => unitOf(e) != null).length]).filter(x => x[2] > 0);
        if (played.length < 2) continue;
        const top = Math.max(...played.map(x => x[1].net));
        if (!(top > 0)) continue;
        for (const [u, t] of played) if (t.net === top) out.set(u, (out.get(u) || 0) + 1);
      }
      return out;
    };
    return { days: tally(d => d, today()), weeks: tally(weekOf, weekOf(today())) };
  }
  const legOut = l => ({ player: l.player, stat: l.stat, line: l.line, side: l.side, sport: l.sport, result: l.result === 'pending' ? null : l.result });
  const entryOut = e => ({ kind: e.kind, day: e.day, state: stateOf(e), units: unitsOf(e), lk: e.lk, price: e.priceText, typed: !!e.typed, legs: e.legs.map(legOut) });
  // The top of a person's card (contract section 6, "The top of the card"), counted from the entries alone: a win is an
  // entry that came to more than zero; a slip's win counts once for each player and each league among the legs that hit.
  const byText = (a, b) => (a < b ? -1 : a > b ? 1 : 0);
  function topOf(mine) {
    const players = new Map(), leagues = new Map(), teams = new Map();
    const legs = mine.flatMap(e => e.legs.map(leg => ({ e, leg, t: Date.parse(leg.game_time) }))).sort((a, b) => b.t - a.t || byText(b.e.id, a.e.id));   // newest first, so a player's first team seen is his newest
    const once = new Set();
    for (const { e, leg } of legs) {
      const team = String(leg.team || ''), sport = String(leg.sport || ''), pk = leg.player + '\0' + sport;
      let o = players.get(pk); if (!o) players.set(pk, o = { player: leg.player, sport, team, wins: 0, picks: 0 });
      o.picks++; if (!o.team && team) o.team = team;
      if (team) { const tk = team + '\0' + sport, t = teams.get(tk) || { team, sport, picks: 0 }; t.picks++; teams.set(tk, t); }
      if (leg.result !== 'hit' || stateOf(e) !== 'hit') continue;
      if (!once.has(e.id + '|p|' + pk)) { once.add(e.id + '|p|' + pk); o.wins++; }
      if (sport && !once.has(e.id + '|s|' + sport)) { once.add(e.id + '|s|' + sport); leagues.set(sport, (leagues.get(sport) || 0) + 1); }
    }
    const lastGame = e => e.legs.reduce((m, l) => (l.game_time > m ? l.game_time : m), '');
    const won = mine.filter(e => unitOf(e) > 0);
    const P = [...players.values()], three = list => list.slice(0, 3);
    return {
      won: r2(won.reduce((a, e) => a + unitsOf(e), 0)),
      wins: three(won.slice().sort((a, b) => unitsOf(b) - unitsOf(a) || byText(lastGame(b), lastGame(a)))).map(e => ({ ...entryOut(e), copy: null, have: false, paid: e.kind === 'slip' ? e.mults[e.legs.filter(l => l.result === 'hit').length] : null })),
      players: three(P.filter(o => o.wins > 0).sort((a, b) => b.wins - a.wins || b.picks - a.picks || byText(a.player, b.player) || byText(a.sport, b.sport))).map(o => ({ player: o.player, sport: o.sport, team: o.team, wins: o.wins })),
      picked: three(P.slice().sort((a, b) => b.picks - a.picks || b.wins - a.wins || byText(a.player, b.player) || byText(a.sport, b.sport))).map(o => ({ player: o.player, sport: o.sport, team: o.team, picks: o.picks })),
      leagues: three([...leagues].map(([sport, wins]) => ({ sport, wins })).sort((a, b) => b.wins - a.wins || byText(a.sport, b.sport))),
      teams: three([...teams.values()].sort((a, b) => b.picks - a.picks || byText(a.team, b.team) || byText(a.sport, b.sport))),
    };
  }
  function profile(user, u, o) {
    const w = whoIs(u, o), mine = active().filter(e => e.u === u);
    if (!w.known && !mine.length) return null;
    const t0 = today(), wk = weekOf(t0);
    const sorted = [...mine].sort((a, b) => a.start - b.start || (a.id < b.id ? -1 : 1));
    let run = 0, bestRun = 0, locks = 0, slipWins = 0;
    const byDay = new Map(), bySport = new Map();
    for (const e of sorted) {
      const un = unitOf(e); if (un == null) continue;
      if (un > 0) { run++; bestRun = Math.max(bestRun, run); if (e.lk) locks++; if (e.kind === 'slip') slipWins++; } else if (un < 0) run = 0;
      byDay.set(e.day, (byDay.get(e.day) || 0) + un * mulOf(e));
      const sport = e.kind === 'slip' ? 'Slips' : e.legs[0].sport, s = bySport.get(sport) || { sport, net: 0, w: 0, l: 0 };
      s.net += un * mulOf(e); if (un > 0) s.w++; else if (un < 0) s.l++; bySport.set(sport, s);
    }
    const first = addDays(t0, -29), series = [];
    let bank = 0; for (const [d, n] of byDay) if (d < first) bank += n;
    for (let d = first; d <= t0; d = addDays(d, 1)) { bank += byDay.get(d) || 0; series.push([d, r2(bank)]); }
    const all = totals(mine), win = winners();
    const val = { wins: all.w, streak: bestRun, locks, ups: all.ups, slips: slipWins, bank: Math.max(0, all.net), days: win.days.get(u) || 0, weeks: win.weeks.get(u) || 0, graded: all.w + all.l + all.v };
    const recent = [...mine].sort((a, b) => b.start - a.start || (a.id < b.id ? 1 : -1)).slice(0, 20).map(e => ({ ...entryOut(e), ...offer(e, user) }));
    return { u, name: w.name, handle: w.handle, avatar: w.avatar, me: u === user,
      all, week: totals(mine.filter(e => e.day >= wk && e.day <= addDays(wk, 6))), day: totals(mine.filter(e => e.day === t0)), streak: { now: run, best: bestRun }, series,
      sports: [...bySport.values()].map(s => ({ sport: s.sport, net: r2(s.net), w: s.w, l: s.l })).sort((a, b) => (a.sport === 'Slips') - (b.sport === 'Slips') || a.sport.localeCompare(b.sport)),
      milestones: MILESTONES.map(([key, emoji, name, what, tiers]) => { const value = r2(val[key]), tier = tiers.filter(x => value >= x).length; return { key, emoji, name, what, value, tiers, tier, next: tier < tiers.length ? tiers[tier] : null }; }),
      recent, social: socialOf(u, user), top: topOf(mine) };
  }
  // test helper: a person's raw entries (what the card is counted from), so the check can count them again by itself
  const rawOf = u => active().filter(e => e.u === u).map(e => ({ kind: e.kind, day: e.day, lk: e.lk, pay: e.kind === 'pick' ? e.pay : null, mults: e.kind === 'slip' ? e.mults : null, price: e.priceText, typed: !!e.typed,
    legs: e.legs.map(l => ({ player: l.player, stat: l.stat, line: l.line, side: l.side, sport: l.sport, team: l.team, game_time: l.game_time, result: l.result })) }));

  // ---------- what My Picks needs ----------
  function meRoute(user) {
    const day = today(), week = weekOf(day), since = addDays(day, -7), mine = active().filter(e => e.u === user);
    const out = mine.filter(e => e.kind === 'slip' && !(e.day < since && stateOf(e) !== 'pending')).sort((a, b) => b.start - a.start).map(s => ({
      id: s.id, legs: s.legs.map(l => ({ game: l.game, player: l.player, stat: l.stat, line: l.line, game_time: l.game_time, side: l.side, result: l.result === 'pending' ? null : l.result })),
      mult: s.mults[s.legs.length] || 1, lk: s.lk, start: iso(s.start), day: s.day, state: stateOf(s), units: unitsOf(s), canBreak: s.start > now(), canLock: s.start - now() > HOUR }));
    const locks = { d: {}, w: {} };
    for (const e of mine) if (e.lk === 'd') locks.d[e.day] = true; else if (e.lk === 'w') locks.w[weekOf(e.day)] = true;
    return { day, week, mults: MULTS, slips: out, locks, finale: finaleOf(week, user) };
  }
  function guessRoute(user, b) {
    const g = b && typeof b.guess === 'number' ? b.guess : NaN;
    if (!(g >= 0 && g <= 999)) return { code: 400, body: { error: 'guess' } };
    const week = weekOf(today()), f = finaleOf(week, user);
    if (!f || !f.open) return { code: 409, body: { error: 'closed' } };
    if (!guesses.has(week)) guesses.set(week, new Map());
    guesses.get(week).set(user, Math.round(g * 2) / 2);
    return { code: 200, body: { ok: true } };
  }

  // ---------- search ----------
  function search(q0) {
    const q = String(q0 || '').trim().slice(0, 40);
    if (q.length < 2) return { q, total: 0, sports: [], games: [] };
    const s = q.toLowerCase(), by = new Map();
    for (const r of ROWS) {
      if (!r.player.toLowerCase().includes(s)) continue;
      if (!by.has(r.sport)) by.set(r.sport, new Map());
      const m = by.get(r.sport), p = m.get(r.player) || { player: r.player, team: r.team, set: new Set() };
      p.set.add(r.stat + '|' + r.line); m.set(r.player, p);
    }
    const sports = [...by].sort((a, b) => (a[0] < b[0] ? -1 : 1)).map(([sport, m]) => {
      const ps = [...m.values()].sort((a, b) => (a.player < b.player ? -1 : 1));
      return { sport, n: ps.length, players: ps.slice(0, 50).map(p => ({ player: p.player, team: p.team, props: p.set.size })) };
    });
    const gm = new Map();
    for (const r of ROWS) {
      if (!r.game.toLowerCase().includes(s)) continue;
      const k = r.game + '|' + r.game_time, g = gm.get(k) || { sport: r.sport, game: r.game, game_time: r.game_time, set: new Set() };
      g.set.add(r.player + '|' + r.stat + '|' + r.line); gm.set(k, g);
    }
    const games = [...gm.values()].sort((a, b) => (a.game_time < b.game_time ? -1 : a.game_time > b.game_time ? 1 : a.game < b.game ? -1 : 1)).slice(0, 12).map(g => ({ sport: g.sport, game: g.game, game_time: g.game_time, props: g.set.size }));
    return { q, total: sports.reduce((a, g) => a + g.n, 0), sports, games };
  }

  // ---------- following and copying (contract section 10) ----------
  // Who follows whom and which entries were copied by whom: made-up records worked out by a fixed hash, so the
  // counters are counted from records and never typed in. The records live in memory like the rest of the mock.
  const CAP = { follows: 500, picks: 1000 };
  const follows = new Map();                                   // follower \0 followed -> order (the larger, the newer)
  const copied = new Map();                                    // copier \0 owner \0 entry -> true (one per person per entry)
  let fseq = 0;
  const live = u => whoIs(u, 'http://x').known || entries.some(e => e.u === u);   // an account that still exists, or one with a card
  const asSeen = FOLK.find(x => x.g === 'EF' && x.u === FOLK[4].u);              // Rowan Pike, who signs in through the made-up Discord
  const SAGE = FOLK.find(x => x.g === 'SM');
  const pct = k => strHash(k) % 100;
  for (const a of FOLK) for (const b of FOLK) {
    if (a === b || a.me || a === asSeen) continue;             // the two signed-in accounts follow one person each, set below
    if (pct('fo:' + a.u + '>' + b.u) < (b === SAGE ? 75 : b.me || b === asSeen ? 45 : 35)) follows.set(a.u + '\0' + b.u, ++fseq);
  }
  for (const a of [FOLK.find(x => x.me), asSeen]) follows.set(a.u + '\0' + SAGE.u, ++fseq);
  for (const f of FOLK) for (const e of entries) {
    if (e.u !== f.u || e.slipId) continue;
    for (const c of FOLK) if (c !== f && !c.me && c !== asSeen && pct('cp:' + c.u + '>' + e.id) < 6) copied.set(c.u + '\0' + f.u + '\0' + (e.kind === 'slip' ? 's:' + e.id : 'p:' + e.key), true);
  }
  const followersOf = u => [...follows].filter(([k]) => k.endsWith('\0' + u) && live(k.split('\0')[0])).sort((a, b) => b[1] - a[1]).map(([k]) => k.split('\0')[0]);
  const followingOf = u => [...follows].filter(([k]) => k.startsWith(u + '\0') && live(k.split('\0')[1])).sort((a, b) => b[1] - a[1]).map(([k]) => k.split('\0')[1]);
  const copiesOf = u => [...copied.keys()].filter(k => { const [c, o] = k.split('\0'); return o === u && c !== u && live(c); }).length;
  const socialOf = (u, viewer) => ({ followers: followersOf(u).length, following: followingOf(u).length, copies: copiesOf(u), follows: u !== viewer && follows.has(viewer + '\0' + u) });
  // the asker's own record of a prop: a starred pick, or one of the made-up picks on their card
  const heldOf = (user, key) => picks.get(user)?.get(key) || entries.find(e => e.u === user && e.kind === 'pick' && e.key === key) || null;
  const recordSize = user => new Set([...(picks.get(user)?.keys() || []), ...entries.filter(e => e.u === user && e.kind === 'pick').map(e => e.key)]).size;
  // an entry on someone else's card that has not started: what to send to copy it, and whether the asker holds it already
  function offer(e, viewer) {
    if (e.u === viewer || !(e.start > now())) return { copy: null, have: false };
    if (e.kind === 'slip') return { copy: { slip: e.id }, have: e.legs.every(l => !!heldOf(viewer, wkey(l))) };
    const l = e.legs[0];
    return { copy: { pick: { game: l.game, player: l.player, stat: l.stat, line: l.line, game_time: l.game_time } }, have: !!heldOf(viewer, e.key) };
  }
  function followRoute(user, b) {
    if (!b || typeof b.on !== 'boolean') return { code: 400, body: { error: 'on' } };
    const u = String(b.u || '').slice(0, 60);
    if (u === user) return { code: 400, body: { error: 'self' } };
    if (!u || !live(u)) return { code: 404, body: { error: 'not found' } };
    const k = user + '\0' + u;
    if (b.on) {
      if (!follows.has(k)) {
        if (followingOf(user).length >= CAP.follows) return { code: 409, body: { error: 'full' } };
        follows.set(k, ++fseq);
      }
    } else follows.delete(k);
    const s = socialOf(u, user);
    return { code: 200, body: { ok: true, follows: s.follows, followers: s.followers } };
  }
  function followsRoute(user, q, o) {
    const u = String(q.get('u') || user).slice(0, 60), kind = q.get('kind') === 'following' ? 'following' : 'followers';
    if (u !== user && !live(u)) return { code: 404, body: { error: 'not found' } };
    const people = (kind === 'followers' ? followersOf(u) : followingOf(u)).slice(0, 200).map(x => { const w = whoIs(x, o); return { u: x, name: w.name, avatar: w.avatar, me: x === user, follows: follows.has(user + '\0' + x) }; });
    return { code: 200, body: { u, kind, people } };
  }
  function copyRoute(user, b) {
    const u = String((b && b.u) || '').slice(0, 60);
    if (u === user) return { code: 400, body: { error: 'self' } };
    if (!b || !u) return { code: 404, body: { error: 'not found' } };
    const asSlip = b.slip != null;
    let legs, entry;
    if (asSlip) {
      const s = entries.find(e => e.kind === 'slip' && e.u === u && e.id === String(b.slip).slice(0, 40));
      if (!s) return { code: 404, body: { error: 'not found' } };
      legs = s.legs; entry = 's:' + s.id;
    } else {
      const k = wkey(b.pick && typeof b.pick === 'object' ? b.pick : {}), e = active().find(x => x.u === u && x.kind === 'pick' && x.key === k);
      if (!e) return { code: 404, body: { error: 'not found' } };     // a leg of a slip is copied with its slip, not by itself
      legs = [e.legs[0]]; entry = 'p:' + k;
    }
    if (legs.some(l => !(Date.parse(l.game_time) > now()))) return { code: 409, body: { error: 'started' } };
    const plan = [];
    for (const l of legs) {
      const key = wkey(l), side = l.side === 'under' ? 'under' : 'over', mine = heldOf(user, key);
      if (mine) {                                                    // held already: it can only join a copied slip, and only while it is free
        if (!asSlip || !mine.counted || mine.slipId || mine.lk || mine.legs[0].side !== side) return { code: 409, body: { error: 'have' } };
        plan.push({ key, held: true }); continue;
      }
      const row = ROW_BY_KEY.get(key);
      if (!row) return { code: 409, body: { error: 'unlisted' } };
      plan.push({ key, held: false, side, row, leg: l });
    }
    const fresh = plan.filter(x => !x.held);
    if (fresh.length && recordSize(user) + fresh.length > CAP.picks) return { code: 409, body: { error: 'full' } };
    const watch = D.stateOf(user).watch;
    for (const x of fresh) { const l = x.leg; star(user, { game: l.game, player: l.player, stat: l.stat, line: l.line, game_time: l.game_time, sport: x.row.sport, team: x.row.team, books: x.row.books, side: x.side, on: true }, watch); }
    if (asSlip) makeSlipOf(user, plan.map(x => heldOf(user, x.key)));
    copied.set(user + '\0' + u + '\0' + entry, true);
    return { code: 200, body: { ok: true, copies: copiesOf(u), added: fresh.length } };
  }
  // the signed-in accounts start out holding one pending pick of somebody else's, so "In My Picks" can be seen at once
  // (the demo account through its My Picks; Rowan Pike, who signs in through the made-up Discord and keeps an empty My Picks, as an entry on his card)
  { const l = HELD.legs[0], row = ROW_BY_KEY.get(HELD.key), b = bestPrice(row.books, l.side);
    entries.push(mkPick(asSeen.u, mkLeg(row, l.side, Date.parse(row.game_time)), { text: b ? b.txt : '-110', pay: b ? b.pay : 0.91 })); }
  if (demo) for (const holder of [FOLK.find(x => x.me).u]) {
    const l = HELD.legs[0], row = ROW_BY_KEY.get(HELD.key);
    star(holder, { game: l.game, player: l.player, stat: l.stat, line: l.line, game_time: l.game_time, sport: row.sport, team: row.team, books: row.books, side: l.side, on: true }, D.stateOf(holder).watch);
  }

  // ---------- routes ----------
  const note = (res, text) => send(res, 200, { ok: true, note: text + ' (test helper)' });
  async function publicRoute(req, res, u) {
    const route = u.pathname, q = u.searchParams;
    if (route === '/__lb') {
      if (['open', 'started', 'final', 'none'].includes(q.get('finale'))) { FIN.mode = q.get('finale'); FIN.t = FIN.mode === 'started' ? Date.now() - HOUR : FIN.mode === 'final' ? Date.now() - 4 * HOUR : null; }
      if (q.has('empty')) emptyBoards = q.get('empty') !== '0';
      if (q.has('followcap')) CAP.follows = Number(q.get('followcap')) || 500;      // test helpers: lower the two limits of section 10 so 'full' can be reached
      if (q.has('pickcap')) CAP.picks = Number(q.get('pickcap')) || 1000;
      note(res, `the finale is ${FIN.mode}; the boards are ${emptyBoards ? 'empty' : 'back'}`); return true;
    }
    if (route === '/__lb/entries') { send(res, 200, rawOf(String(q.get('u') || ''))); return true; }
    if (route === '/__clock') {
      if (q.has('hours')) clockH = Number(q.get('hours')) || 0;
      note(res, `the mock's clock is ${clockH} hour(s) ahead, now ${iso(now())}`); return true;
    }
    return false;
  }
  async function apiRoute(route, req, res, sess, u) {
    const user = sess.user, q = u.searchParams, get = req.method === 'GET', post = req.method === 'POST', o = originOf(req);
    const reply = r => { send(res, r.code, r.body); return true; };
    if (route === '/api/search' && get) { send(res, 200, search(q.get('q'))); return true; }
    if (route === '/api/lb' && get) { send(res, 200, board(user, q, o)); return true; }
    if (route === '/api/lb/me' && get) { send(res, 200, meRoute(user)); return true; }
    if (route === '/api/lb/profile' && get) {
      const p = profile(user, String(q.get('u') || user).slice(0, 60), o);
      if (!p) return reply({ code: 404, body: { error: 'not found' } });
      send(res, 200, p); return true;
    }
    if (route === '/api/lb/slip' && post) return reply(makeSlip(user, await readBody(req)));
    if (route === '/api/lb/slip/break' && post) return reply(breakRoute(user, await readBody(req)));
    if (route === '/api/lb/lock' && post) return reply(lockRoute(user, await readBody(req)));
    if (route === '/api/lb/follow' && post) return reply(followRoute(user, await readBody(req)));
    if (route === '/api/lb/follows' && get) return reply(followsRoute(user, q, o));
    if (route === '/api/lb/copy' && post) return reply(copyRoute(user, await readBody(req)));
    if (route === '/api/lb/guess' && post) return reply(guessRoute(user, await readBody(req)));
    if (route === '/api/admin/lb' && (get || post)) {
      if (!D.isAdmin(user)) return reply({ code: 403, body: { error: 'admin only' } });
      if (post) {
        const b = await readBody(req), m = b && b.mults;
        if (!m || ![2, 3, 4, 5, 6].every(k => typeof m[k] === 'number' && m[k] > 1 && m[k] <= 1000)) return reply({ code: 400, body: { error: 'mults' } });
        MULTS = Object.fromEntries([2, 3, 4, 5, 6].map(k => [k, m[k]]));
      }
      send(res, 200, { mults: MULTS }); return true;
    }
    return false;
  }

  return { publicRoute, apiRoute, star, wide };
}

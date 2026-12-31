// The mock's part of round 18 (props-board-site/tests/game_links_contract.md): ids for the games behind the Past Games
// chips, hockey grades for the board's rows, and hockey positions in the player list.
//
// 1. `nhla`: what every club allows by position group and stat, [per game, league rank] -- the very numbers of each club's
//    own table (`alw.all` of /api/zones), so a board row and its card's Matchup tile can be compared.
// 2. Ids: every entry of `recent` (basketball, football) and every row of a club's `past` (hockey) is tied to a game the
//    mock's /api/game?sport=&id= answers, and its score is taken from that game, so the chip and the page agree. One entry
//    of each table is left without an id (the way a table from before the change is), so the plain chip is exercised:
//    the oldest entry of every basketball and football club, the oldest row of every hockey club. Football clubs the mock
//    has no roster for (24 of 32) have no ids at all.
// 3. Positions: the board's hockey list sends the position as a third item (C, LW, RW, D, G); two players have it blank.

const SPORTS = { nba: 'NBA', nfl: 'NFL' };

export function makeGameLinks({ PLAYERS, LEAGUE, NHL_LEAGUE, DVP, gameApi, isoDay }) {
  const mdMeta = (iso, home, oppKey) => `${+iso.slice(5, 7)}/${+iso.slice(8, 10)}|${home ? 'vs' : '@'}|${oppKey}`;
  const scores = (game, ab) => game.a.ab === ab ? [game.a.s, game.h.s] : [game.h.s, game.a.s];

  // basketball and football: entries of `recent` ({ d, o, h, f, a, w }), newest first, keyed by the club's table key
  function linkRecent(sport, table) {
    for (const [key, list] of Object.entries(table.recent || {})) {
      const club = LEAGUE[sport].find(t => t.key === key);
      if (!club) continue;
      list.forEach((g, i) => {
        if (i === list.length - 1) return;                         // the one entry without an id
        const game = gameApi.forMeta(sport, club.ab, mdMeta(g.d, g.h === 'home', g.o));
        const [mine, theirs] = scores(game, club.ab);
        g.f = mine; g.a = theirs; g.w = mine > theirs; g.id = game.id;
      });
    }
  }

  // hockey: rows of a club's `past` ([date, opponent, home, own score, opponent's score, how it ended, id]), newest first
  function linkPast() {
    for (const [ab, club] of Object.entries(NHL_LEAGUE.clubs)) {
      club.past.forEach((row, i) => {
        if (i === club.past.length - 1) return;
        const game = gameApi.forMeta('NHL', ab, mdMeta(row[0], row[2] === 1, row[1]));
        const [mine, theirs] = scores(game, ab);
        row[3] = mine; row[4] = theirs; row[5] = game.end; row[6] = game.id;
      });
    }
  }

  linkRecent('NBA', DVP.nba);
  linkRecent('NFL', DVP.nfl);
  linkPast();

  // nhla: club code -> group -> stat -> [per game, rank]
  const nhla = () => ({ sp: 'NHL', u: isoDay(1), teams: Object.fromEntries(Object.entries(NHL_LEAGUE.clubs).map(([ab, c]) => [ab, c.alw.all])) });

  // the board's hockey list: [name, team, position]
  const skaters = PLAYERS.filter(p => p.sport === 'NHL').map(p => p.name).sort();
  const blank = new Set([skaters[0], skaters[Math.floor(skaters.length / 2)]].filter(Boolean));
  const position = name => { const p = PLAYERS.find(x => x.sport === 'NHL' && x.name === name); return !p || blank.has(name) ? '' : p.pos; };

  return { nhla, position, blank: [...blank] };
}

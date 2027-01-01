# PropsBag (iOS)

Native SwiftUI client for the Props board at `props-board.pages.dev`. It uses the same backend and the same login as the website, laid out for iPhone, with a few features borrowed from props.cash and Outlier.

## What's in it

| Tab | What it does |
|---|---|
| **Props** | The board: sport tabs, games strip (tap a game to filter), stat tabs, search, sort, and a filter sheet with every filter from the website (side: Over, Under, the stronger side, or both sides shown together; hit-rate window, minimums, day, book, team, position, main or alternate lines, line range, odds range, recent form, saved filter sets). A line under the sort controls counts the props on screen ("500 of 963 props shown"); with none, the list's place says "0 Props Shown", why, and offers Reset Filters when filters are what emptied it. |
| **Movers** | Shortlists worked out from one league's main lines: hot streaks, top performers, target defenses (NBA), best prices and players running hot. |
| **My Picks** | The props you star. They are stored with your account, together with the side you starred, and are the same list the website calls its watchlist. The tab shows each pick's prices (tap a book to follow its price), what the picks come to as one parlay (odds, break-even chance, return for a stake), and how past picks turned out. |
| **Dashboard** | The website's admin dashboard, shown only when the admin is logged in: add an account, approve or deny sign-up requests, reset or set a password, remove an account. |
| **Settings** | Account, theme (Peach, Dark, or Match The Phone), odds format. |

The star is the only way to add a pick. Earlier builds had a separate Watchlist tab and a "My picks" slip kept on the phone (the + button); they are one list now. Picks left in the old slip for games still to come are offered once on the My Picks tab, to star or discard.

A person's card on the leaderboard (My Picks, Leaderboard, tap a name) starts with three totals: Wins, Total Won (every win added up, before losses come off) and Top Win. Below the All Time, This Week and Today tiles and the streak come five cards: Top Wins (the three biggest, each tappable to show its legs), Top Winning Players, Most Picked Players, Top Winning Leagues and Most Picked Teams, all counted over all time. A server that does not send these leaves the card as it was.

On someone else's card, under the name, a **Follow** button (it reads **Following** while you follow them, and a tap stops it) and three counters: Followers, Following and Copies. Followers and Following open a list of people, each with a small Follow button of their own ("You" on your own row), and a tap on a person opens their card. Under Recent, a pick or slip that has not started has a **Copy** button: a tap adds it to My Picks on the same side at the board's best price at that moment, and the entry then reads "In My Picks". A server that does not send the counters leaves the card without these.

Each prop row shows the L10 chart, best price, hit rates (L5, L10, L20, season, H2H), implied probability, defense-vs-position rank and matchup grade (NBA), and edge (last-10 average minus the line).

The player card is laid out in two parts. The top stays put: the player's name with his position beside it, a line naming the prop ("A. Northcott - Rebounds + Assists"), the game, a bar that picks which games are counted (H2H, L5, L10, L20, and the two seasons by the year they start in, such as 2026 and 2025) with a button for the game filters (home, away, back-to-back, minutes, defense tier, without a teammate), and one tab for each of the player's props in short capitals (PTS, REB+AST, 3PTM). Everything under it scrolls.

The first card has the numbers for the prop on screen: a switch between the regular line and its alternates, Over or Under, the hit rate of the selected window with the average and median, the hit rate of every other window, and the game-by-game chart. The chart has a scale down its left side with guide lines at round steps, the prop's line marked on that scale, and a light tint showing where a game counts as a hit. Then come form, books, matchup overview, the key defense card, how the opponent has defended the stat, line movement, recent trends, games played and teammate splits. The Form sentence counts the same games as the hit rate above it: the window that is selected, after the game filters. For the NBA the card also has the website's shot chart: the five zones drawn on a half court and coloured by the opponent's defense, with buttons to switch between NBA.com data and ESPN shot data, and the matchup insights under it.

The key defense card ("Key TOR Rebounds + Assists Defense") shows what the opponent allows per game, with its league rank, for the stats behind the prop and then for the other main stats. It has a tab for the team as a whole and one for each position group in the backend's tables (guards, forwards, centers), and opens on the player's own group. Ranks are coloured for the side on screen: green helps it, red works against it. The backend groups players as G, F or C because that is how ESPN's box scores label them, so there are no separate point-guard or power-forward tabs, and it has no first-half or first-quarter numbers.

For NHL skaters the card has three hockey pieces, laid out like the props.cash app's. **Shot Chart** draws the attacking end of the rink with nine zones. It switches between the player's share of his shot attempts from each zone, the opponent's league rank in attempts allowed from it, and an Edge figure that combines the two (40% of how weak the defense is in the zone plus 1.2 times the whole-percent share, the share part capped at .600), over the season, the last 5, 10 or 20 games, or his games against this opponent. A swipe on the rink, or the two dots under it, turns to the **Scoring Chart**: the same three views for goals instead of shot attempts, shown once the backend's tables carry goals by zone. **Shot Outcomes** is a ring chart of how his attempts end (on goal, blocked, missed) beside the average for his position. Its **Matchup Insights** button opens a page about the opponent: conference place, last results, what it allows in shots, points, assists, goals and blocks with its league rank, what opposing skaters did in its last three games, power play against penalty kill, its ranks overall, at home and away, how rested it is, and the prop's prices. Beside the hit rate, a **Matchup** tile shows a letter grade in a ring and opens the same page. The grade comes from the opponent's league rank in what it allows to skaters at the player's position in the prop's stat, read for the side on screen, with the same letter scale as the basketball Matchup Overview. Goalies, and skaters the backend has no table for, get none of these. The numbers come from the NHL's own play-by-play, which a daily job on the backend reads and stores; the cards stay hidden until it has run. At the top of any card the player's own photo takes the place of the initials disc when one of the card's tables has one: an NHL skater's headshot from his shot table (the daily hockey job takes its address from the NHL's feed), a goalie's from his position's rank table, a college player's ESPN picture (`DetailModel.photo`). The disc stays for everyone else, while the picture loads and when it fails.

The gold Team Breakdown button (the website's "Team info") sits at the top right and opens the same sheet as the website: team records, projected lineup, injury report (one team at a time, with a toggle) and team rankings (each side set to Offense Rank or Defense Rank, with a button that swaps them).

Every card has a round **i** that opens an information card: a few short sections on what the card shows, how to read each part and why it matters, with the player, opponent, stat and line of the prop on screen filled in. The text lives in `PropsBag/InfoCards.json`, and the website carries the same text word for word (the backend project's `tests/info_check.py` compares the two), so a change is made in the JSON first and then copied to the page.

Wherever a card names another player (teammates, the opponent's game log, the lineup, the injury report, a hockey club's recent games), the name is a link when that player has props on the board. It opens that player's card on the same stat when there is one, and Back returns to the card it was tapped on. A name is linked only when it matches exactly one player on the board.

For NHL, NBA and NFL props, a tap on a bar of the game chart opens that game's own page: the player's games as a strip of score chips, the result and date, his running total through the game against his season-average pace (with the prop's line dashed), a four-stat picker, a one-sentence summary, a tile for each stat with today's line under it, and both teams' box scores (the basketball bench sits behind Show Bench). A chip opens another of his games. A tap shows the small details bubble at once and the page follows when the server has that game, so a bar with no page behind it (last season, an old head-to-head meeting, another sport) simply keeps the bubble. The page covers this season's games. The lines on the page are today's lines from the board, not the lines offered for that game.

For men's college basketball the card has the pieces the NBA card already had (Recent Trends, Games Played, Teammates, Roster Insights) and five of its own, laid out like the props.cash app's. Beside the hit rate, a **Matchup** tile shows a letter grade in a ring. The grade comes from the opponent's rank, among every Division I team, in what it allows to players at the player's position (guards, forwards or centers) in the prop's stat, read for the side on screen, with the same letter scale as the NBA Matchup Overview. **Pos Rank** places the player's own average among the players at his position. One-tap **Filter By** chips sit on the card: games without a teammate who is missing now, home or away, games against defenses in the same third of the league as tonight's opponent (against his position, and overall), and, behind More, games with at least his usual minutes or shot attempts. Several chips can be on at once, and the bars, hit rates and averages follow. The tile opens the **Matchup page** about the opponent: its banner and last results, a Matchup Overview, what opposing players did in its recent games (with a position menu and a stat menu), its defense ranks overall and at home or away, how rested it is, the prop's prices, and the game's spread, total and moneyline. A tap on a team's banner, on a Past Games chip or on the player's own team name opens the **Team page**, which exists for every Division I team: record and last results, top performers, the team's props on today's board, each player's share of the team's points, rebounds, assists and threes, the team's defense, its rest, and who in the rotation has been missing games. The numbers come from ESPN's public box scores, which a daily job on the backend reads and stores (one small table per team and one for the league); the college pieces stay hidden until it has run, and for a team the tables do not have.

Champions League (UCL) and MLS appear as sport tabs after NHL, with the competition's logo, positions G, D, M and F in the filter sheet, the stat tabs in the order Shots On Target, Shots, Goals, Assists, Goals + Assists, Cards, Fouls, Saves, Offsides, Passes and Tackles (short names SOT, SH, G, AST, G+A, CARD, FOUL, SV, OFF, PASS, TKL), and club logos found by ESPN id in a small league index that is fetched once per session. A prop ESPN has no per-player numbers for (passes, tackles) still shows and opens its card in the no-games state. When the daily soccer job has posted the player's table, the card also gets the player's position beside his name, season windows named as the competition does (26/27, 2026), Recent Trends with the tabs Minutes, Shots, SOT and Assists, Games Played counted over every competitive game his club has played, and a **Filter By** row with Home or Away and the competition of the next game. The Game Filters sheet then shows only the soccer controls: Venue, Competition, and a Stat Filter that draws the chosen stat game by game and keeps the games inside a From and To range; the chips and the sheet are two views of the same settings. Without the tables the card is the plain one, and the rest of what a soccer card does not show (Matchup tile, Pos Rank, Team Breakdown, the game page behind a bar) is left out on purpose.

The prop's screen has a **Game Log** card under Form: every game the player has played this season, newest first, one row for each and one column for each stat the board keeps, with the date and the opponent staying in place while the stat columns slide sideways. Each number sits in a box that is green, yellow or pink by how big it is for that stat (the same cut-offs for every player, less is better for turnovers, interceptions thrown, fouls and cards), and a dash means no number that game. The column of the stat on screen has its name in the accent color, and the table slides just far enough to show it. Ten rows show, and Show More opens the rest. The card is asked for once when a player's screen opens (`/api/gamelog`) and kept while the stat, line or side changes; with no answer, or from a server that does not have the route yet, there is no card. The columns and cut-offs are in `PropsBag/GameLogColumns.json`, shared word for word with the website, and the rules are in `PropsBag/GameLogMath.swift` (Foundation only). Run its check with `swiftc -O -parse-as-library PropsBag/GameLogMath.swift Checks/gamelog_math_check.swift -o /tmp/gamelog_math_check && /tmp/gamelog_math_check`; it runs every case of the website's `tests/gamelog_cases.json`, prints one line per failure and "N checks passed, M failed", and exits non-zero on a failure. The mock answers `/api/gamelog` from the same made-up numbers as `/api/detail` (one basketball player, Ugo Ashby, has gaps on purpose), and `node MockServer/gamelog_check.mjs` proves it.

Under the first card there is an **Also Trending** card: the player's other props for the same game that are on a run, by the same rule as the Hot Streaks list on Market Movers (which now uses the same function). It lists the main line of each stat, other than the one on screen, that went Over or Under in at least 8 of the last 10 games (at least 5 games on file, a game on the line counts for neither side), one per stat, best first, with the best price on the board for that side in the user's odds format and a count such as 9 of 10. Lines priced shorter than about -350 are left out, and alternate lines never appear. A tap on a row shows that prop on that side, like choosing its stat tab, and brings the screen back to the top. With no prop on a run there is no card.

Each piece of information has one home. The lineup and the injury report are only in Team Breakdown, starred props are only under My Picks, and a card does not repeat a number that another card on the same screen already shows.

Titles, tabs, buttons, menu options and field names are in title case ("My Picks", "Team Breakdown"); sentences and notes are written as sentences.

The keyboard goes away the same way on every screen: swipe down anywhere above it. The swipe can start on the text box itself, and it works where there is nothing to scroll, such as a chat channel with no messages. In chat a tap on the messages does it too, and a search list still puts the keyboard away as soon as it is scrolled. Number pads have no Return key, so the screens that use one (Stake, the leaderboard guess, the number rows in Filters, Minimum Minutes, Slip Payouts) show a Done bar above the keyboard. iOS gives an app no say over a swipe that starts on the keys themselves.

The peach look has no gray, black or white of its own: every card is the cream, words are the deep brown or the softer brown, and the rules between rows are the tan. That covers the basketball shot chart (a tan floor, brown lines, and the soft brown where the defense is average), the numbers on the Game Log's colored cells, and the two screens built from the system's form, Settings and Filters, where the headings, footnotes, row values and hints are colored by hand because the system would draw them gray (`themeInk()` in `Theme.swift` does the rest). The website's peach look follows the same rule. The slate look keeps its own grays.

The main card of an NBA, WNBA, NFL or NHL player has a **Filter By** row under its chart: chips for tonight's side (Home or Away), the opponent's rank against his position (`DvP 24th`) and against everybody (`DRank 16th`), and the stat that says how much he plays (`Min 30+`, or for football `Att`, `Car` or `Tgt`); **More** adds tonight's rest group, Wins, Losses and All Filters. A rank chip that is on shows its run of ranks with Strongest, Average and Weakest and a slider for each end. The filters button beside the window bar opens the same filters as a sheet with a section for each: Players (With or W/O a teammate), Games (wins or losses, and by how much), Rest, Opponent, Stat Filters (another of his stats with a least and a most), Secondary Chart (another stat drawn as dots over the bars), Defense vs Position Rank and Overall Defense Rank, with the hit rate of what is left at the top and Reset and View at the bottom. The rules are in `PropsBag/GameFilters.swift` (Foundation only; `swiftc -O -parse-as-library PropsBag/GameFilters.swift Checks/game_filters_check.swift -o /tmp/game_filters_check && /tmp/game_filters_check` prints "all 70 checks passed"), the facts they ask about are gathered in `FilterBy.swift`, and the contract both clients follow is `props-board-site/tests/filters_contract.md`. Football and hockey cards also have Recent Trends (from the Game Log's lists), Games Played, Teammates and Roster Insights once the server answers `/api/nbacard` for them; a server that refuses simply leaves those and the Players section out.

An NHL skater's card also has tabs for **Hits**, **Blocks** and **Face-Off Wins** (centers), always last and in that order. Almost no sportsbook posts a line for them, so the board has no row of them: the numbers come from the Game Log, where the daily hockey job writes them from the NHL's own box scores (columns `HIT`, `BLK` and `FOW`). Such a tab is the player's own: it is tagged `YOUR LINE`, its line starts at the median of his last 20 games and moves half a point a press with a minus and a plus under Over and Under (never under 0.5, kept for that player and stat while the app is open), and every number on the card follows it. It has no My Picks star, no Books and no Line Movement, H2H and last season show a dash (only this season's games are kept), Hits and Blocks keep the Pos Rank and Matchup tiles, and Face-Off Wins, which no table has, gets neither. Opening such a tab asks the server for nothing. When DraftKings does post a blocked-shots line, Blocks is an ordinary prop in the same place. The rules are in `PropsBag/OwnLine.swift`; the contract is `props-board-site/tests/hockey_stats_contract.md`.

### Where the borrowed features came from

- **props.cash**: the L10 chart in each row, DvP rank, matchup grade, edge column, the Market Movers tab, the hockey shot chart, shot outcomes and matchup page, the game page a bar opens, and the college basketball chips, Matchup page and Team page.
- **Outlier**: the parlay sums under My Picks, the insights-style hot streaks, and main or alternate lines.

Left out on purpose: +EV and arbitrage feeds, sharp-book odds, middle betting, real-time alerts and AI summaries. The backend records prices from five retail books every few hours, which is not enough for any of them.

### Not carried over from the website (yet)

- Requesting an account. Do that on the website; the admin can approve it from the app's Dashboard tab.
- Roster-only leagues (WNBA, women's college) and the "+ Roster (not playing)" view.
- On the board's rows, defense-vs-position rank and matchup grade are NBA only. Hockey and college basketball show their grade on the player card instead.

## How it talks to the backend

The app has no backend of its own. It calls the props-board API with the same cookie login as the website (`POST /login`, then `/api/...`).

- The server URL defaults to `https://props-board.pages.dev`. It can be changed under **Server** on the login screen.
- "Save login on this device" stores the username and password in the iOS Keychain. When the server's cookie expires, the app signs in again quietly with them. Logging out clears them.
- Injury reports come from ESPN's public feed, the same one the website reads.
- `GET /api/players?sport=` lists who is on the board, for the player links. A server that does not have the route yet simply gives no links.
- `GET /api/game?sport=&player=&team=&date=&opp=&ha=&w=&n=` answers with the player's game-page table and the game a bar stands for (found by the bar's date label and opponent); `GET /api/game?sport=&id=` answers with one game alone. The backend project's `tests/game_page_contract.md` describes both.

## Run it

1. Open `PropsBag.xcodeproj` in Xcode and run the `PropsBag` scheme on a Simulator or your phone. Or build from the command line:
   ```bash
   xcodebuild -project PropsBag.xcodeproj -scheme PropsBag -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
   ```
2. Log in with your Props board username and password.

### On your iPhone

Plug the phone in, unlock it, and run this from your own Terminal:

```bash
./install-on-iphone.sh
```

It builds, signs, installs and opens the app. Four things on Apple's side can stop it:

- **Sign-in rejected.** The Apple account under Xcode › Settings › Accounts has to be signed in. The script can't ask for a password, so sign in there first.
- **Three-app limit.** A free Apple developer account allows three of your own apps on a phone at once. Delete one from the phone to make room.
- **Not trusted.** The first time, allow the developer on the phone under Settings › General › VPN & Device Management.
- **Seven days.** A free account signs an app for 7 days. When PropsBag stops opening, run the script again.

## Developing without the live site

`MockServer/server.mjs` is a stand-in for the API with made-up players and numbers (Node, no dependencies):

```bash
node MockServer/server.mjs
```

It listens on `http://localhost:8787`. The test account is in `MockServer/seed.json`. Point a Simulator build at it for one launch:

```bash
xcrun simctl launch booted Mr.Tea.PropsBoard -props.serverURL http://localhost:8787
```

The mock's test account is an admin, with sample accounts and sign-up requests behind the Dashboard tab. Start it with `MOCK_ADMIN=0` to log in as an ordinary account instead (no Dashboard tab).

Five test helpers: `GET /__oldcard?on=1` makes `/api/nbacard` refuse football and hockey, as a server from before the Filter By round does (`on=0` puts it back); `GET /__expire` ends every session (of every kind), to test the quiet re-login; `GET /__failwatch?n=1` makes the mock refuse the next star that is saved; `GET /__short?n=1` cuts every game log to that many games, to test a player who has only just come back (`n=0` puts the full logs back); and `GET /__empty` takes every prop off the board, to test an empty list (`/__empty?on=0` puts them back).

The mock has made-up hockey tables too, in the shapes the backend's daily hockey job writes, goals by zone included, and it answers `/api/players`. For development only, `NHL_REAL_DIR=/path/to/a/folder` serves real tables from a folder that job wrote in its dry run (`nhl_shots.py --dry`), and `NHL_REAL_AS="made-up name=real name"` shows a real skater's table on a made-up skater's card. A file in that folder that is a made-up skater's own table (same name and id) lends its photo only, and the table is made fresh, so its dates never fall behind his game log: that is how `props-board-site/devdata/simulator-real-hockey` puts real photos on the Simulator's hockey cards.

Every made-up NHL skater has hits and blocked shots in his game log, and a center has face-off wins; two defensemen have a blocked-shots line, at DraftKings only, as on the real board. A skater's hits and blocks are the same numbers wherever the app shows them (Game Log, shot table, position table, the box score of a past game). `node MockServer/hockey_stats_check.mjs` checks all of that, and the photo-only rule above.

`MockServer/game.mjs` makes up a game page for every bar of every NHL, NBA and NFL player on the mock board, in the shape the backend's jobs write: the bar's number and the page's number always agree. For development only, `GAME_REAL_DIR=/path/to/a/folder` with `GAME_REAL_AS="made-up name=real name;another=another"` shows a job's real game tables (its `--dry` output) under made-up players: that player's bars become the real player's games, and each bar opens its real game.

`MockServer/college.mjs` makes up the college basketball tables in the shape the backend's college job writes: a league index and a table for each team on the mock board (Cornell at Washington is the mock's college game), with a regular who has missed the latest three games on each side. For development only, `COLLEGE_REAL_DIR=/path/to/a/folder` with `COLLEGE_REAL_AS="made-up name=real name@real team key"` serves that job's real tables (its `--dry` output) and shows a real player's season under a made-up player.

`MockServer/movers.mjs` answers `GET /api/movers?sport=<S>` for Market Movers (contract `props-board-site/tests/movers_contract.md`, section 2) for every sport the mock has: Over and Under Performers, Hot and Cold Streaks, the heater, Increased Usage (basketball minutes, hockey ice time as `unit` "toi"), Line and Odds Movement and Most Researched, all COMPUTED by the contract's rules from the board's rows and the made-up game logs, so each number can be checked by hand. Random games leave lists thin, so `plantStories` rewrites the newest games of a few players before the board is built (streaks of different lengths, a heater, performers just past and short of the 10 percent line, ice-time jumps); the line and odds history holds one price for most props and moved lines and prices for a few. Most Researched counts opens of `/api/detail` once per account per prop per day, on top of seeded counts that give Trends moves up, down, none and new. Test helpers: `GET /__movers?empty=1|0` (every list empty, or back) and `GET /__movers?history=1|0` (line and odds movement absent or present) and `GET /__movers?fail=1|0` (while on, `/api/movers` answers 404 `{"error":"Not found"}`, what a server without the route says; the app then shows only its phone-made sections); the mock alone also takes `all=1` (uncapped lists, for the check). To check it, run `node MockServer/movers_check.mjs` (starts the mock on a spare port, recomputes every list from `/api/props` and `/api/detail`, prints the pass and fail counts, exits non-zero on a failure).

`MockServer/posrank.mjs` makes up the five NHL position tables behind the Pos Rank tile and screen (`/api/dvp?sport=nhlrc|nhlrl|nhlrr|nhlrd|nhlrg`, contract `props-board-site/tests/posrank_contract.md`): about 40 to 60 players a position and 25 goalies, every player of the mock board in his own table with the id of his shot table, exact ties, players with 3, 7 and 15 games, players with no last season, a rank missing for one club, games over the next four days, and one player the board spells differently (listed in `al`). The mock's `/api/props` also takes `offset` (at most 500 rows a page). For development only, `NHL_REAL_DIR` serves `dvp_nhlrc.json` ... `dvp_nhlrg.json` from the job's dry run too. To check it, run `node MockServer/posrank_check.mjs` (starts the mock on a spare port, prints the pass and fail counts, exits non-zero on a failure).

The rows of the wrapping chip layout (`PropsBag/FlowRows.swift`, CoreGraphics only; `FlowLayout` uses it to measure and to place, with the same width both times) have a command-line check: `swiftc -O -parse-as-library PropsBag/FlowRows.swift Checks/flow_rows_check.swift -o /tmp/flow_rows_check && /tmp/flow_rows_check`. It also keeps the old arithmetic, to show the fault it guards against: the rows were broken a second time when placing, and a rounding error could put a chip on a row that no height had been reserved for (the shortcut chips ran into the sliders in the Filter By sheet's rank sections on an iPhone 15 Pro Max).

The rules of a tab of the user's own (`PropsBag/OwnLine.swift`, Foundation only: the starting line, the stepper, which stats get a tab and where the tabs sit) have a command-line check with the cases of the website's `tests/hockey_stats_page_test.mjs`: `swiftc -O -parse-as-library PropsBag/OwnLine.swift Checks/own_line_check.swift -o /tmp/own_line_check && /tmp/own_line_check`.

The Pos Rank math (`PropsBag/PosRankMath.swift`, Foundation only) has a command-line check holding the cases of the website's `tests/posrank_test.mjs`: build and run it with `swiftc -O -parse-as-library PropsBag/PosRankMath.swift Checks/posrank_math_check.swift -o /tmp/posrank_math_check && /tmp/posrank_math_check`. It prints one line per failure and "N passed, M failed", and exits non-zero on a failure.

`MockServer/nfl.mjs` makes up the football defense tables behind the football matchup grade, Matchup Overview, Key Defense card, the recent-players list and Target Defenses (`/api/dvp?sport=nfl` and `?sport=nflvs`, contract `props-board-site/tests/nfl_dvp_contract.md`, sections 1 and 2): all 32 clubs with what each defense allowed per game to quarterbacks, running backs, wide receivers and tight ends, six past games a club, the `names` map (real abbreviations and nicknames; two clubs share Los Angeles and two New York, so a city alone is never enough), and the mock board's own football players as the vs rows, with only the stats that mean something for their group. `GET /__dvp?nfl=0` makes both tables absent, as on the live site before the nightly job has posted them (`nfl=1` brings them back; the app keeps a loaded table for a session, so relaunch it after using the helper). To check it, run `node MockServer/nfl_dvp_check.mjs` (starts the mock on a spare port, prints the pass and fail counts and the grade the app should show for one player of each group, exits non-zero on a failure).

`MockServer/soccer.mjs` makes up a Champions League game (Arsenal at Real Betis) and an MLS game (Atlanta United FC at Charlotte FC) with made-up players, their board rows in the stat ids the soccer job's contract names (passes and tackles rows have no numbers behind them), their game logs, and the player tables and league index in the shape the backend's soccer job writes. On each side one player has missed the latest three games, one came on as a substitute several times, and one has a game whose minutes are unknown. `GET /__nosoccer?on=1` makes every soccer table missing, as before the job has run (`on=0` brings them back); the app keeps the tables for a session, so relaunch it after using the helper. For development only, `SOCCER_REAL_DIR=/path/to/a/folder` serves the job's real tables (its `--dry` output) and `SOCCER_REAL_AS="made-up name=table key;another=another key"` shows a real player's table, and his real games as the bars, on a made-up player's card.

The mock can also serve the website's own page, to preview website changes against the same made-up data: start it with `SITE_DIR=/path/to/the/site/folder` and open `http://localhost:8787/__login`, which signs the browser in as the test account and goes to the board.

### The made-up Discord

The mock also has a made-up Discord, for building and testing Discord sign-in and the Discord chat tab with no internet and no real account (`MockServer/discord.mjs`). Every route in the Discord contract works: `/auth/config`, `/auth/discord/start` and `/auth/discord/callback` (the real way, with a state cookie and a one-time code), `POST /auth/app/exchange` (checks a SHA-256 challenge), linking by token or by password, blocking, the password switch, and the chat. Sign-in goes to a local page titled "Mock Discord" with four made-up people as big buttons and a Cancel link. The mock's session cookie is named `pb_auth`, as on the real server.

The four people:

| Person | What they can do |
|---|---|
| Rowan Pike | A normal member and the server's administrator, with the Premium role: sees and posts in all three channels, and always sees a channel whatever its Who Can View limit. |
| Sage Marlow | A member who is timed out, with the Premium and Capper roles: reads everything, cannot post. |
| Indigo Thorne | A member with the Staff role who cannot post in the second channel (picks) and cannot see the third (staff). |
| Wynn Castell | Not in the server: no channels, and the invite link `https://discord.gg/example` to show a Join button. |

The server is called Mock Props Club and has three channels, general and picks (under Community) and staff (under Staff), with a few hundred messages (replies, an image, a file, a bot's embed, reactions, an edited message, a very long one, links, bold, italic and code, mentions, and one sent through the app). A made-up member, Cass Whitfield, posts a short message in general every 20 seconds. Chat pages carry `more` and `oldest`; the second channel (picks) hands out 30 messages a page instead of 50, so a client's paging rule (a short page is not always the start) can be tried. Pictures are small local PNGs at `/__img/<name>.png`, so nothing needs the internet. The seed login is the admin and a password account; `seed.json` also holds a second older password account (under `others`) with three starred picks and a saved filter, to try linking a non-admin.

The server has three roles a Who Can View limit can be set to, highest first: Premium, Capper, Staff (a fourth, Line Bot, is the bot's own role and is never pickable). `GET` and `POST /api/admin/chat/channels` answer `roles` and each channel's `view` and `lost`, `POST` takes the optional `view` patch, and the member routes (`/api/chat/state`, messages, send) hide a limited channel from members who do not hold a picked role (404 `channel`). `GET /__roles?delete=Capper` (a role's name or id) removes a role as if it had been deleted in Discord, so a channel limited to it shows `lost`; `GET /__roles?restore=1` brings every role back.

More test helpers: `GET /__discord?on=0` (or `on=1`) turns Discord sign-in off or on (`/__discord?down=1` makes the callback fail with `discord`); `GET /__discord?setup=refused` (or `swapped`, `reach`, `bothwrong`, `notin`, `nochannels` and more; `ok` puts it back) sets what the Dashboard's Discord Setup check answers; `GET /__discord?blip=2` makes the next two reads of the Dashboard's channel list fail for a moment while the check stays good; `GET /__chat?on=0` (or `on=1`) turns chat off or on; `GET /__chat?down=1` (or `down=0`) makes every chat route answer 502 `{ "error": "discord" }`; `GET /__chat?gap=0` removes the 2-second wait between messages (the default is `gap=2000`); `GET /__passwords?on=0` (or `on=1`) turns password sign-in off or on. By default Discord sign-in, chat and passwords are all on. `GET /__expire` ends every session of every kind.

Messages in general also carry the contract's attachments and links: `links` (link buttons), file `size`, embed `site`, masked links and an angle-bracket address in text, a card with an address but no title, and slow pictures (`/__img/<name>.png?ms=900` answers that much later). `/__img/photo.png?fail=2&k=<any key>` answers 500 to the first two requests with that key and loads after, to try "Tap To Retry".

`MOCK_POST_MS=1500` makes the made-up member post that often instead of every 20 seconds, to stress the list with arriving messages. `GET /__chat?keep=5&ch=picks` leaves a channel with only its newest five messages and `keep=0` empties it, to try the app on a new or quiet server (an empty channel has nothing to scroll, which is where the keyboard used to get stuck). `GET /__seen` lists the chat pictures a client has asked for since the mock started, with how often (`/__seen?clear=1` empties the list): it shows that the app loads a picture only when it is near the screen, and never twice.

To check all of it, run `node MockServer/discord_check.mjs`. It starts the mock on a spare port, walks every route, prints one line per check and the pass and fail counts, stops the mock and exits non-zero if anything failed. It takes about half a minute because it waits once for the 20-second poster.

### The made-up leaderboard and search

`MockServer/leaderboard.mjs` answers the leaderboard contract (`props-board-site/tests/leaderboard_contract.md`, sections 1 to 7 and 10) from made-up data: starring with a typed price (`POST /api/watchlist` takes `price` and answers `counted`, `why`, `price`, `typed`; the list and the record gain `counted`, `price`, `typed`, `pay`, `lk`, `slip`), slips (`POST /api/lb/slip`, `/api/lb/slip/break`), locks (`POST /api/lb/lock`), `GET /api/lb/me`, the day, week and all-time boards (`GET /api/lb?board=day|week|all&date=`), the finale guess (`POST /api/lb/guess`), a person's card (`GET /api/lb/profile?u=`), the admin's slip payouts (`GET` and `POST /api/admin/lb`), `"board": true` in `/auth/config`, and search across every sport (`GET /api/search?q=`).

Thirteen made-up people have three weeks of graded entries, and every number on a board is worked out from those entries by the contract's rules (a single pick wins its pay or loses 1 unit, a daily lock doubles and a Lock Of The Week triples both ways, a slip pays its multiple minus the unit staked), never typed in. Weeks run Tuesday to Monday and days are Central (UTC minus 6 hours). Pictures come from `/__img/avatar-<n>.png`.

| Person | What they are for |
|---|---|
| The test account | Mid-table, with pending counted picks: three more than an hour away, one on a daily lock, one inside the hour (its lock is closed), one whose game has started (it is locked in), and a two-leg slip. It has no picture, to show the initials. |
| Riley Brooks and Alex Rivera | Level on units last week, apart by their biggest single win. |
| Cass Whitfield and Dax Ferrow | Level on everything: a shared rank on every board. |
| Rowan Pike and Lio Brandt | Level on everything but the finale guess: the closer guess ranks first once the finale has a total. |
| Ember Quill | Only pending picks: listed with nothing risked and no ROI. |
| Sage Marlow | A slip that hit, a Lock Of The Day that hit, a run of 13 wins in a row (a full Hot Streak bar). |
| Indigo Thorne | A Lock Of The Week that hit, and today's daily lock still pending. |
| Nova Kessler | A daily lock that lost (locked in), yesterday and today. |
| Jules Okafor | A slip that lost, a typed-price win (35 cents), and a daily lock that pushed. |

The mock also sends the top of each card (`top`: the totals, the three biggest wins with the multiple a slip really paid, and the player, league and team lists), counted from the same entries. Sage Marlow has more than three wins with two slips tied on units (one made at 10x that paid 5x because a leg pushed) and a lock; Wren Calloway has picks in four sports and no wins; Ember Quill has only pending picks. `/__lb/entries?u=<account id>` lists a person's raw entries, so the check can count them again by itself.

Follow and Copy (contract section 10): the card carries `social` (followers, following, copies, follows) and, on someone else's entries that have not started, `copy` and `have`; `POST /api/lb/follow`, `GET /api/lb/follows?u=&kind=followers|following` and `POST /api/lb/copy` answer by the contract's rules and error codes (`on`, `self`, `not found`, `full`, `started`, `unlisted`, `have`). The follows and copies are made-up records (a fixed hash over the thirteen people, never typed-in totals), kept in memory, so they start over when the mock restarts. The test account and Rowan Pike each follow Sage Marlow to begin with and each hold Nova Kessler's first pending pick (the test account in My Picks; Rowan Pike, who signs in through the made-up Discord and keeps an empty My Picks, only on his card), so "Following" and "In My Picks" show at once. Several people have pending picks on lines that are on the board, and Sage Marlow, Riley Brooks and Indigo Thorne a pending slip, so Copy works on them; the older pending picks (Ember Quill's, for one) sit on made-up lines and answer "This line is no longer on the board." Two more test helpers: `/__lb?followcap=<n>` and `/__lb?pickcap=<n>` lower the two limits (500 people followed, 1,000 picks) so `full` can be reached.

`node MockServer/leaderboard_check.mjs` always runs as if it were 11 AM Central (it moves its own clock and its server's through `MockServer/clock.mjs` and `MOCK_SHIFT_MS`), because the mock sets its games from the clock and, started late in the evening, its later games fall on the next day.

The mock has its own clock and its own test helpers (all GET, no login): `/__clock?hours=<n>` sets the leaderboard's clock n hours ahead of real time, so games start and locks close (`/__clock?hours=0` puts it back); `/__lb?finale=open|started|final|none` sets this week's finale (a game that takes guesses, one that has started, one with the final combined score of 221, or none yet); `/__lb?empty=1` empties every board, `/__lb?empty=0` brings them back. The mock's board never drops a game that has started, so starring one after `/__clock` gives the "late" answer. Start the mock with `MOCK_LB_DEMO=0` to leave the test account without the made-up picks (the Discord check does).

`GET /api/search` also answers `games`: up to 12 games on the board whose "Away @ Home" name holds the text, earliest first, each with its distinct prop count (`total` counts players only).

To check all of it, run `node MockServer/leaderboard_check.mjs`. It starts the mock on a spare port, walks every route and every error code, recomputes people's weeks from their entries and compares them with the boards, prints one line per check and the pass and fail counts, stops the mock and exits non-zero if anything failed.

`Checks/` also holds two tools that are not checks: `button_centering.swift` measures how centered the contents of every shape in a screenshot are, and `title_wordmark.swift` makes the title picture on the Props tab (`PropsBagWordmark`) from the badge's own lettering, filled with the bottom bar's leather and trimmed in cream. Each file starts with how to build and run it.

## Project structure

Hand-written project using Xcode's file-system-synchronized group (same approach as VantageIOS): any `.swift` file added under `PropsBag/` is picked up without editing the project file. No package dependencies.

- `PropsBagApp.swift`: app entry, tab bar, login screen, settings
- `Session.swift`, `Keychain.swift`, `ServerConfig.swift`: login state, saved login, server URL
- `APIClient.swift`: every endpoint the app calls
- `Models.swift`: `Decodable` types for the API's JSON, read leniently so an odd field never drops a whole response
- `PropMath.swift`: best price, edge, recent form, matchup grade, and `FilterState` (the filters, the query they build, saved filter sets)
- `BoardModel.swift`, `BoardView.swift`, `PropRowView.swift`, `FilterSheet.swift`: the board
- `DetailModel.swift`, `DetailView.swift`, `DetailCards.swift`: the prop detail screen
- `GameFilters.swift`, `FilterBy.swift`, `FilterByViews.swift`: Filter By on the pro cards (the rules; the facts of each game and the chips; the chip row, the rank run and the sheet)
- `BottomBar.swift`: the app's own bar along the bottom (brown leather, the chosen tab on a pill), the keyboard watcher that hides it, and the back button
- `ShotChart.swift`: the NBA shot chart (court drawing, source buttons, matchup insights)
- `HockeyModels.swift`, `HockeyCards.swift`, `HockeyMatchup.swift`: the NHL shot tables, the Shot Chart and Shot Outcomes cards, and the Matchup page
- `InfoCards.swift`, `InfoCards.json`: the round "i", the information card it opens, and the text of every card
- `PlayerLinks.swift`: matching a name on a card to a player on the board, and opening that player's card
- `CollegeModels.swift`, `CollegeCards.swift`, `CollegeMatchup.swift`, `CollegeTeam.swift`: college basketball (the tables' decoding and every rule worked out from them, the tile, Pos Rank and Filter By chips on the card, the Matchup page, the Team page)
- `SoccerModels.swift`, `SoccerCards.swift`: soccer (the player table and league index's decoding and every rule worked out from them: a game's stats, the tags that tie a bar to a game, the filters, the adapter for Recent Trends and Games Played; the Filter By chips and the soccer controls of the Game Filters sheet)
- `GameModels.swift`, `GamePage.swift`, `GameChart.swift`, `GameBoxScore.swift`: the game page a bar opens (the answer's decoding and the per-sport stat lists, the page, the running-total chart, the box score tables)
- `LeaderboardModels.swift`, `LeaderboardView.swift`, `LeaderboardProfile.swift`, `LeaderboardTop.swift`: the leaderboard (the answers' decoding, the boards, a person's card, and the top of that card: totals, Top Wins, and the player, league and team lists)
- `LeaderboardSocial.swift`: Follow and Copy (the Follow button, the three counters, the pushed list of followers or following, and the short note banner)
- `KeyboardAway.swift`: putting the keyboard away (the swipe-down watcher on the app's window, and the Done bar for number pads)
- `FlowRows.swift`: the row arithmetic of `FlowLayout`, the wrapping chip layout (kept apart from SwiftUI so it can be checked on its own)
- `OwnLine.swift`: the rules of a tab of the user's own on a hockey card (hits, blocked shots, face-off wins); the stepper itself is `OwnLineStepper` in `DetailView.swift`
- `Controls.swift`: the shared toggles, text tabs, rank badges and menu pills (each answers a touch with a dip and a tick of haptic feedback, and slides its marker to the new choice)
- `TeamInfo.swift`: the Team Breakdown button and its sheet (team records, team rankings; the lineup and injury cards are in `DetailCards.swift`)
- `MoversView.swift`: the Movers tab
- `MyPicksView.swift`: the My Picks tab (starred props, their prices, the parlay sums, results) and the one-time carry-over of the old on-device slip
- `AdminView.swift`: the Dashboard tab (admin only)
- `Theme.swift`: the colors (the peach set and the slate set), the card and chip fills with their brown and cream edges, logos
- `RefData.swift`: defense-vs-position tables, team records and rankings, player positions, logos and injuries, fetched once per session
- `Teams.swift`, `Formatting.swift`: league tables, odds and date formatting

Props is a research tool. It doesn't place bets, hold money or connect to a sportsbook.

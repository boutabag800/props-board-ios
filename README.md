# Props (iOS)

Native SwiftUI client for the Props board at `props-board.pages.dev`. It uses the same backend and the same login as the website, laid out for iPhone, with a few features borrowed from props.cash and Outlier.

## What's in it

| Tab | What it does |
|---|---|
| **Props** | The board: sport tabs, games strip (tap a game to filter), stat tabs, search, sort, and a filter sheet with every filter from the website (side: Over, Under, the stronger side, or both sides shown together; hit-rate window, minimums, day, book, team, position, main or alternate lines, line range, odds range, recent form, saved filter sets). A line under the sort controls counts the props on screen ("500 of 963 props shown"); with none, the list's place says "0 Props Shown", why, and offers Reset Filters when filters are what emptied it. |
| **Movers** | Shortlists worked out from one league's main lines: hot streaks, top performers, target defenses (NBA), best prices and players running hot. |
| **My Picks** | The props you star. They are stored with your account, together with the side you starred, and are the same list the website calls its watchlist. The tab shows each pick's prices (tap a book to follow its price), what the picks come to as one parlay (odds, break-even chance, return for a stake), and how past picks turned out. |
| **Dashboard** | The website's admin dashboard, shown only when the admin is logged in: add an account, approve or deny sign-up requests, reset or set a password, remove an account. |
| **Settings** | Account, theme (system, light, dark), odds format. |

The star is the only way to add a pick. Earlier builds had a separate Watchlist tab and a "My picks" slip kept on the phone (the + button); they are one list now. Picks left in the old slip for games still to come are offered once on the My Picks tab, to star or discard.

Each prop row shows the L10 chart, best price, hit rates (L5, L10, L20, season, H2H), implied probability, defense-vs-position rank and matchup grade (NBA), and edge (last-10 average minus the line).

The player card is laid out in two parts. The top stays put: the player's name with his position beside it, a line naming the prop ("A. Northcott - Rebounds + Assists"), the game, a bar that picks which games are counted (H2H, L5, L10, L20, and the two seasons by the year they start in, such as 2026 and 2025) with a button for the game filters (home, away, back-to-back, minutes, defense tier, without a teammate), and one tab for each of the player's props in short capitals (PTS, REB+AST, 3PTM). Everything under it scrolls.

The first card has the numbers for the prop on screen: a switch between the regular line and its alternates, Over or Under, the hit rate of the selected window with the average and median, the hit rate of every other window, and the game-by-game chart. The chart has a scale down its left side with guide lines at round steps, the prop's line marked on that scale, and a light tint showing where a game counts as a hit. Then come form, books, matchup overview, the key defense card, how the opponent has defended the stat, line movement, recent trends, games played and teammate splits. The Form sentence counts the same games as the hit rate above it: the window that is selected, after the game filters. For the NBA the card also has the website's shot chart: the five zones drawn on a half court and coloured by the opponent's defense, with buttons to switch between NBA.com data and ESPN shot data, and the matchup insights under it.

The key defense card ("Key TOR Rebounds + Assists Defense") shows what the opponent allows per game, with its league rank, for the stats behind the prop and then for the other main stats. It has a tab for the team as a whole and one for each position group in the backend's tables (guards, forwards, centers), and opens on the player's own group. Ranks are coloured for the side on screen: green helps it, red works against it. The backend groups players as G, F or C because that is how ESPN's box scores label them, so there are no separate point-guard or power-forward tabs, and it has no first-half or first-quarter numbers.

For NHL skaters the card has three hockey pieces, laid out like the props.cash app's. **Shot Chart** draws the attacking end of the rink with nine zones. It switches between the player's share of his shot attempts from each zone, the opponent's league rank in attempts allowed from it, and an Edge figure that combines the two (40% of how weak the defense is in the zone plus 1.2 times the whole-percent share, the share part capped at .600), over the season, the last 5, 10 or 20 games, or his games against this opponent. A swipe on the rink, or the two dots under it, turns to the **Scoring Chart**: the same three views for goals instead of shot attempts, shown once the backend's tables carry goals by zone. **Shot Outcomes** is a ring chart of how his attempts end (on goal, blocked, missed) beside the average for his position. Its **Matchup Insights** button opens a page about the opponent: conference place, last results, what it allows in shots, points, assists, goals and blocks with its league rank, what opposing skaters did in its last three games, power play against penalty kill, its ranks overall, at home and away, how rested it is, and the prop's prices. Beside the hit rate, a **Matchup** tile shows a letter grade in a ring and opens the same page. The grade comes from the opponent's league rank in what it allows to skaters at the player's position in the prop's stat, read for the side on screen, with the same letter scale as the basketball Matchup Overview. Goalies, and skaters the backend has no table for, get none of these. The numbers come from the NHL's own play-by-play, which a daily job on the backend reads and stores; the cards stay hidden until it has run.

The gold Team Breakdown button (the website's "Team info") sits at the top right and opens the same sheet as the website: team records, projected lineup, injury report (one team at a time, with a toggle) and team rankings (each side set to Offense Rank or Defense Rank, with a button that swaps them).

Every card has a round **i** that opens an information card: a few short sections on what the card shows, how to read each part and why it matters, with the player, opponent, stat and line of the prop on screen filled in. The text lives in `PropsBoard/InfoCards.json`, and the website carries the same text word for word (the backend project's `tests/info_check.py` compares the two), so a change is made in the JSON first and then copied to the page.

Wherever a card names another player (teammates, the opponent's game log, the lineup, the injury report, a hockey club's recent games), the name is a link when that player has props on the board. It opens that player's card on the same stat when there is one, and Back returns to the card it was tapped on. A name is linked only when it matches exactly one player on the board.

For NHL, NBA and NFL props, a tap on a bar of the game chart opens that game's own page: the player's games as a strip of score chips, the result and date, his running total through the game against his season-average pace (with the prop's line dashed), a four-stat picker, a one-sentence summary, a tile for each stat with today's line under it, and both teams' box scores (the basketball bench sits behind Show Bench). A chip opens another of his games. A tap shows the small details bubble at once and the page follows when the server has that game, so a bar with no page behind it (last season, an old head-to-head meeting, another sport) simply keeps the bubble. The page covers this season's games. The lines on the page are today's lines from the board, not the lines offered for that game.

Each piece of information has one home. The lineup and the injury report are only in Team Breakdown, starred props are only under My Picks, and a card does not repeat a number that another card on the same screen already shows.

Titles, tabs, buttons, menu options and field names are in title case ("My Picks", "Team Breakdown"); sentences and notes are written as sentences.

### Where the borrowed features came from

- **props.cash**: the L10 chart in each row, DvP rank, matchup grade, edge column, the Market Movers tab, and the hockey shot chart, shot outcomes and matchup page.
- **Outlier**: the parlay sums under My Picks, the insights-style hot streaks, and main or alternate lines.

Left out on purpose: +EV and arbitrage feeds, sharp-book odds, middle betting, real-time alerts and AI summaries. The backend records prices from five retail books every few hours, which is not enough for any of them.

### Not carried over from the website (yet)

- Requesting an account. Do that on the website; the admin can approve it from the app's Dashboard tab.
- Roster-only leagues (WNBA, women's college) and the "+ Roster (not playing)" view.
- Defense-vs-position rank and matchup grade are NBA only, because that is the only league the backend has those tables for.

## How it talks to the backend

The app has no backend of its own. It calls the props-board API with the same cookie login as the website (`POST /login`, then `/api/...`).

- The server URL defaults to `https://props-board.pages.dev`. It can be changed under **Server** on the login screen.
- "Save login on this device" stores the username and password in the iOS Keychain. When the server's cookie expires, the app signs in again quietly with them. Logging out clears them.
- Injury reports come from ESPN's public feed, the same one the website reads.
- `GET /api/players?sport=` lists who is on the board, for the player links. A server that does not have the route yet simply gives no links.
- `GET /api/game?sport=&player=&team=&date=&opp=&ha=&w=&n=` answers with the player's game-page table and the game a bar stands for (found by the bar's date label and opponent); `GET /api/game?sport=&id=` answers with one game alone. The backend project's `tests/game_page_contract.md` describes both.

## Run it

1. Open `PropsBoard.xcodeproj` in Xcode and run the `PropsBoard` scheme on a Simulator or your phone. Or build from the command line:
   ```bash
   xcodebuild -project PropsBoard.xcodeproj -scheme PropsBoard -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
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
- **Seven days.** A free account signs an app for 7 days. When Props stops opening, run the script again.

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

Four test helpers: `GET /__expire` ends every session, to test the quiet re-login; `GET /__failwatch?n=1` makes the mock refuse the next star that is saved; `GET /__short?n=1` cuts every game log to that many games, to test a player who has only just come back (`n=0` puts the full logs back); and `GET /__empty` takes every prop off the board, to test an empty list (`/__empty?on=0` puts them back).

The mock has made-up hockey tables too, in the shapes the backend's daily hockey job writes, goals by zone included, and it answers `/api/players`. For development only, `NHL_REAL_DIR=/path/to/a/folder` serves real tables from a folder that job wrote in its dry run (`nhl_shots.py --dry`), and `NHL_REAL_AS="made-up name=real name"` shows a real skater's table on a made-up skater's card.

`MockServer/game.mjs` makes up a game page for every bar of every NHL, NBA and NFL player on the mock board, in the shape the backend's jobs write: the bar's number and the page's number always agree. For development only, `GAME_REAL_DIR=/path/to/a/folder` with `GAME_REAL_AS="made-up name=real name;another=another"` shows a job's real game tables (its `--dry` output) under made-up players: that player's bars become the real player's games, and each bar opens its real game.

The mock can also serve the website's own page, to preview website changes against the same made-up data: start it with `SITE_DIR=/path/to/the/site/folder` and open `http://localhost:8787/__login`, which signs the browser in as the test account and goes to the board.

## Project structure

Hand-written project using Xcode's file-system-synchronized group (same approach as VantageIOS): any `.swift` file added under `PropsBoard/` is picked up without editing the project file. No package dependencies.

- `PropsBoardApp.swift`: app entry, tab bar, login screen, settings
- `Session.swift`, `Keychain.swift`, `ServerConfig.swift`: login state, saved login, server URL
- `APIClient.swift`: every endpoint the app calls
- `Models.swift`: `Decodable` types for the API's JSON, read leniently so an odd field never drops a whole response
- `PropMath.swift`: best price, edge, recent form, matchup grade, and `FilterState` (the filters, the query they build, saved filter sets)
- `BoardModel.swift`, `BoardView.swift`, `PropRowView.swift`, `FilterSheet.swift`: the board
- `DetailModel.swift`, `DetailView.swift`, `DetailCards.swift`: the prop detail screen
- `ShotChart.swift`: the NBA shot chart (court drawing, source buttons, matchup insights)
- `HockeyModels.swift`, `HockeyCards.swift`, `HockeyMatchup.swift`: the NHL shot tables, the Shot Chart and Shot Outcomes cards, and the Matchup page
- `InfoCards.swift`, `InfoCards.json`: the round "i", the information card it opens, and the text of every card
- `PlayerLinks.swift`: matching a name on a card to a player on the board, and opening that player's card
- `GameModels.swift`, `GamePage.swift`, `GameChart.swift`, `GameBoxScore.swift`: the game page a bar opens (the answer's decoding and the per-sport stat lists, the page, the running-total chart, the box score tables)
- `Controls.swift`: the shared toggles, text tabs, rank badges and menu pills (each answers a touch with a dip and a tick of haptic feedback, and slides its marker to the new choice)
- `TeamInfo.swift`: the Team Breakdown button and its sheet (team records, team rankings; the lineup and injury cards are in `DetailCards.swift`)
- `MoversView.swift`: the Movers tab
- `MyPicksView.swift`: the My Picks tab (starred props, their prices, the parlay sums, results) and the one-time carry-over of the old on-device slip
- `AdminView.swift`: the Dashboard tab (admin only)
- `RefData.swift`: defense-vs-position tables, team records and rankings, player positions, logos and injuries, fetched once per session
- `Teams.swift`, `Formatting.swift`, `Theme.swift`: league tables, odds and date formatting, colours

Props is a research tool. It doesn't place bets, hold money or connect to a sportsbook.

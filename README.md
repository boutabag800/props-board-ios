# Props (iOS)

Native SwiftUI client for the Props board at `props-board.pages.dev`. It uses the same backend and the same login as the website, laid out for iPhone, with a few features borrowed from props.cash and Outlier.

## What's in it

| Tab | What it does |
|---|---|
| **Props** | The board: sport tabs, games strip (tap a game to filter), stat tabs, search, sort, and a filter sheet with every filter from the website (side, hit-rate window, minimums, day, book, team, position, main or alternate lines, line range, odds range, recent form, watchlist only, saved filter sets). |
| **Movers** | Shortlists worked out from one league's main lines: hot streaks, top performers, target defenses (NBA), best prices and players running hot. |
| **Watchlist** | Starred props, stored with your account (the same list as the website), and how past picks turned out. |
| **My picks** | A slip kept on this device: collect props, choose which book's price to track, see the combined parlay odds, break-even chance and return. |
| **Settings** | Account, theme (system, light, dark), odds format. |

Each prop row shows the L10 chart, best price, hit rates (L5, L10, L20, season, H2H), implied probability, defense-vs-position rank and matchup grade (NBA), and edge (last-10 average minus the line).

The detail screen has the game-log chart with H2H, L5, L10, L20, season and last-season windows, Over and Under, game filters (home, away, back-to-back, minutes, defense tier, without a teammate), books, form, matchup overview, how the opponent has defended the stat, line movement, shot zones, recent trends, games played, teammate splits, injuries and projected lineups.

### Where the borrowed features came from

- **props.cash**: the L10 chart in each row, DvP rank, matchup grade, edge column and the Market Movers tab.
- **Outlier**: "My picks", the insights-style hot streaks, and main or alternate lines.

Left out on purpose: +EV and arbitrage feeds, sharp-book odds, middle betting, real-time alerts and AI summaries. The backend records prices from five retail books every few hours, which is not enough for any of them.

### Not carried over from the website (yet)

- Requesting an account and the admin tools. Do those on the website.
- Roster-only leagues (WNBA, women's college) and the "+ Roster (not playing)" view.
- The shot chart is a list of zones, not a drawn court.
- The team-info sheet (records by division and period, team rankings).
- Defense-vs-position rank and matchup grade are NBA only, because that is the only league the backend has those tables for.

## How it talks to the backend

The app has no backend of its own. It calls the props-board API with the same cookie login as the website (`POST /login`, then `/api/...`).

- The server URL defaults to `https://props-board.pages.dev`. It can be changed under **Server** on the login screen.
- "Save login on this device" stores the username and password in the iOS Keychain. When the server's cookie expires, the app signs in again quietly with them. Logging out clears them.
- Injury reports come from ESPN's public feed, the same one the website reads.

## Run it

1. Open `PropsBoard.xcodeproj` in Xcode and run the `PropsBoard` scheme on a Simulator or your phone. Or build from the command line:
   ```bash
   xcodebuild -project PropsBoard.xcodeproj -scheme PropsBoard -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
   ```
2. Log in with your Props board username and password.

## Developing without the live site

`MockServer/server.mjs` is a stand-in for the API with made-up players and numbers (Node, no dependencies):

```bash
node MockServer/server.mjs
```

It listens on `http://localhost:8787`. The test account is in `MockServer/seed.json`. Point a Simulator build at it for one launch:

```bash
xcrun simctl launch booted Mr.Tea.PropsBoard -props.serverURL http://localhost:8787
```

`GET /__expire` on the mock ends every session, to test the quiet re-login.

## Project structure

Hand-written project using Xcode's file-system-synchronized group (same approach as VantageIOS): any `.swift` file added under `PropsBoard/` is picked up without editing the project file. No package dependencies.

- `PropsBoardApp.swift`: app entry, tab bar, login screen, settings
- `Session.swift`, `Keychain.swift`, `ServerConfig.swift`: login state, saved login, server URL
- `APIClient.swift`: every endpoint the app calls
- `Models.swift`: `Decodable` types for the API's JSON, read leniently so an odd field never drops a whole response
- `PropMath.swift`: best price, edge, recent form, matchup grade, and `FilterState` (the filters, the query they build, saved filter sets)
- `BoardModel.swift`, `BoardView.swift`, `PropRowView.swift`, `FilterSheet.swift`: the board
- `DetailModel.swift`, `DetailView.swift`, `DetailCards.swift`: the prop detail screen
- `MoversView.swift`, `WatchlistView.swift`, `SlipStore.swift`, `SlipView.swift`: the other tabs
- `RefData.swift`: defense-vs-position tables, player positions, logos and injuries, fetched once per session
- `Teams.swift`, `Formatting.swift`, `Theme.swift`: league tables, odds and date formatting, colours

Props is a research tool. It doesn't place bets, hold money or connect to a sportsbook.

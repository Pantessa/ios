# Pantessa for iPhone

A small native app (SwiftUI) with two jobs: **check charts** and **watch link progress**.
It reads the JSON routes of https://www.pantessa.com.

- **Switch off** (every Release build, and Debug in a simulator by default): the app cannot sign, trade or
  move money. Connecting an account gives it a token that reads, and writes one thing only: a
  message in a market's open chat (see "Chat"). A chart's "Trade X on
  pantessa.com" hands the trade to the site, where the visitor's own wallet signs.
- **Switch on** (Debug builds only: the default on a real iPhone, `-wallet YES` in a simulator): a wallet inside the app (Coinbase's
  embedded wallet, `CDPCore`) can sign, and ETH's chart opens a spot-swap sheet (ETH, WETH,
  USDC, USDbC and DAI on Base, through Uniswap). A fourth tab, **Wallet**, shows what the wallet holds and can send
  and receive ETH and USDC on Base. Every send is checked by the app and confirmed with Face ID.
  **Ask**, one typed sentence, opens a trade, a send or a screen, and can be reached from the
  Home Screen, Siri and a link. See "The account flow and the wallet switch", "The trade
  sheet", "The Wallet tab and Send", "Ask" and "Reach".

Started 2026-11-19. Version 1.0 (build 1). iPhone only, portrait, iOS 17 and later.

## What is in it

| Tab | What it does | Reads |
|---|---|---|
| **Markets** | Watchlist, Stocks, Crypto, Perps. Search. Live price and day change, refreshed every 20 seconds. | `GET /api/quotes`, `GET /api/markets/viz/sparks` |
| **Chart** (tap a market) | Candles at 1m, 15m, 1H, 4H, 1D. Scroll sideways. Press and hold to read one candle. Star to watch. Share. "Trade X on pantessa.com" (the hand-off; with the switch on, ETH shows "Trade ETH" instead, the in-app sheet, and a market the wallet holds has a "You hold" row under the chart). | `GET /api/charts/candles` |
| **Chat** (the speech-bubble icon in a chart's bar) | That market's open room, the same one as `pantessa.com/t/<SYMBOL>?tab=chat`. Anyone reads it, logged in or not. A connected account writes one line of up to 500 characters and can take its own message down. Read again every 2 seconds while open. | `GET /api/symbol-chat`, `POST` and `DELETE /api/app/chat` |
| **Wallet** (switch on only) | The total in dollars, Send and Receive, and every holding on every chain the site covers, richest first. A holding opens its own page: send it, swap it, see its chart, or move it on pantessa.com. Small balances and the activity list are one tap away. Send: ETH or USDC on Base to an address, checked by the app and confirmed with Face ID. | `GET /api/wallet`, Base RPC |
| **Apps** (switch on only; one row on the Wallet tab) | The apps a wallet uses through Pantessa: Uniswap, CoW Swap, Aave, Morpho, Lido, Hyperliquid, Robinhood Chain, NEAR Intents, OpenSea, Snapshot. A picker switches each on or off. An app's page shows what the wallet holds there and the sentences the site offers for it; a sentence is typed into Ask. It reads; nothing in it builds or signs. | `POST /api/splash` |
| **Ask** (switch on only; an icon at the top right of every tab, of a chart and of a holding's page) | One typed sentence, read back under the field before Go. "Swap $1.32 worth of ETH to USDC on base" opens the trade sheet on its review; "send 5 USDC to 0x…" opens the send sheet on its review; "show me BTC" or "receive" opens that screen; anything else is offered to pantessa.com with the words typed in. | `GET /api/quotes` |
| **Links** | Signed out: the public board, and the door to connect (sign in, or pair with a computer). Connected: earnings, the funnel across all links (opened, connected, built, signed, settled), signed volume by week, and each link's own progress. | `GET /api/links/board`, `GET /api/intent-links`, `GET /api/intent-links/handle`, `/api/app/token`, `/api/app/me` |
| **About** | The account row (the same flow) and Sign out, contact, privacy, terms, version. Debug: the wallet switch and the wallet diagnostics. | |
| **"Called it"** (from a chart, or a link) | One X account's calls on one market, judged by what the price did next: called it, missed, no real move, too early to say. | `GET /api/x/record`, `GET /api/x/handles` |

The look is TESSERA (Pantessa = pan + tessera): black ground, flat fills, the cut-corner
tile, Fraunces / Geist / Geist Mono, and tiles that drop and lock (`Pantessa/Kit/`). The tab
bar is the system one with our own cut-tile glyphs (`App/TabBarLook.swift`) and Geist labels.

**Launch.** iOS shows the Cut P on black (`UILaunchScreen`). The app's first frame draws the
same mark at the same size and place (128 pt, centred in the safe area), a ring of 16 tiles
drops in around it (locked by ~0.65 s) and the whole layer fades in 0.2 s. It never takes a
tap, the screens load underneath from the first frame, and it does not play again on
returning from the background. Skipped with Reduce Motion (`Kit/LaunchMosaic.swift`).

**First run** (`Pantessa/Onboarding/`). With no link: the stepped flow (`StepsView.swift`,
logic in `StepsLogic.swift`). 1 Welcome: the Cut P, "The live market you can act on.", a
mosaic that assembles once, "Get started" or "I already have an account" (jumps to 3).
2 Pick what you follow: the live tiles and tray of the old flow A, "Continue" or "Skip"
(keeps the starter list). 3 Create an account or log in, only when this iPhone is not
connected: THE account flow (`Account/AccountFlow.swift`, see "The account flow and the
wallet switch" below), and "Not now". It moves on by itself once connected. 4 You're set: the picked
tiles and "Connected as 0x…" or "Browsing without an account"; skipped when nothing was
picked and no account. A tile indicator at the top counts only the steps shown. Steps
are NavigationStack pages (system slide, back button, edge swipe; a cut with Reduce
Motion). The step and the picks are saved in UserDefaults (`onboarding.steps.v1`), so a
relaunch resumes where it was; finishing sets `onboarding.done.v1`.
Opened by a link: flow C, the
linked chart or record full screen, then a quiet "Keep SYM on your watchlist" card (on an
untouched starter list the market goes first; otherwise last). The older flows A ("Pick
what you want to follow", one screen) and B ("Bring your account") are reachable in debug
builds with `-onboarding a|b`.
A person who finished or skipped once (any flow, old or new) never sees a flow again.

### Links into the app

| Link | Opens |
|---|---|
| `pantessa://t/<SYMBOL>` | that market's chart |
| `pantessa://x/<handle>/<SYMBOL>` | that account's "Called it" record on that market |
| `pantessa://connect?…`, `pantessa://pair?code=…` | the account (sign-in return, pair), unchanged |
| `pantessa://ask?q=<sentence>`, `pantessa://ask` | Debug builds with the switch on only: the Ask prompt with the words typed in (or empty). It types; it never runs them. See "Reach" |
| anything else | nothing visible |

`MarketLink` (`Onboarding/OnboardingLogic.swift`) also parses `https://www.pantessa.com/t/<SYMBOL>`
and `/x/<handle>/<SYMBOL>` (and bare `pantessa.com`): that is what universal links will deliver.
They are **not switched on**: that needs the Associated Domains entitlement (a paid Apple
developer team) and an `apple-app-site-association` file on the site. `PantessaTests/DeepLinkTests.swift`
pins every case.

## Run it

Open `Pantessa.xcodeproj` in Xcode and press Run. One package: Coinbase's `cdp-swift`
0.1.1 (product `CDPCore`), used only with the wallet switch on. It is still linked into a
Release build, and it is most of the app's size (see "Before the App Store").

From a terminal (this Mac's selected toolchain is the command-line tools, so point at Xcode):

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project Pantessa.xcodeproj -scheme Pantessa \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

That runs the unit tests (734 on 2026-12-01: decoding against saved real
responses, number formatting, the market list, connecting (PKCE, pair codes, `pantessa://`
links, sign out, 401), the wallet against a `MockSigner`, every check the trade and send
guards make, the Ask reader, the ask link, the chart's maths) and the UI tests (109 in 16
classes on 2026-12-01): the live-site tests, the account flow's doors and sign-out
(`OneFlowUITests`), the trade and send demos, the Wallet tab, Ask, the chart, the Home Screen
action and the Shortcuts app (`ReachUITests`), the paths that cross screens
(`CrossScreenUITests`), 4 connect flows that are skipped unless a local server is named (see
"Trying it against a local server") and the Release check below, skipped unless asked for.

Several simulators are often booted on this Mac. Name yours by its UDID
(`-destination "platform=iOS Simulator,id=<udid>"`, `DEVICE=<udid> Scripts/shot.sh …`), never
`booted`: a build installed on the wrong simulator spoils whatever is running there.
The chart tests and most Markets tests read the live site. `ReachUITests` drives Springboard
and the Shortcuts app, which are slow on a simulator that was just made.
Two tests launch with `-wallet YES` and no stand-in, which starts the real Coinbase kit in the
simulator (nobody is signed in): one in `OneFlowUITests` and
`WalletSpikeUITests.testBadEmailIsRefusedWithReadableError`. Add
`-skip-testing:PantessaUITests/WalletSpikeUITests` unless you mean to start it.

`ReleaseShapeUITests` checks a Release build (read-only promise, hand-off, no trade button).
It is skipped unless `TEST_RUNNER_RELEASE_CHECK=1`; the unit tests do not build in Release,
so run it from a Debug `build-for-testing` whose `.xctestrun` has `UITargetAppPath` pointed
at the Release `Pantessa.app`, with `xcodebuild test-without-building -xctestrun …`.
Point every `__TESTROOT__/Debug-iphonesimulator/Pantessa.app` in that copy at the Release app
(`UITargetAppPath`, `DependentProductPaths`, `TestHostPath`), not only `UITargetAppPath`: with
only that one changed the Debug app was installed and the test failed on the debug switch
(lane finish, 2026-11-30). `Scripts/release-shape.sh <udid> [debug derived data] [release
derived data]` does exactly this, and leaves the Release app on that simulator.

`Scripts/release-proof.sh <Release Pantessa.app> <Debug Pantessa.app>` is the other half of
the Release promise: for about fifty phrases, identifiers and launch arguments and thirty-odd
types of the Debug-only screens (the trade sheet, the Wallet tab, Send, Ask, Reach, the demos)
it counts hits in both builds, and a line passes only when the Debug build has the thing and
the Release build does not. It says what it cannot prove: the wallet's core (`AppWallet`,
`SwapExecutor`, `SendHold`, `MockSigner`, `AppRouter`) is compiled into Release and switched
off by `Features.wallet`.

### Screenshots and debug launch arguments

Debug builds accept launch arguments (`Pantessa/Support/DebugLaunch.swift`). None of it
is compiled into a Release build.

```sh
Scripts/shot.sh out.png -chart BTC                      # open a chart
Scripts/shot.sh out.png -section stocks                 # Markets on a section
Scripts/shot.sh out.png -tab links -demoLinks YES       # connected Links with sample numbers
Scripts/shot.sh out.png -tab links -demoLinks YES -link aapl-12
Scripts/shot.sh out.png -called dcinvestor/ETH          # a "Called it" record
Scripts/shot.sh out.png -open pantessa://x/dcinvestor/ETH   # route a link exactly as iOS would
Scripts/shot.sh out.png -resetOnboarding YES            # first run again (the stepped flow)
Scripts/shot.sh out.png -resetOnboarding YES -onboarding b   # steps|a|b|c|off: pick the first-run flow
Scripts/shot.sh out.png -resetOnboarding YES -onboardingStep 3   # open the steps at 1|2|3|4
Scripts/shot.sh out.png -resetOnboarding YES -onboardingStep 4 -pickTiles ETH,SOL -onboardingConnected YES
Scripts/shot.sh out.png -resetOnboarding YES -onboardingStep 3 -onboardingAccountState waiting   # |finishing|cancelled|failed
Scripts/shot.sh out.png -resetOnboarding YES -onboardingNext 2.5 -slowMotion 0.1   # press the primary once, slowed
Scripts/shot.sh out.png -resetOnboarding YES -pickTiles ETH,SOL -pickDone YES   # A, tapped through
Scripts/shot.sh out.png -arrive ETH -arriveKeep YES -arriveLeave YES   # C: keep, close, back on Markets
Scripts/shot.sh out.png -kitGallery YES                 # the TESSERA kit gallery
```

Every launch argument (Debug only, `Support/DebugLaunch.swift` and the files it names):

| Argument | Does |
|---|---|
| `-tab markets\|wallet\|links\|about` | open on that tab (`wallet` only with the switch on) |
| `-chart SYM`, `-section stocks\|crypto\|perps`, `-search text` | open a chart, a Markets section, a search |
| `-chartScroll bottom\|controls`, `-scrollBottom YES`, `-kitScroll id` | scroll for a screenshot: `bottom` is the foot of the chart page, `controls` stops one short scroll down, at the study chips (`-holdCandle` is gone: use `-chartCrosshair N`, see "Chart") |
| `-called handle/SYM`, `-open <url>`, `-arrive SYM`, `-arriveKeep YES`, `-arriveLeave YES` | "Called it", a link, flow C |
| `-onboarding steps\|a\|b\|c\|off`, `-resetOnboarding YES`, `-onboardingStep 1-4`, `-pickTiles A,B`, `-pickDone YES`, `-onboardingConnected YES`, `-onboardingAccountState …`, `-onboardingNext s`, `-slowMotion f` | first run |
| `-skipLaunch YES` | no launch mosaic |
| `-kitGallery YES` | the kit gallery |
| `-demoLinks YES`, `-link slug` | a connected sample account and its links (talks to nothing) |
| `-resetAccount YES`, `-accountRemoved YES`, `-confirmSignOut YES` | signed out; the removed notice; the sign-out question open |
| `-accountFlow manual\|links\|reconnect\|trade\|firstrun`, `-accountFlowState waiting\|finishing\|closed\|failed\|connected` | the flow for a reason, in a state |
| `-connectScreen pair\|key`, `-typedCode ABCD2`, `-connectSheet YES` | the pair and key screens; the old name of `-accountFlow manual` |
| `-apiBase http://localhost:PORT`, `-pairCode XXXX-XXXX` | a local server; pair on launch |
| `-wallet YES\|NO` | THE switch, for this launch (About → Debug keeps it, UserDefaults `features.wallet`). Default: on on a real iPhone, off in a simulator |
| `-accountFlowNative email\|code\|working\|notallowed\|attestation\|mfa\|offline\|closed\|ready\|differentwallet`, `-openDetails YES` | the in-app sign-in's states (a stand-in, talks to nothing) |
| `-walletPreview ready\|mfa\|signedout`, `-walletBalances sample\|error\|empty`, `-walletScreen card\|receive\|methods` (on the Wallet tab: `receive\|activity`) | the wallet screens and the Wallet tab (stand-ins) |
| `-walletPlace receive\|activity\|apps\|send\|send:ETH\|holding:<row id>` | with `-tab wallet`: ask the router for that place on the Wallet tab, as another screen would. A row id is `<chain id>:<token address>:<symbol>`, for example `holding:8453:0x0000000000000000000000000000000000000000:ETH` |
| `-walletSent YES` | with `-walletBalances sample`: the Wallet tab as it is right after a send of 5 USDC. Nothing is sent |
| `-appsDemo sample\|empty\|error`, `-appsOn uniswap,aave\|none`, `-appsOpen aave` | the Apps screen's read without the network (a `-walletPreview` run gets `sample` by itself and never reads the site); which apps are on; open on one app's page. With `-tab wallet -walletPlace apps` |
| `-ask "<sentence>"`, `-askGo YES` | open the Ask prompt with a sentence typed in; run it. With `-tradeDemo entry` or `-sendDemo entry` the sheet it opens is the demo one |
| `-askRoute "<sentence>"`, `-askRouteAfter 5` | half a second (or that many seconds) after the first Ask icon is on screen, ask the router to open the prompt with those words. They are typed in, not run. `-askRoute ""` opens it empty |
| `-askContext market:AAPL` · `holding:USDC:42161` | the same request, as if from that chart or that holding |
| `-askRecents "Show me BTC\|Buy $10 of AAPL"` · `none` | the prompt's recent sentences for this launch only; the phone's own list is neither read nor written. UI tests pass `none` |
| `-askPaste "<text>"` | one second after the prompt opens, set the field in one change, as a paste does. Write a line break as the two characters `\n` |
| `-reachProbe YES` | two invisible accessibility elements on the root that read the last Ask request and the last chart the router was given (UI tests of the ask link, the Home Screen action and the intents) |
| `-sendDemo entry\|review\|done\|checksum\|nogas\|toomuch\|unconfirmed\|unknown\|rejected` | with `-tab wallet`: the send sheet in a state, with `MockSigner`, made-up balances and the "Demo, nothing is sent" band. The Wallet tab opens it by itself the first time it appears, so a test that reaches the tab another way closes that sheet first |
| `-tradeDemo entry\|review\|signing\|done\|blocked\|failed\|reconfirm\|unconfirmed\|unknown\|noprice\|shape\|mismatch\|held\|waiting\|sellexact` | the trade sheet in a state, with `MockSigner` and the "Demo, nothing is sent" band. `waiting`: step 1 confirmed and Base silent, so Close and the swipe are off. `sellexact`: the form on exactly 0.001 ETH. With `-chart ETH` the chart opens it by itself |
| `-walletSpike YES` | wallet diagnostics (real Coinbase calls on tap) |

Every wallet, Ask and Reach argument needs `-wallet YES`, and in a simulator `-wallet YES`
goes with `-walletPreview ready|mfa|signedout`: without it the app starts the real Coinbase
client.

`shot.sh` adds `-skipLaunch YES` (no launch mosaic over the shot) unless `LAUNCH=1`.
`xcrun simctl openurl` also works for links, but iOS first shows its own "Open in
Pantessa?" prompt, which a script cannot press; `-open` runs the same router.

`AppStore/screenshots/` holds five 1320 x 2868 captures (the 6.9 inch size App Store
Connect asks for). **Two of them show made-up sample numbers** (the file names say so).
Replace them with real ones, or decide that sample numbers are fine, before uploading.

## Chart

The chart screen (`Pantessa/Chart/`) is our own engine on SwiftUI `Canvas` (not Swift Charts),
built by squad ios-chart on 2026-11-30. It draws only the candles on screen.

### What a finger does

| Touch | Result |
|---|---|
| One finger, mostly sideways | pans, with inertia and a rubber band at both ends. A vertical drag scrolls the page. |
| Two fingers apart / together | zoom around the pinch centre, 12 to 240 candles |
| Hold still 0.22 s | crosshair: the header becomes that candle's time, change, volume and O H L C; a tick per candle as you drag |
| Keep holding about 0.4 s more, lift without moving | the price card for that price: keep it as a level, measure from it, trade |
| Two-finger tap | a measure starts there; hold and drag to place its end |
| Tap a flag, or a level's tag on the price axis | a call's card (or a stack's list), or the level's card |
| Hold a level's tag 0.12 s and drag | moves the level; it snaps to nearby highs, lows and round numbers, with a tick |
| Double-tap | back to the latest candles |
| Expand button (in the chart's bar) | full screen in portrait, with the same gestures (no landscape) |

With Reduce Motion: no inertia, no rubber band, no candle entrance, no outcome-region growth, no
level draw-in, no animated page scroll to a card; positions jump (checked on a recording, 2026-11-30).
VoiceOver's scrub (two-finger Z) closes the card under the chart and dismisses the crossing banner.

### What the chart shows

- **At rest**: the price line, the chart and the timeframe row, on every phone, and nothing
  else. The study chips and the calls row are whole, one short scroll down; the home
  indicator's strip under the timeframes is left empty. The chart's height is worked out from
  what is really on screen (the price line, the gaps, the timeframe row's own measured height,
  so it follows the text size), in `ChartScreen.chartHeight`.
- **The bar**: back, the symbol and name, then three icons. Switch off: full screen, watch,
  Share. Switch on: full screen, watch, Ask (`AskButton(context: .market(…), compact: true)`),
  and Share moves to the foot of the page ("Share this chart"). On a bar too narrow for both
  the title keeps the symbol and drops the name whole.
- **The day's change** beside the price keeps the price's own decimals
  (`Format.signedPrice(_:beside:)`): "+$0.20" beside "$9.22", "+$0.0225" beside "$0.9546". A
  change too small to show reads "$0.00" with no sign.
- **What is yours** (switch on only, `Chart/Screen/ChartHolding.swift`). When the wallet holds
  this market, one row among the day's numbers under the chart: "You hold" and the amount, in
  violet. A tap opens that holding's page on the Wallet tab. Held on several chains it reads
  "You hold on 2 chains", adds the amounts up and opens the Wallet tab, which lists them. Not
  held: no row. A holding is counted only when the site priced it and that value agrees with
  this chart's price (anyone can send a wallet a token named "ETH"). Nothing is added at rest.
- **No sentence above the chart.** "The read" (one sentence computed from the candles, such
  as "ETH is up 2%…") was taken off every chart on 2026-12-01: it crowded the screen. Its code
  (`Chart/Read/`) and tests remain, and `-readDemo YES` still opens it alone.
- **Public calls ("Called it")**: an account's posts about this market, pinned on the candle
  where each was posted, judged by what the price did next: called it (green), missed (red),
  no real move or too early (neutral). The rules: a miss is drawn as large as a hit; the card
  always shows the account's whole tally beside the call; the post's words are never rewritten;
  chips are in handle order, never ranked by who was right; a chip shows its tally only once
  that record has loaded (the accounts route's `calls` count is a different number and is never
  shown). Several calls on one spot are one flag with a count.
- **Levels and the measure**: up to 12 kept prices per market (saved on the phone), each a line
  with its price in a tag on the price axis and its distance from the price. A level close to
  the live price keeps its tag: it steps just clear of the last-price tag, above it for a level
  over the price and under it for one below (`LevelMath.tagCenter`), while its line stays on
  the level's true price. The tag is the
  target: tap for the card (move with − / +, remove), hold and drag to move it. Its target is a
  `ChartMark` with `anchor: .trailingEdge`, pinned to the plot's right edge in points, so it
  holds still while the candles pan; it does not exist before the first viewport, nor while the
  level is off the visible range. Off-range levels show as one small tag at the top or bottom of
  the axis (nearest price, "+n" for more on that side). When the live price crosses one, the tag fills and a banner says so (only while the
  app is open). The measure reads change, percent, candles and time (for stocks, trading time
  and calendar time when they differ).
- **Studies**: MA 20, MA 50, MA 200, VWAP (UTC day) on the price; VOL and RSI 14 as panes. Six,
  fixed parameters, saved per app. A study that needs more candles than the chart holds says so
  in the legend.
- **Log scale**: the LOG chip; saved per app.
- **History**: the first load holds 380 candles (200 warm-up + the 180 window) so MA 200 draws
  at once. Panning to the left edge loads older pages (600 candles each) up to 3,000. Limits
  seen on 2026-11-30: crypto 1h reaches back months (to the cap); AAPL 1d ends at 2021-11-30
  (1,254 candles); stock 15m holds about a week (244 candles); stocks have no 1m. The left edge
  says why it stops.
- **Live**: the quote every 20 s; candles every 20 s (1m), 45 s (15m) or 60 s (1h, 4h, 1d).
  A failing route waits longer each time (doubling, at most 5 minutes). A series read in
  the last poll interval is shown from memory when you come back to it. After the app sleeps
  past the window, the chart reloads the series (never splices a hole) and drops the
  crosshair, an open measure and the price card.

### Debug launch arguments that work on the real chart screen

Start with `-onboarding off -skipLaunch YES -chart ETH` (any symbol), then add:

| Argument | Does |
|---|---|
| `-chart.timeframe 1m\|15m\|1h\|4h\|1d` | the timeframe |
| `-chartZoom 12...240`, `-chartScrollTo i`, `-chartCrosshair i` (negative counts from the end) | zoom, left edge, a held candle |
| `-chartHistoryPages n` (≤ 8) | read n older pages before the first frame; logs `[history]` to `tmp/chart-history.log` |
| `-studies ma20,ma50,ma200,vwap,vol,rsi` or `none` | studies on (not saved) |
| `-chartCalls handle`, `-chartCall hit\|miss\|stack\|<postId>` | pin an account's calls; select one |
| `-levels 1600,1650` or `none`, `-pricePress p`, `-levelsMove YES`, `-levelsListOpen YES` | levels (`none` clears the kept ones, so a test does not depend on the simulator's past); the price card; its move state; the list |
| `-chartScroll controls\|bottom` | one short scroll down, at the study chips; the foot of the page ("You hold", the trade button, Share) |
| `-levelsKeepAt p` | 1.5 s after the chart settles, keep a level at p (to watch it draw in) |
| `-measure i0,p0,i1,p1`, `-crossPrice p` | a measure; a fake crossing |
| `-chartExpand YES` | full screen |
| `-chartChat YES`, `-chatDemo sample\|writer\|empty` | open the market's chat sheet; show it on fixed sample messages that talk to nothing (`writer`: as a connected account sees it) |
| `-chartFPS YES` | frame meter on the chart; half-second lines in `tmp/chart-fps.log`, compose time in `tmp/chart-compose.log` |
| `-chartSyntheticPan YES` | ten display-link-driven pans (frame study without touch) |
| `-chartProbes YES` | an invisible accessibility element on a call flag (UI tests) |

Harnesses (cover the app, NOT the real screen): `-chartDemo layers`, `-studiesDemo YES`,
`-callsDemo YES`, `-levelsDemo YES`, `-historyDemo YES`, `-readDemo YES`,
`-readFixture flat|giant|closed|…` (opens the read harness on one edge case). `-holdCandle` is
gone; use `-chartCrosshair`.

### Constants to tune on a real phone

| Constant | Now | Where |
|---|---|---|
| Crosshair hold | 0.22 s | `Chart/Engine/ChartGestures.swift` |
| Armed press (to the price card) | +0.38 s, 8 pt slop | `ChartGestures.swift`, `ChartEngine.crossBegan` |
| Level flag drag hold | 0.12 s, 10 pt | `ChartGestureLayer.markDragHold` in `ChartGestures.swift` |
| Sideways bias (pan vs page scroll) | 1.2 | `ChartGestures.swift` `gestureRecognizerShouldBegin` |
| Inertia decay, edge brake, spring | 0.998/ms, 28/10, 12 | `ChartEngine.step` |
| Rubber band limit | 12% of visible | `ChartEngine` |
| Viewport publish while moving | 0.12 s | `ChartEngine.publishLive` |
| Candle entrance, pins landing | 0.32 s, +0.36 s | `Chart/Screen/ChartStage.swift` |
| Haptics | light on drag start, tick per snap, medium 0.8 on arm | `LevelsModel.dragged`, `ChartEngine` |

### Not yet

Landscape (full screen is an in-app expand); level alerts while the app is closed; more than six
studies or study settings; comparing two markets; swiping the header between markets; drawing
tools beyond levels and one measure; one chart type (candles).

## Chat

Added 2026-12-07 (`Pantessa/Chat/`). One open room per market, shared with the site's Chat tab.

- **Where it is.** One icon in the chart's bar (`chart.chat`). Nothing is added to the chart
  screen itself. It opens a sheet at half height over the chart; typing takes it to full height.
- **Reading** is public and sends no token: `GET /api/symbol-chat?symbol=`. The room is keyed by
  the chart's own symbol, so WETH and ETH are one room. A market the site does not chart has none.
- **"Realtime" is a 2-second poll** (`ChatRules.pollSeconds`), only while the sheet is open and
  the app is in front. The site's own tab polls every 5 seconds. There is no socket and no push:
  a message written elsewhere shows up within about two seconds, and nothing arrives with the
  sheet closed.
- **Writing** needs a connected account (a login or a pairing, not a pasted access key):
  `POST /api/app/chat { symbol, body }` with the device token. This is the one write the token
  can make; the site's route for it takes a phone token only. Return sends. The site's rules
  apply and are repeated in `ChatRules`: one line, 500 characters, plain text. A message is
  drawn with `Text(verbatim:)`, so an address or Markdown in it is never a link.
- **Removing.** Press and hold your own message, then Remove (`DELETE /api/app/chat?id=`).
- **Limits** are the site's: 120 messages an hour per wallet, 300 per connection. The app says
  so in one sentence when it hits one.
- A signed-out person sees the room and "Log in to write", which opens the account flow.
- If the site answers 401 to a write, this iPhone was removed there: the app signs out, as the
  Links tab does.

Not built: a link that opens the app on a chat (`?tab=chat` is not read by `MarketLink`), an
unread mark on the icon, reporting a message, hiding a person, admin removal from the app.

## The account flow and the wallet switch

There is ONE way into an account: `AccountFlow(reason:)` (`Pantessa/Account/`), presented
the same way from the first run, the Links door, the account button (top left on Markets and
Links), About, "This iPhone was removed", a trade and a link. It offers Continue with Apple,
Continue with Google, Continue with email, Pair with your computer, and "Use an access key".
There is ONE sign-out, `Account.signOut()`: it revokes the device token on the site, signs
the wallet out (when there is one), clears the account's watchlists and links.

**The switch, `Features.wallet`** (`Account/Features.swift`). Everything that can sign sits
behind it. Release: the constant `false`. Debug on a real iPhone: on by default (it is the
founder's test build). Debug in a simulator: off by default, so agents, screenshots and tests
start nothing from Coinbase. Either way the launch argument `-wallet YES|NO` wins for that
launch, then About → Debug → "Wallet (in development)" (UserDefaults `features.wallet`; takes effect
at the next launch).

- **Off** (every build that ships): no wallet object is made and nothing is injected, so no
  Coinbase client is created and no request goes to Coinbase. The three provider buttons open
  the web sign-in sheet on `/app/connect?start=apple|google|email` (below). The flow and the
  account screen promise: "This iPhone can read your account. It cannot trade or move money."
- **On**: `RootView` makes ONE `WalletSignIn` (`Wallet/WalletSignIn.swift`, the adapter that
  makes `AppWallet` the flow's `NativeSignIn`) and injects it with `.nativeSignIn(...)`, and
  puts the `AppWallet` in the environment. Apple / Google open Coinbase's OAuth sheet and come
  back through `<bundle id>://cdp-oauth-callback`; email asks for the address, then the
  6-digit code (`.oneTimeCode`, so iOS offers it from Mail). When the wallet is ready the flow
  gets the device token by a signed message, with no web page (wire B:
  `POST /api/app/siwe/nonce`, the EIP-4361 message signed by the wallet,
  `POST /api/app/siwe/token`), adopts the SAME read-only `yfa_` token, shows "Connected" and
  closes. Every wallet problem (allow-list, attestation, MFA, network…) is one sentence with
  "Details" (the raw text) and "Try again"; a closed sheet is "Sign-in closed. Nothing
  changed." The promise becomes "Your wallet is yours alone. Pantessa never holds your money,
  and every trade asks you first."
- **Face ID for a new device token.** A deliberate sign-in connects with no Face ID for five
  minutes at most (`AppWallet.freshFor`); after that a new device token needs Face ID or the
  passcode. An email sign-in loads the account once (the kit's own "signed in" event is
  ignored while the code is being checked).
- **The account screen** calls the address "Wallet" only when this iPhone holds that wallet
  (the rule of the Wallet tab, `WalletOwnAddress`); on a paired or web-signed-in phone it is
  "Account".
- **A relaunch** restores the wallet with no screen. The account stays connected on its token
  either way; if Coinbase's session expired the account screen shows "Log in again to sign"
  (the flow, providers only) and nothing interrupts.
- **This iPhone was removed** (a 401): the account signs out with one sentence and "Log in
  again", but the wallet session is kept, so with the switch on "Log in again" is one tap: the
  flow signs a new message and connects. Only `Account.signOut()` ends the wallet session.
- **The wallet's screens** (switch on only), from the account screen's "Wallet on this
  iPhone": the wallet card (short address with copy and the full address, the sign-in it was
  made with, ETH and USDC on Base read from `mainnet.base.org` through `EvmRPC`, no USD and no
  portfolio total), **Receive** (a CoreImage QR of the address, black on white with a quiet
  zone, Copy, Share, "Only send assets on Base to this address."), **Sign-in methods** (Add
  Apple / Add Google through Coinbase's linking; "Manage on pantessa.com" opens
  `/dashboard#sign-in-methods`), and **Signing**: "Ready to sign", or "Signing needs a second
  step this version of the app cannot do yet." when the user has MFA enrolled (SDK 0.1.1 cannot
  answer the MFA prompt). There is no send, swap or transfer button in these screens; sending
  is on the Wallet tab (below).

Launch arguments for this (Debug only):

```sh
Scripts/shot.sh out.png -wallet YES -accountFlow manual                 # the flow with the wallet (real Coinbase on tap)
Scripts/shot.sh out.png -accountFlow manual|links|reconnect|trade|firstrun
Scripts/shot.sh out.png -wallet YES -accountFlow manual -accountFlowNative email|code|working|notallowed|attestation|mfa|offline|closed|ready
Scripts/shot.sh out.png -wallet YES -accountFlow manual -accountFlowNative mfa -openDetails YES   # Details open
Scripts/shot.sh out.png -accountFlowState waiting|finishing|closed|failed|connected
Scripts/shot.sh out.png -wallet YES -demoLinks YES -accountFlow manual -walletPreview ready|mfa|signedout   # account screen
Scripts/shot.sh out.png ... -walletPreview ready -walletBalances sample|error -walletScreen card|receive|methods
Scripts/shot.sh out.png -accountRemoved YES -tab links                  # the removed-phone notice
Scripts/shot.sh out.png -walletSpike YES -wallet YES                     # wallet diagnostics (also About → Debug)
```

`-accountFlowNative` and `-walletPreview` are stand-ins that talk to nothing (no Coinbase, no
site). The CDP Portal must list `<bundle id>://cdp-oauth-callback` for the build's bundle ID
before Apple and Google can come back to the app.

## The trade sheet (switch on only)

ETH's chart shows "Trade ETH" instead of the hand-off. The sheet (`Pantessa/Trade/`) does
one thing: a spot swap between two of five tokens on Base (see "The pair" below), through
Uniswap, at a 0.2% fee. Every
other market, every other chain, perps, tokenized stocks, bridges, and creator-link trades
(the 0.5% fee with a creator's share) stay on pantessa.com through the hand-off. The sheet
is compiled out of Release builds.

### The pair (Apps slice 2, 2026-12-08)

The sheet swaps any two of **ETH, WETH, USDC, USDbC and DAI** on Base, never a token for
itself and never ETH for WETH (one contract; wrapping is not a swap). One is the sheet's
token (Buy / Sell), the other is "Pay with" or "Receive". A sheet opened from the Wallet tab,
from Ask or from Uniswap's page has a "Token" line to pick it; ETH's chart keeps ETH. The
amount is typed in dollars whatever the pair: a dollar token to the cent, ETH or WETH as that
many dollars at the app's ETH price.

- **The list is compiled in** (`PinnedBase.swapTokens`): addresses and decimals copied from the
  site's static list (`GET /api/swap/allowlist`, read 2026-12-08), never taken from an answer.
  It is a list of its own. The SEND list (`PinnedBase.tokens`) is still ETH and USDC.
- **The guard is the same guard** (`TradeGuard`), with two things made general. The pair: both
  tokens on the list and not one contract. The price: what is paid must be worth what is
  expected back, within 2%, at the app's own prices. ETH and WETH are priced at the app's own
  ETH quote, which must be under five minutes old. **USDC, USDbC and DAI are counted as one
  dollar each.** That is an assumption, and the review says so. If one of them leaves its
  dollar by more than 2%, an honest price is refused as well: the guard stops, it does not sign.
- **A thin pool is refused.** The site builds on one Uniswap v3 pool. On 2026-12-08 its real
  DAI to ETH build paid 3.3% under the app's ETH price, and the guard refused it
  (`aThinPoolIsRefusedNotSigned`). That is the guard working, and it means some honest DAI
  trades will stop on the review with "more than 2% away".
- **Left out on purpose: cbETH**, which is on the site's list. The app has no price of its own
  for it (`/api/quotes` does not carry it), so the guard could not check its price. And every
  token off the static list (the site's long list from Uniswap's and Coingecko's token lists):
  the app trusts no address a server sends it.
- **Not widened:** the wallet's holding rows still offer "Swap" on ETH and USDC only, the chart
  still offers the sheet on ETH only, a trade from a creator's link is still refused, and
  nothing here touches the device token (the build route takes none).
- **Tests.** `PantessaTests/PairFixtures.swift` holds eight REAL builds from the site's own
  builder (run on a Mac with stand-in balances; nothing funded, signed or sent).
  `SwapPairsTests.swift` checks each against the guard, every build against every other pair's
  intent, WETH never taken for ETH, the price both ways, the send list, the sheet's pair and
  Ask's sentences. `SwapPairsUITests.swift` drives the page and the sheet on stand-ins.

1. **Entry.** Buy ETH (spend USDC) or Sell ETH (in dollars). "In your wallet" shows the
   balance read from Base. No wallet ready: "Log in to trade" opens THE account flow.
   The account and the wallet are different: one sentence, no Review button. The amount field
   reads plain digits only ("1e3", "5abc", "+5" are refused; a comma is the decimal point only
   on an iPhone whose keyboard types one). The sheet can also be opened on an exact amount of
   ETH to sell (`TradeModel.sellExactly`, at most 6 places): the small line under the field
   then reads "Exactly 0.001 ETH" where it reads "About …" for dollars, and the build is asked
   for exactly that much. Editing the field or the side puts it back on dollars. Ask uses this
   for a sentence typed in ETH.
2. **Review.** `POST /api/swap/build` (wire C). Before anything is shown, the app's guard
   (`Wallet/Guard/`) reads every step itself: exactly `[swap]` or `[approve, swap]`, Base
   only, the pinned router, spender, tokens and treasury, the amount, ETH value, a minimum
   no more than 1% under "You get about" (the row shows the gap, "(0.7% less)"), an implied
   price within 2% of the app's own ETH price from the last 5 minutes, slippage at most
   0.5%, a deadline. Anything else is refused with one sentence and "Nothing was sent."
3. **Signing.** One Face ID per step. An approval is for exactly the amount. After the
   approval the swap is priced again; a lower minimum must be accepted. A price that ran out
   is never signed.
4. **Done** only after two Base nodes agree on the receipt. Otherwise "We could not confirm
   what happened. Check this transaction before trying again." and a basescan link.

**Close waits for a step in flight.** From the instant Confirm is pressed until that step ends
(the wallet's transaction number being read, Face ID, the wallet asked, the receipt awaited, a
re-quote), Close is greyed and the sheet cannot be swiped away
(`TradeSheetUITests.testCloseAndSwipeAreOffWhileAStepIsInFlight`). Face ID's own Cancel still
returns to Confirm, and "Stop here" on the reconfirm screen still stops.

**After an unseen outcome** (`Wallet/Guard/SendHold.swift`, the hold Send has). Three endings
leave the app not knowing whether a transaction landed: the wallet's answer was lost after it
was asked to sign ("We could not confirm whether your swap was sent."), the two nodes did not
agree on the receipt, or no receipt came in time. A fourth is the app itself going away (iOS
ending it, a crash) between asking the wallet and hearing back. That sheet sends nothing more,
but a person can open a new one, and the wallet would give the new swap the next transaction
number, so both could land. So, since 2026-12-01:

- Before each approval and each swap the executor reads the wallet's transaction number from
  two Base nodes (the sheet says "Checking your wallet on Base", before Face ID). **With no
  node to ask, nothing is sent**: "The app could not reach Base to check your wallet. Check
  your connection, then try again." (a send can be confirmed again from the same review; a
  trade needs a new review).
- **The marker (the wallet, that number, the time) is written BEFORE the wallet is asked**, and
  the wallet is handed the same number: `WalletSigner.send(_:permit:nonce:)`. The signer never
  picks a number of its own and never lets Coinbase pick one; with none it refuses
  (`SendRefusal.noNonce`) before the backend is touched. The permit's id goes along as
  Coinbase's idempotency key.
- The marker is removed only on an outcome the app SAW: the wallet refused before anything
  left the phone, or two nodes agree on a receipt (confirmed or rejected). A lost answer, an
  answer that is not a hash, an unconfirmed or unseen receipt, or the app ending: it stays.

The next Review, in a new sheet or after a relaunch, asks the two nodes what became of that
number before it asks for a price:

- still pending: "Your last transaction from this wallet may still be on its way. Wait a
  minute, then try again." No review, nothing to confirm.
- mined: "Your last transaction from this wallet did go out. Look at Activity on the Wallet tab
  before you send or trade again." Said once; the next Review goes through.
- unused, with nothing pending, for two minutes: the hold is dropped, but the number is kept
  as "released" (`SendHoldStore.released`). At the next Confirm, before Face ID, the new
  transaction takes exactly that number when Base's count still equals it, so the lost one can
  never land after it; if the count has moved on, the sheet says "did go out" or "may still be
  on its way" instead.
- a marker with a number, and no node answers: it HOLDS (it is never dropped on time alone).
  Only a marker with no number runs out, after ten minutes.

Continue checks once more that no marker was left since the review was shown. The marker is one
per phone and Send reads and writes the same one: a swap that is held also holds Send, and a
send that is held also holds the trade sheet. A marker left by another wallet holds nothing.
`SendHold.swift` is compiled into every build, as the executor is; nothing in a Release build
makes an executor or a sheet, so nothing there reads a node or writes a marker, and the linker
drops the hold's sentences from the Release binary (`Scripts/release-proof.sh` checks).
Tests: `PantessaTests/Fix3InFlightTests.swift`, `Fix3ExactSellTests.swift`, `TradeHoldTests.swift`.

Nothing here has been signed for real. The first trade is the founder's, by hand: see
"Before the first real trade".

## The Wallet tab and Send (switch on only)

The second tab, between Markets and Links. It exists only while `Features.wallet` is on, so no
Release build has it (`WalletTabUITests.testSwitchOffHasNoWalletTab`). Code: `Pantessa/Wallet/Tab/`
and `Pantessa/Wallet/Send/`; the checks are in `Pantessa/Wallet/Guard/TransferGuard.swift`.

**At rest** the tab shows four things: the total in dollars, the short address with a copy
button, Send and Receive, and the holdings. Each holding is a token on a chain ("ETH, Base"),
with the amount and its dollar value, richest first across every chain. Anything worth under a
cent or with no price sits behind "Small balances (n)". The activity list is a row at the bottom
that opens its own page. Nothing else is on the screen.

**Every holding leads somewhere.** A row is a button (it dims while pressed; there is no
chevron). It opens that holding's own page (`Wallet/Tab/WalletHolding.swift`): the chain, the
amount, the value, and only the actions that are real.

- ETH or USDC on Base: **Send** and **Swap to USDC** / **Swap to ETH**. Both open the sheets
  described below on their first screen (the send form on that token; the trade sheet on Sell
  ETH or Buy ETH with the amount empty). Opening them builds and signs nothing.
- A market the app charts: **See the chart**, which opens it on Markets.
- Everything else: **Move it on pantessa.com**, which opens the site's chat with a sentence
  typed in ("Bridge my ETH from Ethereum to Base", "Swap my AAPL on Robinhood Chain"). The
  sentence is made in the app from the cleaned symbol and the chain's name; the site waits for
  the person to press send.
- The Ask icon, top right, with that holding's own example sentences.

**An empty wallet** shows "Nothing here yet.", then "Send ETH or USDC on Base to your address.
The app can send and swap those two. Everything else moves on pantessa.com.", and Receive as
the only button. No Send with nothing to send, and no way to buy with a card.

**After a send** the Activity row carries "Sent 5 USDC" on its right and the activity list has
the send on top, with a basescan link built in the app from the hash. The phrase leaves when
the site's activity read lists the same transaction, or after an hour. It is kept in memory
only (a relaunch forgets it) and only for the wallet it was sent from. A send made through Ask
is noted the same way. The tab notes a send when its sheet closes, from the model it kept.

**Other screens can ask for a place on the tab** through `AppRouter.openWallet`: Receive, the
activity list, the send form, or one holding's page (Ask's "receive" and "activity", the
chart's "You hold" row). A request made while the wallet is still opening waits for it; a
holding the wallet does not have opens nothing; the send form goes through the same gate as
the Send button.

- **Where the numbers come from.** `GET /api/wallet?address=0x…`, the read behind the site's
  Wallet panel: every chain the site covers, priced. Public by address; no token is sent. One
  `WalletStore`, made in `RootView`, reads for the whole app: when an address appears or
  changes, when the app comes back to the front, when the tab comes on screen, on pull to
  refresh, twice after a send, and when a trade sheet closes. It never polls, and it does not
  read again within 30 s unless asked to. So a chart can say "You hold" without the Wallet tab
  ever being opened. Signing out forgets everything it read. A failed refresh keeps the last
  read and says so. A chain that did not answer is named, never shown as zero.
- **Whose wallet.** The wallet on this iPhone. The tab READS `wallet.address`, or else the
  account's address, so a connected phone always sees balances and activity. It SHOWS an
  address as yours only when this iPhone can sign for it (`WalletOwnAddress`): the wallet's
  own address, or the account's address when the connection was made by this app's wallet
  (`account.method == .wallet`). A phone that was paired with a code or signed in on the web,
  with no wallet session, reads the balances but shows no address, no copy button and no QR;
  Receive opens the wallet log-in instead, the empty wallet's one button is "Log in to your
  wallet", and the note reads "This iPhone can read this wallet. Log in to your wallet to send
  or receive here." (Anyone can pair a phone with someone else's code; that person's address
  must never be offered as "yours" to send money to.) Send becomes "Log in to send" (the
  account flow, providers only). When the account and the wallet are different addresses the
  tab says so and Send is off.
- **Names anyone can make up.** Anyone can send a wallet a token named like a web address or a
  sentence. A holding whose symbol is not 1 to 12 letters, digits, `_` or `-` is not listed; in
  the activity list it reads "Received a token". On Base a token called USDC at any address but
  the real one is not listed, nor is anything called ETH that is not the chain's own coin; the
  name is judged as it is shown, so "$USDC" does not pass as "USDC". An
  activity row's link is built in the app from the chain and the hash (basescan, etherscan,
  arbiscan, Optimism's etherscan, Robinhood Chain's blockscout); the link the site sends is
  never opened. The other side of a transfer is shown only when it reads as an address.
- **Receive** is the same screen as before (QR, Copy, Share, "Only send assets on Base to this
  address."), for an address this iPhone can sign for. Without one it shows "Log in to your
  wallet to receive here." and a log-in button, and no address.

**Send** is a sheet with two screens.

1. **The form.** USDC or ETH, an amount in the token's own units, and the recipient (typed, or
   Paste, which also takes the `ethereum:0x…@8453` form other wallets show; a pasted code with
   no `@8453` is taken, with the note "This code names no network. The app sends on Base."). "Max" for USDC only:
   some ETH has to stay to pay the network fee. A comma is read as the decimal point only on an
   iPhone whose own keyboard types one; elsewhere "1,234" is refused, not guessed.
2. **Review.** You send, To (the whole address in groups of four, with its checksum capitals),
   Network: Base, "A send cannot be undone. Check the address.", then "Confirm with Face ID".

The app builds the transaction itself: nothing about a send comes from the server. The guard
(`TransferGuard`) then reads its own bytes back with the reader the trade guard uses and refuses
if they say anything but this recipient and this amount. It refuses, with one sentence each:

- a token other than ETH or USDC on Base, or a wallet other than the one signing;
- an amount that is not a plain ASCII decimal, is zero, or has more decimals than the token;
- a recipient that is not `0x` + 40 hex; a mixed-case address whose capitals do not match its
  checksum (EIP-55, `Guard/Keccak.swift`); your own address; the zero and burn addresses, the
  USDC and WETH contracts and the Uniswap router;
- a pasted code for another chain, or one that names a function (a token-transfer code starts
  with the token contract, not the person);
- more than the balance; an ETH send that leaves under 0.00001 ETH for the fee
  (`TransferGuard.feeReserveWei`, a floor to tune, not an estimate); a USDC send from a wallet
  with no ETH at all.

The amount on the review is written from the same digits that are signed, to the last wei
(never through a number formatter).

On Confirm the balance is read again from Base, the guard runs, Face ID is asked (the sheet
says "Send 5 USDC to 0x5aAe…eAed"), and a single-use permit is made for exactly that
transaction (`SendGuard.issue(forTransfer:)`, the second and only other way to get a
`SendPermit`; compiled into Debug builds only). Then one send. "Sent" appears only after two
Base nodes agree on the receipt. If the wallet's answer is lost after it was asked to sign, the
sheet says "We could not confirm whether your send went out." with a basescan link, and offers
no retry. The sheet has no callback to its caller: `SendModel.sentHash` is nil until that sheet
saw the send confirm, and whoever opened the sheet reads it when the sheet closes (the Wallet
tab and Ask both do).

**After an unseen outcome** (`Guard/SendHold.swift`). The rules are the trade sheet's, above:
the marker is written before the wallet is asked, the send carries the number in the marker,
with no node to ask nothing is sent, and Confirm refuses while a marker left since the review
is there. The next Review, even after a relaunch, first asks
two Base nodes what became of that number: still pending, "Your last transaction from this
wallet may still be on its way. Wait a minute, then try again."; mined, "Your last transaction
from this wallet did go out. Look at Activity on the Wallet tab before you send or trade
again." (once, then sending is open again); unused and nothing pending for two minutes, the
hold is dropped and its number kept for the next transaction. A marker with a number holds
while no node answers. The trade sheet
leaves and reads the same marker (see "The trade sheet"), which is why the sentences say
"transaction": the one that is held may have been a send, a swap or a swap's approval.

Not built: scanning a QR for the recipient (the camera permission sentence says "pairing code";
it lives in the project file), ENS names, any token or chain beyond ETH and USDC on Base (those
are moved on pantessa.com), a fee estimate in dollars, an address book.

```sh
Scripts/shot.sh out.png -wallet YES -walletPreview ready -demoLinks YES -walletBalances sample -tab wallet
Scripts/shot.sh out.png ... -tab wallet -walletScreen receive|activity
Scripts/shot.sh out.png ... -tab wallet -walletPlace holding:8453:0x0000000000000000000000000000000000000000:ETH   # a holding's page
Scripts/shot.sh out.png ... -tab wallet -walletSent YES                                    # right after a send
Scripts/shot.sh out.png -wallet YES -walletPreview ready -demoLinks YES -walletBalances empty -tab wallet     # the empty wallet
Scripts/shot.sh out.png ... -tab wallet -sendDemo entry|review|done|checksum|nogas|toomuch|unconfirmed|unknown|rejected
Scripts/shot.sh out.png -wallet YES -walletPreview signedout -demoLinks YES -walletBalances sample -tab wallet   # "Log in to send"
```

Nothing here has been sent for real. The first send is the founder's, by hand: see "Before the
first real send".

## Apps (switch on only)

Added 2026-12-08, slice 1 of bringing the site's apps to the phone. The site's apps page lets a
person pick apps and, for each, see what they hold there and press a sentence that the chat
turns into a trade. The phone now has the picking and the looking. It does not have the trading:
the only things the phone signs are still a swap on Base (see "The trade sheet") and a send of
ETH or USDC.

**Slice 2 (2026-12-08): Uniswap's page has a "Swap" button.** It opens the Wallet tab's own
trade sheet, through the same door the wallet's rows use, on "Buy ETH with USDC"; the pair is
then picked in the sheet ("The pair", under "The trade sheet"). No other app's page has it.

- **Where.** One row, "Apps", on the Wallet tab above Activity, with the marks of up to four
  apps that are on. That row is all the feature adds to a screen at rest.
- **The list.** One line per app that is on: mark, name, what it does, and one figure when the
  site has one (what is supplied, staked, held). "Add or remove apps" opens the picker: ten
  apps, a switch each. Three are on at first (Uniswap, CoW Swap, Aave); the choice is kept in
  `UserDefaults` (`apps.on`).
- **An app's page.** The site's cards for this wallet in that app, folded into one shape: a
  headline figure, up to six rows, up to six sentences. A card with nothing in it is its short
  title and its sentences. Pull down to read again.
- **A sentence.** Pressing one types it into Ask (`AppRouter.openAsk`). Ask reads it back and the
  person presses Go: a swap on Base between two tokens the app swaps opens the trade sheet on its review, and
  anything else is offered to pantessa.com with the words typed in. Nothing runs from the page.
- **The read.** `POST /api/splash` with the wallet's address and the apps' slugs, the same public
  route the site's page uses. No token goes with it. `serversOnly` leaves out the site's
  wallet-wide cards, and the phone drops the recurring-buys card and any sentence about a
  recurring buy (`AppAskRule`): the app does not offer them.
- **A stranger's text.** A card can hold an NFT's name, a proposal's title or a token's symbol.
  It is shown as one line of plain text and is never a link. A sentence is not carried to Ask
  (`AppAskRule.carried`) when Ask would read it as a send, when it asks to move something to
  someone, or when it names an address ("0x" or "0X", fullwidth digits), a link or a name like
  "bob.eth". So a card cannot put a recipient in the send sheet or in the site's chat. A
  sentence Ask would turn into a trade is shown as the sentence itself, whatever label the
  card gave it. An answer cannot add an app that was not asked for, and one wallet's cards are
  never shown for another (`AppsStore`).
- **Release.** No Apps code is in a Release build. The ten marks are in the asset catalog of
  every build, unused in Release.
- **Not there yet.** NEAR Intents sends no card, so its page is empty. No card shows a chart of
  its numbers. The app list is compiled in (`AppCatalog`), not read from the site's directory.

Code: `Pantessa/Apps/` (`AppCatalog`, `AppTiles`, `AppsStore`, `AppsScreen`), marks in
`Assets.xcassets/Apps`, tests `AppsTests` and `AppsUITests`.

```bash
Scripts/shot.sh out.png -wallet YES -walletPreview ready -demoLinks YES -walletBalances sample -tab wallet -walletPlace apps
Scripts/shot.sh out.png ... -tab wallet -walletPlace apps -appsOpen aave      # one app's page
Scripts/shot.sh out.png ... -tab wallet -walletPlace apps -appsOn none        # every app off
```

## Ask (switch on only)

The site's apps page pairs each app's numbers with a chat that turns a sentence into a trade.
The app has the second half, cut to what the phone can check by itself. Code: `Pantessa/Ask/`.

**Where it is.** One icon (the cut tile with a prompt in it) at the top right of Markets, the
home screen, and of Wallet, Links and About: opposite the account button, so it is on every
tab. It is also in a chart's bar and on a holding's page. It opens a sheet with one text
field, "Go", and four examples under "Try" that only fill the field. Nothing else is added to
any of those screens.

**It says what Go will do, before Go** (`Ask/AskReading.swift`). As words are typed, two quiet
lines under the field read the sentence back and say where it happens: "Sell $1.32 of ETH for
USDC on Base." / "In the app. You review it before anything is signed."; "Opens the BTC
chart." / "In the app."; "This one runs on pantessa.com." / "Not in the app. Go shows the
link, with your words typed in."; or what to change ("Add who to send to: an address that
starts with 0x."). The line is the reader's own answer put into words, read again on every
keystroke, so it cannot disagree with what Go does. With nothing typed there is no line. While
a sentence the app will run is half typed, the line says pantessa.com until the last letter
lands.

**It knows where it was opened** (`Ask/AskExamples.swift`). From a chart the examples are about
that market: "Buy $5 of ETH" and "Sell $5 of ETH" on ETH, which the app runs; "Buy $10 of
AAPL" on any other market, which is handed off, and the line says so. From a holding: a swap,
a send and "Chart ETH" for ETH or USDC on Base; for the same tokens elsewhere one sentence
that names the chain ("Swap 5 USDC to ETH on Arbitrum"), so it is handed off, never run on
Base.

**Recent sentences** (`Ask/AskRecents.swift`). The last four that led somewhere replace "Try",
with a small "Clear". They are kept in this phone's UserDefaults only. A tap types one back
in. Never kept: a sentence with an address, an `@`, a name with a dot, a run of 20 letters and
digits, a line break, or more than 280 characters; a handed-off sentence is kept only when the
person pressed the button to pantessa.com and it is two to eleven words long.

**What a sentence does** (`AskReader`, pure, in `Ask/AskCommand.swift`):

| Sentence | Result |
|---|---|
| swap / sell / convert / trade / exchange, or buy, between two of ETH, WETH, USDC, USDbC and DAI ("swap $1.32 worth of ETH to USDC on base", "buy $5 of ETH", "sell 0.001 ETH", "swap 5 usdc to dai"). ETH for WETH is a wrap and goes to the site | the trade sheet, filled in and already on its review when the wallet is ready |
| send / transfer / pay ETH or USDC to an `0x` address | the send sheet, filled in and on its review |
| chart / price / show me / open (and the like) + a market in the app's list, or the market alone ("chart BTC", "SOL price", "show me AAPL", "bitcoin") | that market's chart, on Markets |
| "receive", "deposit", "my address"; "wallet", "balance"; "activity", "history" | Receive, the Wallet tab, the activity list, through `AppRouter` |
| understood but wrong ("buy 0.001 ETH", a mistyped address, the same token twice) | one sentence in the prompt |
| anything else | "This one runs on pantessa.com." and, after Go, a button to `pantessa.com/chat?prompt=…`, which types the words in and waits for the person to press send there. The site opens only from a tap on that button, never from Go itself |

The reader claims a sentence only when it understands every word. One word left over (another
token, another chain, a venue other than Uniswap, "when it hits", "every week", "all my", a
second amount, a name instead of an address) and the sentence is handed off, never run as
something nearby. `AskTests.anythingElseIsHandedOff` pins the list. The same holds for going
somewhere: a market the app's list does not have, "chart BTC 4h", "receive ETH" and "my ETH"
are handed off, and a name two markets share names neither.

**Return and paste.** Return typed at the very end of the words runs them, as Go does. A line
break that arrives any other way (a paste of several lines, a paste that ends in a break)
becomes a space and waits for Go: pasted text must never run by itself.

**Words from outside the app.** Another screen, a link, the Home Screen action or an intent
can ask for the prompt through `AppRouter.openAsk`. The Ask icon that is on screen, with
nothing over it, opens the prompt with those words TYPED IN. It never runs them, it waits for
an open sheet to close, and a request nobody answers in five seconds is forgotten. When the
words came from outside the app (a link, or a sentence given to the "Ask Pantessa" intent) the
prompt says so in magenta above the read-back line, until the person changes them: "These
words came from a link. Read them before you press Go."
A request for a CHART is dropped while any sheet is up (`Presented.anything` in
`App/AppRouter.swift`), so "Open a chart" from Siri cannot take the page from under a trade
sheet with a swap in flight.

Ask signs nothing. It fills in the trade sheet or the send sheet, and those keep every check
they had: the guard, the review, Face ID, the permit. An amount typed in ETH for a swap opens
the trade sheet on exactly that much (`TradeModel.sellExactly`, at most 6 places). With more
places than the sheet takes it becomes dollars at the app's own price, rounded DOWN to the
cent, so the swap never sells more than was typed. The line under the field says "Sell about
0.001 ETH" in both cases; the review is what is signed. Dollars of ETH in a send become ETH
rounded down to six places. After a send or a trade that Ask opened closes, the wallet is read again, and a
confirmed send shows on the Wallet tab's Activity row at once.

**Chain marks.** Each holding on the Wallet tab, and the Network row of a send's review, shows
the chain's mark beside its name (`Wallet/Tab/ChainLogo.swift`, art in `Assets.xcassets/Chains`,
the site's own set). A chain with no mark shows a quiet dot.

Not built: the apps page's own sections (each app's numbers), the chat's answers to questions,
any chain but Base, any token beyond the five the app swaps (and ETH and USDC, the two it sends), dollars on the review
of a send that was sized in dollars.

```sh
Scripts/shot.sh out.png -wallet YES -walletPreview ready -demoLinks YES -walletBalances sample -ask "swap \$1.32 worth of ETH to USDC on base"
Scripts/shot.sh out.png ... -ask "buy \$5 of ETH" -askGo YES -tradeDemo entry
Scripts/shot.sh out.png ... -ask "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed" -askGo YES -sendDemo entry
Scripts/shot.sh out.png ... -ask "Buy \$10 of AAPL" -askGo YES
Scripts/shot.sh out.png ... -ask "show me BTC" -askGo YES -tab wallet       # lands on the BTC chart
Scripts/shot.sh out.png ... -askRoute "buy \$5 of ETH"                       # through the router: typed, not run
Scripts/shot.sh out.png ... -askRoute "" -askContext market:AAPL            # the prompt as a chart opens it
Scripts/shot.sh out.png ... -askRecents "Show me BTC|Buy \$10 of AAPL" -askRoute ""
```

## Reach (switch on only)

Three ways to the prompt from outside the app (`Pantessa/Reach/`, every file inside
`#if DEBUG`). None can run a sentence, build a trade, sign or send: each one only puts a
person in front of a screen.

- **A link that types.** `pantessa://ask?q=<sentence>` opens the Ask prompt with the words
  typed in; `pantessa://ask` opens it empty. Like `pantessa://pair`, a link never acts by
  itself, because anyone can make one. The parser (`Reach/AskLink.swift`) is strict: no path,
  no other parameter, `q` once. It turns every kind of white space into one space and drops
  control characters and the invisible ones that change how a line looks (zero-width
  characters, direction overrides). More than 280 characters after cleaning is refused whole,
  never cut: half a sentence can mean something else. With the switch off nothing happens.
- **"Ask" on the Home Screen.** Press and hold the app icon: "Ask", "Type what you want to
  do". It opens the blank prompt. The line is set in code at launch and each time the app
  leaves the screen, only while the switch is on (`Reach/QuickAction.swift`, with an app
  delegate that a Release build does not have).
- **Two intents** for the Shortcuts app, Spotlight, Siri and the Action button
  (`Reach/ReachIntents.swift`): **"Ask Pantessa"** takes a sentence, or none, and gets the
  link's cleaning and cap; **"Open a chart"** takes a symbol or a market's whole name and asks
  "Which market?" when given none. "Open a chart" needs no switch (charts are public). A Debug
  build with the switch off still lists both; "Ask Pantessa" then only opens the app.

The link goes through `route(_:)` in `App/PantessaApp.swift`. The Home Screen action and the
intents leave one request in a one-slot inbox (`Reach/ReachInbox.swift`: the prompt with
cleaned words, or a chart by a symbol taken from the app's own list) and `RootView` hands it
to the router. A request cannot carry a URL, so the inbox is not a second way into `route(_:)`.
A Release build has none of it: no intents metadata, no app delegate, no ask link
(`Scripts/release-proof.sh`).

Seen only in a simulator: the Home Screen menu and the Shortcuts app. Siri, Spotlight, the
Action button and a cold start from the Home Screen action are steps for a real iPhone. If
"Ask" is in the icon's menu but only opens the app, delete the app once and install it again
(iOS keeps an old scene configuration).

## Before the first real send

Do the first real trade's steps 1 to 3 first (same wallet as the site, funded small on Base).

1. Wallet tab: the total and the Base rows match what pantessa.com shows for the same account.
2. Send **1 USDC** to an address you own in another wallet. Paste it; do not type it.
3. On Review: the whole address matches the other wallet's, character for character.
4. Confirm with Face ID. "Sent" → basescan: `to` is the USDC contract 0x8335…2913, the input
   decodes to `transfer(<your other address>, 1000000)`, status Success, `value` 0.
5. Then **0.0005 ETH** the same way, **from a wallet holding under $2 of ETH**: `to` is your other
   address, `value` 0.0005 ETH, no input data. The app hands the SDK the value as a decimal
   number of wei, as the SDK's README and demo do (`value: "1000000000000000"`, "Value (wei)");
   no ETH value has been through `CDPCore` from this app yet, so the first one is the proof.
6. "We could not confirm whether your send went out": read the wallet on basescan before
   anything else; do not send again until you have. If nothing is there, the first suspect is
   new on 2026-12-01: the app now names the transaction number itself and sends an
   idempotency key (the permit's id) with it, and nobody has seen Coinbase accept the two
   together (`Wallet/CDPWallet.swift`, `sendTransaction`).
7. Once a send has worked: start another 1 USDC send and, while the sheet waits for Base,
   swipe the app away. Open it and press Review at once. It must say "Your last transaction
   from this wallet may still be on its way…" or "…did go out", never open a clean review.

## Before the first real trade

The checklist from lane fix-ios (2026-11-30). Do it in this order; stop at any surprise.

1. Debug build on your iPhone (passcode set). The wallet is on by default there. Sign in with the in-app wallet.
2. **Before funding:** compare the app's wallet address (Account → address, copy) with
   pantessa.com's for the same sign-in. Different: stop.
3. Fund small, on Base: **under $2 of ETH** first (and about $6 USDC only after step 6
   checks out).
4. **First trade: sell a little ETH** (Markets → ETH → Trade ETH → Sell, $1). It is one
   step. If "no fresh ETH price" appears, close the sheet and open it again.
5. On the review: **exactly one swap line** (plus one approval line only when paying USDC).
   **"At least" within about 1% of "You get about"** (the row shows the % beside it).
   Anything else or a red sentence: stop, screenshot.
6. Confirm with Face ID. Done → basescan: swap `to` 0x2626…e481, `value` equals what you
   sold, status Success, USDC arrives at YOUR address, the fee to 0x9cc0…892a.
7. **If "Confirm" ever reappears after a swap was sent, close the sheet.** (It should be
   impossible now.)
8. "We could not confirm what happened": read the hash on basescan before anything else;
   do not trade again until you have. The app also holds the next Review and the next Send
   until Base says what became of that transaction ("The trade sheet", "After an unseen
   outcome"); the hold is a backstop, not a reason to skip basescan.
9. **Do not tap any link that opens Pantessa while a trade or sign-in is open.**
10. Then buy ETH for $5 with USDC (two steps: approval `approve(0x2626…e481, 5000000)`, then
    the swap). On basescan the router's USDC allowance should be 0 after.

## How the Links tab signs in

Link stats are private to a wallet. Since 2026-11-30 the app connects in one of two
easy ways, and both end with the same thing in the Keychain: a **read-only device
token** (`yfa_` + 64 hex). The token can read the account's link stats and identity.
It cannot write, mint, pay, sign or spend, and the site accepts it on three GET
routes only (`/api/app/me`, `/api/intent-links`, `/api/intent-links/handle`).

1. **Sign in** (Continue with Apple / Google / email, with the wallet switch off). The app
   opens `pantessa.com/app/connect?start=<provider>` in the
   system sign-in sheet (`ASWebAuthenticationSession`: Safari, not an embedded web
   view, and not ephemeral, so a person already signed in to the site in Safari is
   signed in there too). The person signs in the normal way (wallet, email or
   Google) and presses "Connect this iPhone". The page comes back to the app at
   `pantessa://connect?code=…&state=…`. The app checks `state` is the one it made,
   then swaps the code for a token with PKCE (S256): `POST /api/app/token
   { code, verifier, deviceName }`. Closing the sheet is not an error.
2. **Pair with your computer.** A person signed in on a computer opens
   `pantessa.com/app/pair`, which shows an 8-character code and a QR of
   `pantessa://pair?code=…`. The phone types the code (the field groups it as
   `XXXX-XXXX`, takes a paste with or without the dash, and sends it by itself when
   all 8 characters are in) or scans the QR. The camera is asked for only when the
   person chooses to scan; with no camera or no permission, typing still works.
   `POST /api/app/token { pairCode, deviceName }`.

The old way is still there, small, at the bottom of the flow: **"Use an access key"** (a `yf_` key from pantessa.com/dashboard/keys). A key saved by version 1.0
keeps working after the update: it lives in the same Keychain item. A key can do more
than read on the site, which is why it is no longer the door.

What to know when changing this:

- `pantessa://` is the app's URL scheme. `pantessa://pair?code=…` also opens the app
  from the system Camera app, but **a link never pairs by itself**: anyone can make
  such a link, so it only opens the pair screen with the code filled in, and the
  person presses "Pair" ("Only pair with a code from your own computer"). Typing,
  pasting or scanning inside the app is the person's own act and sends the code
  directly. A `pantessa://connect` link whose `state` this app did not make is
  ignored, and its code is never sent anywhere.
- A request that carries the token is never followed to another host
  (`RedirectGuard` in `API/APIClient.swift`).
- The Keychain item is `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`: not in backups,
  not synced. The app holds nothing else secret.
- **Sign out** calls `DELETE /api/app/me` first so the site forgets the phone, then
  forgets the token. If the site cannot be reached the phone still signs out and says
  "This iPhone is signed out. Remove it at pantessa.com/app/pair when you are back
  online."
- A **401** on any signed-in read means the phone was removed on the site (or the key
  was revoked). The app signs itself out, says so in one sentence, and offers "Log in
  again" (the same flow). The wallet session, if any, is kept (see above).
- Where the code is: `Links/Connect.swift` (the pure parts: PKCE, pair codes, link
  parsing, the credential), `Links/Account.swift` (state, Keychain, every step),
  `Links/WebSignIn.swift` (the sheet), `Account/AccountFlow.swift` (the one flow),
  `Account/AccountScreen.swift`, `Links/PairView.swift` and `Links/AccessKeyView.swift`
  (screens and the QR scanner), `Wallet/` (the wallet, its adapter and its screens).

### Trying it against a local server

Debug builds only (`Info-Debug.plist` allows plain http to local addresses; the
Release `Info.plist` does not, and none of the launch arguments are compiled in).

```sh
xcrun simctl launch booted com.pantessa.app -apiBase http://localhost:3480 -tab links
xcrun simctl launch booted com.pantessa.app -apiBase http://localhost:3480 -pairCode ABCD-2345   # pairs on launch (Debug only)
xcrun simctl launch booted com.pantessa.app -resetAccount YES            # start signed out
xcrun simctl openurl booted 'pantessa://pair?code=ABCD-2345'             # iOS asks "Open in Pantessa?"; the app then waits for "Pair"
Scripts/shot.sh out.png -accountFlow manual -connectScreen pair -typedCode ABCD2
```

`-apiBase` moves every API request and the sign-in page. `PantessaUITests/ConnectFlowUITests`
drives the whole flow (sign-in sheet, closing it, a wrong code then the right one,
sign out) against a local server; it is skipped unless the run sets
`TEST_RUNNER_CONNECT_BASE` (see the comment at the top of that file).

## The market list

The site has no market-list API; its list is static code (`lib/markets.ts`,
`lib/robinhood-tickers.ts`). The app ships a copy in `Pantessa/Resources/markets.json`.
Rebuild it when the site lists or drops a market:

```sh
git -C ../website fetch origin
node Scripts/update-markets.mjs
```

The script reads the list from `origin/main` of the website checkout beside this
folder and keeps only what the live quotes route charts today.

## Before the App Store

Done in the project:

- [x] App icon: the Cut P, full-bleed, 1024 px, no alpha (`Assets.xcassets/AppIcon`)
- [x] Launch screen: the Cut P on the background colour
- [x] Split palette for dark and light, taken from the site's tokens
- [x] Privacy manifest (`PrivacyInfo.xcprivacy`): no tracking, no data collected by the app, UserDefaults reason CA92.1
- [x] `ITSAppUsesNonExemptEncryption = NO` (HTTPS only), category Finance
- [x] Release build compiles for a real iPhone
- [x] Screenshots at 1320 x 2868

Only the account owner can do these:

- [ ] **Apple Developer Program membership, as the company.** Apple's guideline 5.1.1(ix)
      asks that apps in regulated fields such as financial services come from a legal
      entity, not an individual. Enrol Yeetful, Inc. (needs a D-U-N-S number), then
      confirm the reading of that guideline against the current text.
- [ ] In Xcode: Pantessa target, Signing & Capabilities, pick the team. The bundle ID is
      `com.pantessa.app`; change it there if another is wanted. No signing identity is
      installed on this Mac yet, so nothing has been signed or run on a real phone.
- [ ] Run it on a real iPhone once. Everything so far was checked in the simulator.
- [ ] Create the app record in App Store Connect, then Product, Archive, Distribute.
- [ ] A support URL. App Store Connect requires one and the site has no support page.
- [ ] Privacy answers in App Store Connect ("nutrition label"). The app has no analytics
      and collects nothing itself, but the site sees every request, and a connected
      iPhone ties those requests to a wallet. The camera is used only to scan a
      pairing code, on the device. Answer for what the server keeps.
- [ ] The privacy page should say the iPhone app exists and what it sends.
- [ ] Review notes and a demo account. Reviewers need a way to see the connected Links
      screen (guideline 2.1). The simplest is an email sign-in on a wallet that has a
      few links, or an access key for it ("Use an access key instead"), in the review
      notes. A draft of the notes is in the listing file.
- [ ] Age rating questionnaire, pricing (free), availability.

Things a reviewer may question, so decide them first:

- The chart screen has a "Trade X on pantessa.com" button and the board rows open
  `/i/<slug>` in Safari. Both lead to pages where a wallet can trade. A Release build (switch
  off) facilitates no trade in the app, which is the line guideline 3.1.5 draws, but a
  reviewer may ask. Shipping the wallet (switch on) is a different review: decide it first.
- `CDPCore` is linked into Release though nothing calls it with the switch off. Measured
  2026-11-30 (Release, simulator): the app is 62 MB on disk, of which `CDPCore.framework` is
  49 MB (x86_64 + arm64); one arm64 slice is 25.8 MB against 6.1 MB for the app's own code.
  Leaving it out of Release needs a project change.
- The listing copy is in the Drive folder:
  `marketing/app-store/app-store-listing-2026-11-19.md`.

Owed before a build with Chat goes to App Review (it shows what other people wrote):

- [ ] A way to report a message and a way to hide a person, and a contact that answers reports
      (App Review guideline 1.2). The site can already take a message down (author or admin).
- [ ] Terms that say what may not be posted, agreed to before the first message.
- [ ] The privacy answers and `PrivacyInfo.xcprivacy`: a chat message is user content sent to
      pantessa.com under the account's address. Today both say the app collects nothing.

## Not in 1.0

- Fraunces and Geist are not bundled. The wordmark is the outlined vector, so it is
  correct, but body text is the system font. Both families are open licence and can be
  added.
- No push notifications, no widgets, no iPad layout, no landscape.
- In a shipped build: no trading, no sending, no link creation and no payout request. Those
  stay on the site on purpose. The in-app spot swap and the Wallet tab exist only behind the
  Debug switch.

## Layout

```
Pantessa/
  App/        entry point, tabs, link router, AppRouter (one screen asks for another), tab bar glyphs
  Onboarding/ first-run flows (steps = default, A tiles, B account, C link) and the link parser
  Kit/        TESSERA: tiles, mosaic motion, cut-corner card and buttons, launch moment
  Called/     "Called it" record screen
  API/        APIClient (every route the app calls) and the JSON models
  Markets/    catalog, live quotes, list
  Chart/      candle store, candle chart, chart screen
  Account/    THE account flow, the account screen, the wallet switch (Features)
  Apps/       the apps a wallet uses: the catalog, the site's cards, the store, the list, an app's page, the picker (Debug only)
  Ask/        the prompt: the sentence reader, the line that reads it back, examples, recents, the sheet, the icon
  Reach/      the prompt from outside the app: the ask link, the Home Screen action, the intents (Debug only)
  Wallet/     the in-app wallet (AppWallet, CDP adapter, SIWE, Base RPC), Guard/ (trade and send checks,
              and the hold after an unseen outcome), Tab/ (the Wallet tab), Send/ (the send sheet), screens
  Trade/      the trade sheet, its model, the executor, the wire, the Debug demo
  Links/      account and Keychain, connecting (sign in, pair, key), links store and screens
  About/      about screen
  Theme/      colours and button styles
  Support/    number and date formatting, debug launch arguments
  Resources/  markets.json
PantessaTests/     unit tests and saved responses
PantessaUITests/   UI tests against the live site
Scripts/           update-markets.mjs, shot.sh, release-proof.sh, release-shape.sh
Info.plist         Release; Info-Debug.plist adds local http for Debug builds
AppStore/          store screenshots
```

## Licence and what the code shows

The code in this repository is open under the [Apache License 2.0](LICENSE). The Pantessa
name, wordmark and Cut P mark are not: see [NOTICE](NOTICE). A fork ships under its own name.

What you can check by reading it:

- The app never stores, logs or sends a private key or a seed phrase. With the wallet switch
  on, the key is held by Coinbase's embedded wallet kit (`CDPCore`), which ships as a closed
  binary; this code asks it to sign and checks every request first (`Pantessa/Wallet/Guard/`).
- The app talks to `https://www.pantessa.com` and, with the wallet on, to Coinbase. The website
  that builds each trade is a separate, private codebase.

What it does not prove: that a build on a phone was made from this exact source.

Found a security problem? Write to hello@pantessa.com before opening a public issue.

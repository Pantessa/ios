# Pantessa for iPhone

A small native app (SwiftUI) with two jobs: **check charts** and **watch link progress**.
It reads the JSON routes of https://www.pantessa.com.

- **Switch off** (every Release build, and Debug in a simulator by default): the app cannot sign, trade or
  move money. Connecting an account gives it a token that reads, and writes one thing only: a
  message in a market's open chat (see "Chat"). A chart's "Trade X on
  pantessa.com" hands the trade to the site, where the visitor's own wallet signs.
- **Switch on** (Debug builds only: the default on a real iPhone, `-wallet YES` in a simulator): a wallet inside the app (Coinbase's
  embedded wallet, `CDPCore`) can sign, and ETH's chart opens a spot-swap sheet (ETH and USDC
  on Base, through Uniswap). A fourth tab, **Wallet**, shows what the wallet holds and can send
  and receive ETH and USDC on Base. Every send is checked by the app and confirmed with Face ID.
  See "The account flow and the wallet switch", "The trade sheet" and "The Wallet tab and Send".

Started 2026-11-19. Version 1.0 (build 1). iPhone only, portrait, iOS 17 and later.

## What is in it

| Tab | What it does | Reads |
|---|---|---|
| **Markets** | Watchlist, Stocks, Crypto, Perps. Search. Live price and day change, refreshed every 20 seconds. | `GET /api/quotes`, `GET /api/markets/viz/sparks` |
| **Chart** (tap a market) | Candles at 1m, 15m, 1H, 4H, 1D. Scroll sideways. Press and hold to read one candle. Star to watch. Share. "Trade X on pantessa.com" (the hand-off; with the switch on, ETH shows "Trade ETH" instead, the in-app sheet). | `GET /api/charts/candles` |
| **Chat** (the speech-bubble icon in a chart's bar) | That market's open room, the same one as `pantessa.com/t/<SYMBOL>?tab=chat`. Anyone reads it, logged in or not. A connected account writes one line of up to 500 characters and can take its own message down. Read again every 2 seconds while open. | `GET /api/symbol-chat`, `POST` and `DELETE /api/app/chat` |
| **Wallet** (switch on only) | The total in dollars, Send and Receive, and every holding on every chain the site covers, richest first. Small balances and the activity list are one tap away. Send: ETH or USDC on Base to an address, checked by the app and confirmed with Face ID. | `GET /api/wallet`, Base RPC |
| **Ask** (switch on only; an icon at the top right of Markets and Wallet) | One typed sentence. "Swap $1.32 worth of ETH to USDC on base" opens the trade sheet on its review; "send 5 USDC to 0x…" opens the send sheet on its review; anything else opens pantessa.com with the words typed in. | `GET /api/quotes` |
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

That runs the unit tests (281 on 2026-11-30: decoding against saved real
responses, number formatting, the market list, connecting (PKCE, pair codes, `pantessa://`
links, sign out, 401), the wallet against a `MockSigner`, and every check the trade guard
makes) and the UI tests (25 on 2026-11-30): the live-site tests, the account flow's doors and
sign-out (`OneFlowUITests`), the trade sheet's demo, and 4 connect flows that are skipped
unless a local server is named (see "Trying it against a local server").

`ReleaseShapeUITests` checks a Release build (read-only promise, hand-off, no trade button).
It is skipped unless `TEST_RUNNER_RELEASE_CHECK=1`; the unit tests do not build in Release,
so run it from a Debug `build-for-testing` whose `.xctestrun` has `UITargetAppPath` pointed
at the Release `Pantessa.app`, with `xcodebuild test-without-building -xctestrun …`.
Point every `__TESTROOT__/Debug-iphonesimulator/Pantessa.app` in that copy at the Release app
(`UITargetAppPath`, `DependentProductPaths`, `TestHostPath`), not only `UITargetAppPath`: with
only that one changed the Debug app was installed and the test failed on the debug switch
(lane finish, 2026-11-30).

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
| `-chartScroll bottom`, `-scrollBottom YES`, `-kitScroll id` | scroll for a screenshot (`-holdCandle` is gone: use `-chartCrosshair N`, see "Chart") |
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
| `-ask "<sentence>"`, `-askGo YES` | open the Ask prompt with a sentence typed in; run it. With `-tradeDemo entry` or `-sendDemo entry` the sheet it opens is the demo one |
| `-sendDemo entry\|review\|done\|checksum\|nogas\|toomuch\|unconfirmed\|unknown\|rejected` | with `-tab wallet`: the send sheet in a state, with `MockSigner`, made-up balances and the "Demo, nothing is sent" band |
| `-tradeDemo entry\|review\|signing\|done\|blocked\|failed\|reconfirm\|unconfirmed\|unknown\|noprice\|shape\|mismatch\|held` | the trade sheet in a state, with `MockSigner` and the "Demo, nothing is sent" band |
| `-walletSpike YES` | wallet diagnostics (real Coinbase calls on tap) |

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
| Expand button (top left of the plot) | full screen in portrait, with the same gestures (no landscape) |

With Reduce Motion: no inertia, no rubber band, no candle entrance, no outcome-region growth, no
level draw-in, no animated page scroll to a card; positions jump (checked on a recording, 2026-11-30).
VoiceOver's scrub (two-finger Z) closes the card under the chart and dismisses the crossing banner.

### What the chart shows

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
  with its price in a tag on the price axis and its distance from the price. The tag is the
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
| `-levels 1600,1650`, `-pricePress p`, `-levelsMove YES`, `-levelsListOpen YES` | levels; the price card; its move state; the list |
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
one thing: a spot swap between ETH and USDC on Base, through Uniswap, at a 0.2% fee. Every
other market, every other chain, perps, tokenized stocks, bridges, and creator-link trades
(the 0.5% fee with a creator's share) stay on pantessa.com through the hand-off. The sheet
is compiled out of Release builds.

1. **Entry.** Buy ETH (spend USDC) or Sell ETH (in dollars). "In your wallet" shows the
   balance read from Base. No wallet ready: "Log in to trade" opens THE account flow.
   The account and the wallet are different: one sentence, no Review button.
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

**After an unseen outcome** (`Wallet/Guard/SendHold.swift`, the hold Send has). Three endings
leave the app not knowing whether a transaction landed: the wallet's answer was lost after it
was asked to sign ("We could not confirm whether your swap was sent."), the two nodes did not
agree on the receipt, or no receipt came in time. That sheet sends nothing more, but a person
can close it and open a new one, and the wallet would give the new swap the next transaction
number, so both could land. So before each approval and each swap the executor reads the
wallet's transaction number from two Base nodes (the sheet says "Checking your wallet on Base",
before Face ID), and on any of those three endings it leaves a marker on the phone with that
number. A clean swap, one Base rejected, and anything refused before the wallet was asked leave
none. The next Review, in a new sheet or after a relaunch, asks the two nodes what became of
that number before it asks for a price:

- still pending: "Your last transaction from this wallet may still be on its way. Wait a
  minute, then try again." No review, nothing to confirm.
- mined: "Your last transaction from this wallet did go out. Look at Activity on the Wallet tab
  before you send or trade again." Said once; the next Review goes through.
- unused, with nothing pending, for two minutes: the hold is dropped.
- no number was read, or no node answers: the hold lasts ten minutes.

Continue checks once more that no marker was left since the review was shown. The marker is one
per phone and Send reads and writes the same one: a swap that is held also holds Send, and a
send that is held also holds the trade sheet. A marker left by another wallet holds nothing.
`SendHold.swift` is compiled into every build, as the executor is; nothing in a Release build
makes an executor or a sheet, so nothing there reads a node or writes a marker.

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

- **Where the numbers come from.** `GET /api/wallet?address=0x…`, the read behind the site's
  Wallet panel: every chain the site covers, priced. Public by address; no token is sent. Read
  when the tab comes on screen (not again within 30 s), on pull to refresh, and twice after a
  send. A failed refresh keeps the last read and says so. A chain that did not answer is named,
  never shown as zero.
- **Whose wallet.** The wallet on this iPhone. If its session ended but the account is still
  connected, the tab keeps reading the account's address, Receive still works, and Send becomes
  "Log in to send" (the account flow, providers only). When the account and the wallet are
  different addresses the tab says so and Send is off.
- **Names anyone can make up.** Anyone can send a wallet a token named like a web address or a
  sentence. A holding whose symbol is not 1 to 12 letters, digits, `_` or `-` is not listed; in
  the activity list it reads "Received a token". On Base a token called USDC at any address but
  the real one is not listed, nor is anything called ETH that is not the chain's own coin. An
  activity row's link is built in the app from the chain and the hash (basescan, etherscan,
  arbiscan, Optimism's etherscan, Robinhood Chain's blockscout); the link the site sends is
  never opened. The other side of a transfer is shown only when it reads as an address.
- **Receive** is the same screen as before (QR, Copy, Share, "Only send assets on Base to this
  address.").

**Send** is a sheet with two screens.

1. **The form.** USDC or ETH, an amount in the token's own units, and the recipient (typed, or
   Paste, which also takes the `ethereum:0x…@8453` form other wallets show). "Max" for USDC only:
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
no retry.

**After an unseen outcome** (`Guard/SendHold.swift`). That send leaves a marker on the phone with
the transaction number it would have used. The next Review, even after a relaunch, first asks
two Base nodes what became of that number: still pending, "Your last transaction from this
wallet may still be on its way. Wait a minute, then try again."; mined, "Your last transaction
from this wallet did go out. Look at Activity on the Wallet tab before you send or trade
again." (once, then sending is open again); unused and nothing pending for two minutes, the
hold is dropped. With no number or no node to ask, the hold lasts ten minutes. The trade sheet
leaves and reads the same marker (see "The trade sheet"), which is why the sentences say
"transaction": the one that is held may have been a send, a swap or a swap's approval.

Not built: scanning a QR for the recipient (the camera permission sentence says "pairing code";
it lives in the project file), ENS names, any token or chain beyond ETH and USDC on Base (those
are moved on pantessa.com), a fee estimate in dollars, an address book.

```sh
Scripts/shot.sh out.png -wallet YES -walletPreview ready -demoLinks YES -walletBalances sample -tab wallet
Scripts/shot.sh out.png ... -tab wallet -walletScreen receive|activity
Scripts/shot.sh out.png ... -tab wallet -sendDemo entry|review|done|checksum|nogas|toomuch|unconfirmed|unknown|rejected
Scripts/shot.sh out.png -wallet YES -walletPreview signedout -demoLinks YES -walletBalances sample -tab wallet   # "Log in to send"
```

Nothing here has been sent for real. The first send is the founder's, by hand: see "Before the
first real send".

## Ask (switch on only)

The site's apps page pairs each app's numbers with a chat that turns a sentence into a trade.
The app has the second half, cut to what the phone can check by itself. Code: `Pantessa/Ask/`.

**Where it is.** One icon (the cut tile with a prompt in it) at the top right of Markets, the
home screen, and of Wallet: opposite the account button. It opens a sheet with one text field,
"Go", and three examples that only fill the field. Nothing else is added to either screen.

**What a sentence does** (`AskReader`, pure, in `Ask/AskCommand.swift`):

| Sentence | Result |
|---|---|
| swap / sell / convert / trade / exchange, or buy, between ETH and USDC ("swap $1.32 worth of ETH to USDC on base", "buy $5 of ETH", "sell 0.001 ETH") | the trade sheet, filled in and already on its review when the wallet is ready |
| send / transfer / pay ETH or USDC to an `0x` address | the send sheet, filled in and on its review |
| understood but wrong ("buy 0.001 ETH", a mistyped address, the same token twice) | one sentence in the prompt |
| anything else | "This one runs on pantessa.com." and a button to `pantessa.com/chat?prompt=…`, which types the words in and waits for the person to press send there |

The reader claims a sentence only when it understands every word. One word left over (another
token, another chain, a venue other than Uniswap, "when it hits", "every week", "all my", a
second amount, a name instead of an address) and the sentence is handed off, never run as
something nearby. `AskTests.anythingElseIsHandedOff` pins the list.

Ask signs nothing. It fills in the trade sheet or the send sheet, and those keep every check
they had: the guard, the review, Face ID, the permit. An amount typed in ETH for a swap becomes
dollars at the app's own price, to the cent (the trade sheet is sized in dollars), so the
review may show a hair more or less ETH than was typed; the review is what is signed. Dollars
of ETH in a send become ETH rounded down to six places.

**Chain marks.** Each holding on the Wallet tab, and the Network row of a send's review, shows
the chain's mark beside its name (`Wallet/Tab/ChainLogo.swift`, art in `Assets.xcassets/Chains`,
the site's own set). A chain with no mark shows a quiet dot.

Not built: the apps page's own sections (each app's numbers), the chat's answers to questions,
any token, chain or app beyond ETH and USDC on Base in the app itself, a history of sentences.

```sh
Scripts/shot.sh out.png -wallet YES -walletPreview ready -demoLinks YES -walletBalances sample -ask "swap \$1.32 worth of ETH to USDC on base"
Scripts/shot.sh out.png ... -ask "buy \$5 of ETH" -askGo YES -tradeDemo entry
Scripts/shot.sh out.png ... -ask "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed" -askGo YES -sendDemo entry
Scripts/shot.sh out.png ... -ask "Buy \$10 of AAPL" -askGo YES
```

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
   anything else; do not send again until you have.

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
  App/        entry point, tabs, link router, tab bar glyphs
  Onboarding/ first-run flows (steps = default, A tiles, B account, C link) and the link parser
  Kit/        TESSERA: tiles, mosaic motion, cut-corner card and buttons, launch moment
  Called/     "Called it" record screen
  API/        APIClient (every route the app calls) and the JSON models
  Markets/    catalog, live quotes, list
  Chart/      candle store, candle chart, chart screen
  Account/    THE account flow, the account screen, the wallet switch (Features)
  Ask/        the prompt: the sentence reader, the sheet, the icon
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
Scripts/           update-markets.mjs, shot.sh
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

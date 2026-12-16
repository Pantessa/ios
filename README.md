# Pantessa for iPhone

A small native app (SwiftUI) with two jobs: **check charts** and **watch link progress**.
It reads the JSON routes of https://www.pantessa.com.

There is ONE app (since 2026-12-08: squad ios-seamless). Every build, Debug and Release, has
everything below; there is no development switch any more.

- **A wallet inside the app** (Privy's embedded wallet, `PrivySDK`; Coinbase's `CDPCore` until 2026-12-09) can sign, and ETH's chart
  opens a spot-swap sheet (ETH, WETH, USDC, USDbC and DAI on Base, through Uniswap). The **Wallet** tab shows
  what the wallet holds and can send and receive ETH and USDC on Base. Every send and swap is
  checked by the app and confirmed with Face ID. Every other trade is handed to pantessa.com,
  where the visitor's own wallet signs.
- **One bar.** The search field on Markets is also the question field: what is typed is a
  token first; when it reads as a question, it is a question.
- **Ask**, one typed sentence, opens a trade, a send or a screen; a question it cannot run
  itself is **answered in the app** by the site's chat (`Talk`). The apps a person uses
  (Uniswap, CoW Swap, Aave and the rest) sit behind the prompt and the bar as a row of marks.
  Ask can be reached from the Home Screen, Siri and a link, which only ever TYPE words.
- **Plans** (since 2026-12-15). A sentence like "Lend 50 USDC on Morpho" or "Wrap 0.01 ETH",
  however it arrives, ends in ONE card: what leaves, what arrives, one tile per step, one hold
  and one Face ID for every step. The phone builds every transaction it signs from its own
  compiled-in recipes. Today: wrap and unwrap ETH, and lend USDC or WETH on Morpho and take it
  back, all on Base. See "Plans".
- **The left menu** holds the account, Links and About; the tab bar holds Markets and Wallet.
- A connected account's token (`yfa_`) reads, and writes one thing only: a message in a
  market's open chat (see "Chat").

See "The account flow and the wallet", "The trade sheet", "The Wallet tab and Send",
"Apps", "Ask", "Talk", "Plans", "Reach" and "The menu".

**A Release build can sign.** It starts the real wallet client (Privy). Never install or launch a
Release build in a simulator (agents, screenshots, tests): compile it only (see "Run it").

Started 2026-11-19. Version 1.0 (build 1). iPhone only, portrait, iOS 17 and later.

## What is in it

Two tabs in the bar (Markets, Wallet); Links and About are pages behind the left menu.

| Screen | What it does | Reads |
|---|---|---|
| **Markets** (tab) | Watchlist, Stocks, Crypto, Perps. Live price and day change, refreshed every 20 seconds. One bar, "Search a market, or ask anything" (see "The one bar"). The menu button at the top left. No Ask icon: the bar asks. | `GET /api/quotes`, `GET /api/markets/viz/sparks` |
| **Chart** (tap a market) | Candles at 1m, 15m, 1H, 4H, 1D, 1W, 1Mo. Scroll sideways. Press and hold to read one candle. Star to watch. Ask in the bar; Share at the foot of the page. At the foot of the page, "Trade X": a sheet in the app that asks Buy or Sell and a size in dollars, then shows every way to do it and what the wallet holds for each (see "The asset page's trade"); ETH's button opens the trade sheet, which signs. A market the wallet holds has a "You hold" row under the chart. | `GET /api/charts/candles`, `GET /api/markets/routes`, `GET /api/markets/routes/funding` |
| **Chat** (the speech-bubble icon in a chart's bar) | That market's open room, the same one as `pantessa.com/t/<SYMBOL>?tab=chat`. Anyone reads it, logged in or not. A connected account writes one line of up to 500 characters and can take its own message down. Read again every 2 seconds while open. | `GET /api/symbol-chat`, `POST` and `DELETE /api/app/chat` |
| **Wallet** (tab) | The total in dollars, Send and Receive, and every holding on every chain the site covers, richest first. A holding opens its own page: send it, swap it, see its chart, or move it on pantessa.com. Small balances and the activity list are one tap away. Send: ETH or USDC on Base to an address, checked by the app and confirmed with Face ID. | `GET /api/wallet`, Base RPC |
| **Apps** (one row on the Wallet tab; a row of marks behind the bar and the prompt) | The apps a wallet uses through Pantessa: Uniswap, CoW Swap, Aave, Morpho, Lido, Hyperliquid, Robinhood Chain, NEAR Intents, OpenSea, Snapshot. A picker switches each on or off. An app's page shows what the wallet holds there and the sentences for it, led by the ones the phone can sign itself ("Lend 120 USDC on Morpho", tagged "In the app"); a sentence is typed into Ask. An app that is off but holds this wallet's money is listed too. Nothing on these screens signs. | `POST /api/splash`; Base RPC (a Morpho position, when the list or an app's page opens) |
| **Ask** (the bar's Return on Markets; an icon on the Wallet tab, a chart and a holding's page; answered over any screen) | One typed sentence, read back under the field before Go. "Swap $1.32 worth of ETH to USDC on base" opens the trade sheet on its review; "send 5 USDC to 0x…" opens the send sheet on its review; "show me BTC" or "receive" opens that screen; "lend 50 usdc on morpho" or "wrap 0.01 eth" becomes a plan on the same sheet (see "Plans"); anything else is a question, answered in the app (Talk), with "pantessa.com" one tap away. | `GET /api/quotes` |
| **Talk** (a question from the prompt) | The question, the answer arriving, a field for the next one. Answers are plain text. An answer the phone's own recipes can do is the plan card, in the conversation. Anything else to sign is one card with the app's mark: "Continue on pantessa.com". | `POST /api/chat` |
| **A plan** (a sheet over any screen; a card in a conversation) | One card for anything that moves money through an app: the words, the one line that will be signed, Leaves and Arrives, one tile per step, the checks behind a tap, and "Hold to sign". One Face ID for every step. It becomes its own receipt in place. | Base RPC (balances, an allowance, a Morpho position) |
| **The menu** (the top-left button, or a drag from the left edge) | The account at its head ("Log in", or who is connected), then Links and About, then the site, X, Telegram, privacy, terms and the version. | |
| **Links** (a page behind the menu) | Signed out: the public board, and the door to connect (sign in, or pair with a computer). Connected: earnings, the funnel across all links (opened, connected, built, signed, settled), signed volume by week, and each link's own progress. | `GET /api/links/board`, `GET /api/intent-links`, `GET /api/intent-links/handle`, `/api/app/token`, `/api/app/me` |
| **About** (a page behind the menu) | What the app is, in two sentences, and contact. The account, the links to the site and the version are the menu's. Debug: the wallet diagnostics. | |
| **"Called it"** (from a chart, or a link) | One X account's calls on one market, judged by what the price did next: called it, missed, no real move, too early to say. | `GET /api/x/record`, `GET /api/x/handles` |

The look is TESSERA (Pantessa = pan + tessera): black ground, flat fills, the cut-corner
tile, Fraunces / Geist / Geist Mono, and tiles that drop and lock (`Pantessa/Kit/`). The tab
bar is the system one, two items, with our own cut-tile glyphs (`App/TabBarLook.swift`) and Geist labels.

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
wallet" below), and "Not now". It moves on by itself once connected. 4 You're set: the picked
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
| `pantessa://connect?…`, `pantessa://pair?code=…` | the account (sign-in return, pair). A pair link under a sheet or the first-run cover waits until Links is opened |
| `pantessa://ask?q=<sentence>`, `pantessa://ask` | the Ask prompt with the words typed in (or empty), in every build. It types; it never runs them. See "Reach" |
| anything else | nothing visible |

`MarketLink` (`Onboarding/OnboardingLogic.swift`) also parses `https://www.pantessa.com/t/<SYMBOL>`
and `/x/<handle>/<SYMBOL>` (and bare `pantessa.com`): that is what universal links will deliver.
They are **not switched on**: that needs the Associated Domains entitlement (a paid Apple
developer team) and an `apple-app-site-association` file on the site. `PantessaTests/DeepLinkTests.swift`
pins every case.

## The wallet provider: Privy

Since 2026-12-09 the wallet is Privy's embedded wallet (`privy-ios` 2.19.1). It replaced
Coinbase's `CDPCore` 0.1.1, which could not do native Sign in with Apple from Swift. One file
talks to the kit: `Pantessa/Wallet/PrivyWallet.swift`. Everything else (the guard, Face ID,
the permit, the hold, the signed message that connects the account) is unchanged.

**What changed for a person**

- **Apple is the system's own sheet** (Face ID, no web page). The app has the Sign in with
  Apple capability (`Pantessa.entitlements`).
- Google and email work as before. Google returns on the `<bundle id>` URL scheme.
- **A Privy wallet has a different address from the Coinbase one** the same sign-in opened
  before, and from the one the website (still on Coinbase) opens. An iPhone that was connected
  with the old wallet is told "That sign-in opens a different wallet" and must sign out first.

**To set it up** (once, in the Privy dashboard; nobody can do it from this repository)

1. `PrivyWallet.appId` and `PrivyWallet.appClientId`: the app ID (App settings > Basics) and
   an app client's ID (App settings > Clients). Both are public identifiers. While they are
   empty the wallet says it could not start and nothing from Privy is made.
2. On that app client: allow the bundle ID as an app identifier and as a URL scheme
   (`com.pantessa.app`, and `com.pantessa.app.dev` for a development build).
3. Login methods: email, Google, Apple. For Apple, the Client ID is the app's **bundle ID**,
   not a Services ID.
4. In Apple's developer account the App ID needs Sign in with Apple. Xcode's automatic
   signing adds it on the first build to a phone.

**Not proven yet** (nothing has signed in, signed or sent through Privy from this app)

- A sign-in with each of Apple, Google and email, and the wallet it makes.
- The signed message that connects the account: the site must accept Privy's `personal_sign`.
- A send on Base carrying the app's own transaction number.
- MFA: a user who enrolled a second factor is told signing needs a step the app cannot do.
  Privy's kit can ask for one (`PrivyMFAConfig`); the app does not wire it yet.

## Run it

Open `Pantessa.xcodeproj` in Xcode and press Run. One package: Privy's `privy-ios`
2.19.1 (product `Privy`, module `PrivySDK`), the wallet. It is a large share of the app's size (see "Before the App Store").
The first fetch is slow: the package's repository is close to 1 GB.

From a terminal (this Mac's selected toolchain is the command-line tools, so point at Xcode):

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project Pantessa.xcodeproj -scheme Pantessa \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

That runs the unit tests (1484 in 209 suites on 2026-12-15, 977 on 2026-12-08: decoding against saved real
responses, number formatting, the market list, connecting (PKCE, pair codes, `pantessa://`
links, sign out, 401), the wallet against a `MockSigner`, every check the trade and send
guards make, the Ask reader, the one bar's rule, the apps' sentences, the chat client against
fixtures, the ask link, the live price and Coinbase's decimals, the chart's maths, and since 2026-12-15 the plans: the door, the recipes against recorded chain answers, the runner, the card, the reader, the wire, the moves and `PlanJourneyTests`, the whole path at once) and the UI tests (239 in 26 classes on
2026-12-15, 6 of them skipped by design): the live-site tests, the account flow's doors and sign-out (`OneFlowUITests`),
the trade and send demos, the Wallet tab, the menu (`ShellUITests`), the one bar
(`OneBarUITests`), Ask, Apps, Talk, the chart, the Home Screen action and the Shortcuts app
(`ReachUITests`), the paths that cross screens (`CrossScreenUITests`), and 4 connect flows
that are skipped unless a local server is named (see "Trying it against a local server").

Several simulators are often booted on this Mac. Name yours by its UDID
(`-destination "platform=iOS Simulator,id=<udid>"`, `DEVICE=<udid> Scripts/shot.sh …`), never
`booted`: a build installed on the wrong simulator spoils whatever is running there.
The chart tests and most Markets tests read the live site. `ReachUITests` drives Springboard
and the Shortcuts app, which are slow on a simulator that was just made.

**Tests never start the real wallet client (Privy) and never reach the chat.** In a simulator a
Debug launch runs on a stand-in wallet that talks to nothing (signed out; `-walletPreview
ready|mfa|signedout` picks one). The one argument that lets the real client start in a
simulator is `-wallet YES`; `launchForTest` (`PantessaUITests/TestLaunch.swift`) refuses it.
Every `launchForTest` also passes `-liveTicks NO`, so a chart in a test never opens the
venue's trade stream (Coinbase, Hyperliquid) and reads only pantessa.com.
Talk answers from a fixture in any stand-in launch (`-talkFixture`; `-talkLive YES` is the one
way a simulator asks the real site, never in a test). Skipped, each with its reason in the
test: `WalletSpikeUITests.testBadEmailIsRefusedWithReadableError` (needs the real client) and
the two web sign-in sheet tests in `ConnectFlowUITests` (the sheet has no door in the app now:
see "How Links signs in").

**Release.** Never install or launch a Release build in a simulator: it starts the real
wallet client. Compile it only:

```sh
xcodebuild -project Pantessa.xcodeproj -scheme Pantessa -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/rel build
```

`Scripts/release-proof.sh <Release Pantessa.app> <Debug Pantessa.app>` checks the built
binaries in two halves. Part 1, the debug harness: for each launch argument, stand-in, sample
and demo screen it counts hits in both builds, and a line passes only when the Debug build has
the thing and the Release build does not (`LEAK` exits 1). Part 2, the one app: each screen's
type (the wallet, the trade and send sheets, Ask, Apps, Reach) must be IN the Release build
(`MISSING` exits 1). `ReleaseShapeUITests` and `release-shape.sh` are gone: they ran a Release
app in a simulator.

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
| `-tab markets\|wallet\|links\|about` | open on that tab; `links` and `about` open that page over Markets (Back returns) |
| `-menu YES` | the left menu is open at launch |
| `-searchFocus YES`, `-barApp <app id>` | Markets opens with the bar focused (the apps' strip under it); with that app picked in the strip |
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
| `-wallet YES` | in a simulator, lets the REAL wallet client (Privy) start for this launch. Never in a test or a screenshot run. `-wallet NO` is ignored. With no `-walletPreview` and no `-wallet YES`, a simulator runs on the signed-out stand-in |
| `-accountFlowNative email\|code\|working\|notallowed\|attestation\|mfa\|offline\|closed\|ready\|differentwallet`, `-openDetails YES` | the in-app sign-in's states (a stand-in, talks to nothing) |
| `-walletPreview ready\|mfa\|signedout`, `-walletBalances sample\|error\|empty`, `-walletScreen card\|receive\|methods` (on the Wallet tab: `receive\|activity`) | the wallet screens and the Wallet tab (stand-ins) |
| `-walletPlace receive\|activity\|apps\|send\|send:ETH\|holding:<row id>` | with `-tab wallet`: ask the router for that place on the Wallet tab, as another screen would. A row id is `<chain id>:<token address>:<symbol>`, for example `holding:8453:0x0000000000000000000000000000000000000000:ETH` |
| `-walletSent YES` | with `-walletBalances sample`: the Wallet tab as it is right after a send of 5 USDC. Nothing is sent |
| `-appsDemo sample\|empty\|error`, `-appsOn uniswap,aave\|none`, `-appsOpen aave` | the Apps screen's read without the network (a `-walletPreview` run gets `sample` by itself and never reads the site); which apps are on; open on one app's page. With `-tab wallet -walletPlace apps` |
| `-chartIntent YES`, `-intentSide buy\|sell`, `-intentAmount 10`, `-intentGo YES`, `-intentOpen spot:uniswap:8453`, `-intentFixture sample\|unquoted\|perponly\|empty\|hostile\|waiting\|offline\|down\|nomarket`, `-intentDelay 0.1`, `-intentProbe YES`, `-intentLive YES` | with `-chart BTC` (any market but ETH): the asset page's trade opens by itself; the side and the size typed in; "See how" pressed; one way opened; the made-up route table it answers from (a stand-in launch gets `sample` by itself and never reads the site); how long the made-up site takes; record what was asked and where the last button led, for UI tests; read the real route table from a stand-in launch (the made-up address is left out) |
| `-ask "<sentence>"`, `-askGo YES` | open the Ask prompt with a sentence typed in; run it. With `-tradeDemo entry` or `-sendDemo entry` the sheet it opens is the demo one |
| `-askRoute "<sentence>"`, `-askRouteAfter 5` | half a second (or that many seconds) after the prompt's presenter is on screen, ask the router to open the prompt with those words. They are typed in, not run. `-askRoute ""` opens it empty |
| `-askContext market:AAPL` · `holding:USDC:42161` | the same request, as if from that chart or that holding |
| `-askRecents "Show me BTC\|Buy $10 of AAPL"` · `none` | the prompt's recent sentences for this launch only; the phone's own list is neither read nor written. UI tests pass `none` |
| `-askPaste "<text>"` | one second after the prompt opens, set the field in one change, as a paste does. Write a line break as the two characters `\n` |
| `-reachProbe YES` | two invisible accessibility elements on the root that read the last Ask request and the last chart the router was given (UI tests of the ask link, the Home Screen action and the intents) |
| `-sendDemo entry\|review\|done\|checksum\|nogas\|toomuch\|unconfirmed\|unknown\|rejected` | with `-tab wallet`: the send sheet in a state, with `MockSigner`, made-up balances and the "Demo, nothing is sent" band. The Wallet tab opens it by itself the first time it appears, so a test that reaches the tab another way closes that sheet first |
| `-tradeDemo entry\|review\|signing\|done\|blocked\|failed\|reconfirm\|unconfirmed\|unknown\|noprice\|shape\|mismatch\|held\|waiting\|sellexact` | the trade sheet in a state, with `MockSigner` and the "Demo, nothing is sent" band. `waiting`: step 1 confirmed and Base silent, so Close and the swipe are off. `sellexact`: the form on exactly 0.001 ETH. With `-chart ETH` the chart opens it by itself |
| `-walletSpike YES` | wallet diagnostics (in a simulator without `-wallet YES` it shows the client off) |
| `-askSubmit YES`, `-askOutside YES`, `-askApp <app id>` | with `-askRoute`: the request runs the words as if Go were pressed; the request is marked as from outside the app (never run); the prompt opens with that app picked |
| `-appsGallery marks\|strip`, `-appsPicker YES` | with `-tab wallet -walletPlace apps`: every mark at every size, the strip's states; the picker up |
| `-talk "<question>"`, `-talkThen "<next>"`, `-talkDelay <s>`, `-talkApps uniswap,aave\|none`, `-talkContext market:ETH\|holding:USDC:8453` | the Talk screen alone over the app, asking that question; a follow-up; a fixture's delay; the apps that are on; as if from a chart or a holding |
| `-talkFixture reply\|clarify\|chart\|added\|sign\|order\|vote\|plan\|payment\|connect\|signin\|rate\|answers\|empty\|unreadable\|hostile\|long\|slow\|waiting\|offline\|timeout\|down\|wrap\|lend\|aave\|unread` | Talk answers from that fixture (a stand-in launch uses `reply` by itself) |
| `-talkLive YES` | a stand-in launch asks the real site's chat. Never in a test |
| `-planWish "supply morpho USDC 50"` | the REAL plan card for a wish the phone composes (verb, app, token, an amount or `all`), through the real maker, door and runner, on whatever wallet the launch has (a stand-in signs nothing). Not a demo. See "Plans" |
| `-planDemo making\|ready\|ready2\|confirming\|working\|done\|done1\|refused\|refusedOffline\|refusedClose\|failed\|failedRetry`, `-planDemoInline YES` | the plan sheet in that state, from plans made by hand, under the "Demo, nothing is sent" band (holding the button in `ready` plays the run to Done; the demo never calls the runner); the bare card on a plain screen, 340 points wide. `refused` wants `-walletPreview signedout` |
| `-planHoldAt 0.55`, `-planChecksOpen YES`, `-planPlainSign YES` | the hold's fill drawn part of the way; the checks open at launch; the plain "Sign" button VoiceOver gets, without VoiceOver |
| `-planFacts sample\|empty\|offline` | what a stand-in wallet's plan reads from "the chain" (`PlanChainDemo`): `sample` (the default) is 0.05 ETH, 120 USDC, 0.02 WETH, nothing allowed; `empty` a wallet with nothing; `offline` every read fails. A real wallet reads Base |
| `-planPosition sample` | a stand-in wallet has 50.25 USDC lent in the pinned USDC market on Morpho, so "Withdraw all my USDC from Morpho" makes a plan, and Morpho's page offers it |
| `-planRun ok\|slow\|revert\|lost\|expired` | on a stand-in wallet, how a plan's run goes after the hold: the real runner and the real door, with a signer that sends nothing. `ok` (a second a step) by itself; `slow` four seconds a step; `revert` the last step rejected; `lost` the wallet's answer never comes; `expired` the confirmation runs out after the first step |
| `-planSayOffers demo` | the reader reads lend and withdraw of USDC on Morpho, wrap and unwrap, whatever recipes are compiled in (with today's recipes it adds nothing) |
| `-planTalkWallet YES` | with `-talk`: the stand-in wallet is signed in, so a turn carries its made-up address to the fixture and an answer can be read into a plan |
| `-movesDemo YES` | with `-walletPreview ready -walletBalances sample`: a USDC and a WETH holding on Base, a position in Morpho and one finished plan in the activity, with the demo's own offers. Nothing is read or signed |

No argument turns a screen on: every screen is in every build. For the wallet's screens with
made-up holdings, launch with `-walletPreview ready -walletBalances sample` (and `-demoLinks
YES` for a connected account). Never add `-wallet YES`.

`shot.sh` adds `-skipLaunch YES` (no launch mosaic over the shot) unless `LAUNCH=1`.
`xcrun simctl openurl` also works for links, but iOS first shows its own "Open in
Pantessa?" prompt, which a script cannot press; `-open` runs the same router.

`AppStore/screenshots/` holds five 1320 x 2868 captures (the 6.9 inch size App Store
Connect asks for). **Two of them show made-up sample numbers** (the file names say so).
Replace them with real ones, or decide that sample numbers are fine, before uploading.

## The menu

Since 2026-12-08 (squad ios-seamless) the tab bar holds Markets and Wallet only. The rest is
in a menu that slides in from the left (`Pantessa/Shell/`): opened by the menu button
(`menu-button`, top left of Markets and Wallet) or a drag from the left edge (on a pushed
screen and on a chart the back swipe wins); closed by a tap outside (`menu-scrim`), a drag
left, Escape, or picking a row. It is a modal for VoiceOver and honours Reduce Motion. It
never covers a sheet: it is put away when any sheet rises, and refused while one is up.

Top to bottom: the account (`menu-account`: "Log in" with value "Not logged in" when nobody is
connected, which opens THE account flow; "Account, <who>" with value "Connected", which opens
the account screen), **Links** (`menu-links`) and **About** (`menu-about`), then at the foot
the site, X @askPantessa, Telegram, privacy, terms (`menu-site`, `menu-x`, `menu-telegram`,
`menu-privacy`, `menu-terms`, each opened only by a tap) and the version (`menu-version`).

Links and About are pages over the app: they slide in from the right, and Back
(`shell-back`) or a drag from the left edge returns to the tab underneath.
`router.tab = .links|.about` (and `-tab links|about`) opens that page; `router.openChart`,
`router.openWallet` and `router.tab = .markets|.wallet` close it. `RootView.Tab` keeps its four
cases. Tests: `ShellTests`, `ShellUITests`.

The walk that crosses every lane (the bar, an app's sentence, a chart, a question answered,
the menu, Links, About, Wallet, Apps, back to the prompt) is `SeamlessUITests`. The security
fixes of the same squad (a waiting Return, the secret check in both fields, a pair link under
a sheet, the Talk harness without an Objective-C hook) are pinned in
`PantessaTests/FixSeamlessTests.swift` (suites "Fix L1" to "Fix L10"), `FixSecretTests` and
`FixSeamlessUITests`.

## The one bar

Markets has one field, "Search a market, or ask anything" (`Markets/OneBar.swift`, the site's
`searchIntent` rule ported and pinned in `OneBar*Tests`): fewer than 2 characters is a market;
no match, or a `?` at the end, is a question; one word with matches is a market; a first word
like buy, sell, swap, send, what, how, should (the site's list) is a question; otherwise a
market when a match is strong, else a question. Over 40 characters is a question. In market
mode the matches lead and the last row is `Ask Pantessa "<typed>"`; in a question that row
leads. Return does the leading thing: opens the first market, or asks
(`router.openAsk(typed, submit: true)`, the one place `submit` is set). The keyboard does not
force capitals. With the field focused and empty, the apps that are on show as `AppStrip`;
a pick shows that app's starter sentences, and a sentence pressed is typed into the bar,
never run. The bar's cancel is the word "Cancel".

**What typing sends** (`OneBar.lookup`, `OneBar.afterWaiting(for:leading:standing:)`). Typing
in the bar sends one thing only: after a pause of 0.4 seconds, a single word of 2 to 10
letters and digits that the bundled list does not have is sent to pantessa.com's public quotes
route as a symbol, with no token and no wallet address. Not sent: anything with a space, a `?`
or a `$`; a word that opens a sentence (`OneBar.askLead`); a word that starts `0x`; digits
alone. A sentence is never sent by typing; a single word can be (`alice`, or `wh` on the way
to `why`). Return pressed while that lookup is out waits for it for at most 3 seconds, and
only while the bar is still open on Markets with nothing over it.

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
- **The bar**: back, the symbol and name, then three icons: full screen, watch, Ask
  (`AskButton(context: .market(…), compact: true)`). Share is at the foot of the page
  ("Share this chart", `chart.share`). On a bar too narrow for both
  the title keeps the symbol and drops the name whole.
- **The day's change** beside the price keeps the price's own decimals
  (`Format.signedPrice(_:beside:)`): "+$0.20" beside "$9.22", "+$0.0225" beside "$0.9546". A
  change too small to show reads "$0.00" with no sign.
- **What is yours** (`Chart/Screen/ChartHolding.swift`). When the wallet holds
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
- **Week and month** (1W, 1Mo; 2026-12-16): the route serves nothing longer than a day, so the
  app reads daily candles and folds them (`Chart/History/CandleFold.swift`, called in
  `APIClient`), as the website's chart does. A week opens on Monday and a month on the 1st, both
  at midnight UTC, and the axis labels them in UTC. The first load is 380 days (about 54 weeks
  or 12 months); panning left pages older days as usual. The oldest bucket of a load is dropped
  when its first days were not read, so the next page reads it whole. The month is "1Mo", not
  "1M", because "1m" (a minute) is in the same row. VWAP is not offered on either.
- **Live**: the quote every 20 s; candles every 20 s (1m), 45 s (15m) or 60 s (1h, 4h, 1d, 1w, 1mo).
  Since 2026-12-08, while a crypto or perp chart is on screen the app also listens to the
  venue's own public trade stream for that one market (`Chart/Live/LiveFeed.swift`): Coinbase's
  `ticker` for `<SYM>-USD`, Hyperliquid's `trades` for the coin. Each trade moves the price,
  the day's change and the tag on the axis (at most four times a second) and the newest candle
  (at most once a second); a trade in the next candle opens it without waiting for the poll.
  The socket closes when the chart leaves the screen or the app leaves the front, and comes
  back by itself after a drop (4 s, then longer, a minute at most). The poll keeps running: it
  is the fallback, and it carries the day's reference price. Stocks and indexes have no stream
  and move on the poll only. A Hyperliquid stream whose first trade is more than 5% from the
  polled price is another market answering to the same name, and is dropped.
- **Decimals**: a market Coinbase lists reads at Coinbase's own price step everywhere its
  price shows (UNI "$3.9767", DOGE "$0.14253", BTC "$93,412.55"): the board rows, the chart's
  price line, the held candle, the tags on the axis, the level cards. The table is in
  `Support/PriceTicks.swift` (read off Coinbase on 2026-12-08) and opening a Coinbase chart
  reads that market's step again. Any other market keeps the size rule in `Format.priceDecimals`.
  A failing route waits longer each time (doubling, at most 5 minutes). A series read in
  the last poll interval is shown from memory when you come back to it. After the app sleeps
  past the window, the chart reloads the series (never splices a hole) and drops the
  crosshair, an open measure and the price card.

### Debug launch arguments that work on the real chart screen

Start with `-onboarding off -skipLaunch YES -chart ETH` (any symbol), then add:

| Argument | Does |
|---|---|
| `-chart.timeframe 1m\|15m\|1h\|4h\|1d\|1w\|1mo` | the timeframe |
| `-liveTicks NO` | no trade stream: the price moves on the 20-second poll only (screenshots that must match between runs) |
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
  Links does.

Not built: a link that opens the app on a chat (`?tab=chat` is not read by `MarketLink`), an
unread mark on the icon, reporting a message, hiding a person, admin removal from the app.

## The account flow and the wallet

There is ONE way into an account: `AccountFlow(reason:)` (`Pantessa/Account/`), presented
the same way from the first run, the Links door, the head of the left menu (`menu-account`:
"Log in" when signed out, "Account, <who>" when connected, which opens the account screen),
"This iPhone was removed", a trade and a link. It offers Continue with Apple,
Continue with Google, Continue with email, Pair with your computer, and "Use an access key".
There is ONE sign-out, `Account.signOut()`: it revokes the device token on the site, signs
the wallet out (when there is one), clears the account's watchlists and links.

**One app, and the simulator rule** (`Account/Features.swift`). The wallet is in every
build; nothing hides it. The one decision left is which wallet client a launch may start.
`Features.realWalletClient`: a Release build, always; a Debug build on a real iPhone, always;
a Debug build in a simulator, only when launched with `-wallet YES`. Otherwise
`AppWallet.shared` answers "switched off" before anything from Privy is made, and `RootView`
injects the stand-in (`PreviewWalletBackend`, talks to nothing; `-walletPreview
ready|mfa|signedout` picks its state, signed out by default). So agents, screenshots and tests
start nothing from Privy.

- **The wallet's sign-in**: `RootView` makes ONE `WalletSignIn` (`Wallet/WalletSignIn.swift`,
  the adapter that makes `AppWallet` the flow's `NativeSignIn`) and injects it with
  `.nativeSignIn(...)`, and puts the `AppWallet` in the environment. Apple opens the
  system's own Sign in with Apple sheet (made by Privy's kit, no web page); Google opens the
  system web sign-in sheet and returns on the `<bundle id>` URL scheme; email asks
  for the address, then the 6-digit code (`.oneTimeCode`, so iOS offers it from Mail). When the
  wallet is ready the flow gets the device token by a signed message, with no web page (wire B:
  `POST /api/app/siwe/nonce`, the EIP-4361 message signed by the wallet,
  `POST /api/app/siwe/token`), adopts the SAME read-only `yfa_` token, shows "Connected" and
  closes. Every wallet problem (allow-list, attestation, MFA, network…) is one sentence with
  "Details" (the raw text) and "Try again"; a closed sheet is "Sign-in closed. Nothing
  changed." The flow's promise: "Your wallet is yours alone. Pantessa never holds your money,
  and every trade asks you first."
- **The web sign-in sheet** (`/app/connect?start=apple|google|email`, below) is still in the
  code, but nothing in the app opens it while `RootView` injects the wallet: the three
  provider buttons always use the in-app sign-in. Pairing and the access key are unchanged.
- **Face ID for a new device token.** A deliberate sign-in connects with no Face ID for five
  minutes at most (`AppWallet.freshFor`); after that a new device token needs Face ID or the
  passcode. An email sign-in loads the account once (the kit's own "signed in" event is
  ignored while the code is being checked).
- **The account screen** calls the address "Wallet" only when this iPhone holds that wallet
  (the rule of the Wallet tab, `WalletOwnAddress`); on a paired or web-signed-in phone it is
  "Account".
- **A relaunch** restores the wallet with no screen. The account stays connected on its token
  either way; if the wallet session expired the account screen shows "Log in again to sign"
  (the flow, providers only) and nothing interrupts.
- **This iPhone was removed** (a 401): the account signs out with one sentence and "Log in
  again", but the wallet session is kept, so "Log in again" is one tap: the
  flow signs a new message and connects. Only `Account.signOut()` ends the wallet session.
- **The wallet's screens**, from the account screen's "Wallet on this
  iPhone": the wallet card (short address with copy and the full address, the sign-in it was
  made with, ETH and USDC on Base read from `mainnet.base.org` through `EvmRPC`, no USD and no
  portfolio total), **Receive** (a CoreImage QR of the address, black on white with a quiet
  zone, Copy, Share, "Only send assets on Base to this address."), **Sign-in methods** (Add
  Apple / Add Google through Privy's linking; "Manage on pantessa.com" opens
  `/dashboard#sign-in-methods`), and **Signing**: "Ready to sign", or "Signing needs a second
  step this version of the app cannot do yet." when the user has MFA enrolled (SDK 0.1.1 cannot
  answer the MFA prompt). There is no send, swap or transfer button in these screens; sending
  is on the Wallet tab (below).

Launch arguments for this (Debug only):

```sh
Scripts/shot.sh out.png -accountFlow manual|links|reconnect|trade|firstrun   # the flow, on the stand-in
Scripts/shot.sh out.png -accountFlow manual -accountFlowNative email|code|working|notallowed|attestation|mfa|offline|closed|ready
Scripts/shot.sh out.png -accountFlow manual -accountFlowNative mfa -openDetails YES   # Details open
Scripts/shot.sh out.png -accountFlowState waiting|finishing|closed|failed|connected
Scripts/shot.sh out.png -demoLinks YES -accountFlow manual -walletPreview ready|mfa|signedout   # account screen
Scripts/shot.sh out.png -demoLinks YES -walletPreview ready -menu YES      # the menu, connected
Scripts/shot.sh out.png ... -walletPreview ready -walletBalances sample|error -walletScreen card|receive|methods
Scripts/shot.sh out.png -accountRemoved YES -tab links                  # the removed-phone notice
Scripts/shot.sh out.png -walletSpike YES                                 # wallet diagnostics, client off (also About → Debug)
```

`-accountFlowNative` and `-walletPreview` are stand-ins that talk to nothing (no Privy, no
site). The Privy dashboard must list the build's bundle ID and URL scheme before a sign-in
can work: see "The wallet provider: Privy".

## The trade sheet

ETH's chart shows "Trade ETH", which opens this sheet. The sheet (`Pantessa/Trade/`) does
one thing: a spot swap between two of five tokens on Base (see "The pair" below), through
Uniswap, at a 0.2% fee. Since 2026-12-08 bitcoin's chart reaches it too, for cbBTC against
USDC (see "The asset page's trade", slice 2). Every
other market, every other chain, perps, tokenized stocks, bridges, and creator-link trades
(the 0.5% fee with a creator's share) are still signed on pantessa.com; every other market's
chart shows where and how first, in the app (see "The asset page's trade"). The sheet
is in every build; only its demo states (`-tradeDemo`, `TradeDemo`) are Debug only.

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
  still offers the sheet on ETH only (bitcoin's reaches it through its own sheet, for cbBTC
  and USDC, since slice 2 of the asset page's trade), a trade from a creator's link is still refused, and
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
  picks a number of its own and never lets the wallet provider pick one; with none it refuses
  (`SendRefusal.noNonce`) before the backend is touched. Privy takes no idempotency key (the
  permit's id went along as Coinbase's); the fixed number is what stops a repeat from
  becoming a second transaction.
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
`SendHold.swift` is compiled into every build, as the executor and the sheets are: a Release
build reads the node and writes the marker exactly as a Debug build does.
Tests: `PantessaTests/Fix3InFlightTests.swift`, `Fix3ExactSellTests.swift`, `TradeHoldTests.swift`.

Nothing here has been signed for real. The first trade is the founder's, by hand: see
"Before the first real trade".

## The Wallet tab and Send

The second of the two tabs, beside Markets, in every build (`WalletTabUITests.testAPlainLaunchHasTheWalletTab`).
Its top left is the menu button. Code: `Pantessa/Wallet/Tab/`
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
- A move, when one of the phone's recipes spends that holding (see "Apps"): one row under Send
  and Swap, the app's mark, the sentence with the real amount ("Lend 120 USDC on Morpho") and
  a chevron. It types the sentence into the prompt. Hidden when the wallet cannot act here.

**An empty wallet** shows "Nothing here yet.", then "Send ETH or USDC on Base to your address.
The app can send and swap those two. Everything else moves on pantessa.com.", and Receive as
the only button. No Send with nothing to send, and no way to buy with a card.

**After a send** the Activity row carries "Sent 5 USDC" on its right and the activity list has
the send on top, with a basescan link built in the app from the hash. The phrase leaves when
the site's activity read lists the same transaction, or after an hour. It is kept in memory
only (a relaunch forgets it) and only for the wallet it was sent from. A send made through Ask
is noted the same way. The tab notes a send when its sheet closes, from the model it kept.

**A finished plan** is one row in the activity list, in its place by time: the app's mark, the
phone's own sentence for what was signed (`PlanReceipt.line`, never the typed words, which
stand under it, small, only when they differ), "Base · <date>", and a Basescan link for its last
hash, built in the app. The chain's own row for the same transaction is hidden only when the
plan's row says that very amount of that very token. Receipts are read from `PlanLedger` on
this phone.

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
Scripts/shot.sh out.png -walletPreview ready -demoLinks YES -walletBalances sample -tab wallet
Scripts/shot.sh out.png ... -tab wallet -walletScreen receive|activity
Scripts/shot.sh out.png ... -tab wallet -walletPlace holding:8453:0x0000000000000000000000000000000000000000:ETH   # a holding's page
Scripts/shot.sh out.png ... -tab wallet -walletSent YES                                    # right after a send
Scripts/shot.sh out.png -walletPreview ready -demoLinks YES -walletBalances empty -tab wallet     # the empty wallet
Scripts/shot.sh out.png ... -tab wallet -sendDemo entry|review|done|checksum|nogas|toomuch|unconfirmed|unknown|rejected
Scripts/shot.sh out.png -walletPreview signedout -demoLinks YES -walletBalances sample -tab wallet   # "Log in to send"
```

Nothing here has been sent for real. The first send is the founder's, by hand: see "Before the
first real send".

## Apps

Added 2026-12-08, slice 1 of bringing the site's apps to the phone. The site's apps page lets a
person pick apps and, for each, see what they hold there and press a sentence that the chat
turns into a trade. The phone has the picking and the looking. What it signs itself is a swap on
Base (see "The trade sheet"), a send of ETH or USDC, and since 2026-12-15 the plans: wrap and
unwrap, and lending on Morpho (see "Plans").

**The apps come to you (2026-12-15).** From what the wallet holds on Base and what the recipes
offer, the phone writes whole sentences with the real amount (`Pantessa/Moves/`): "Lend 120
USDC on Morpho" on a USDC holding's page, "Unwrap all my WETH" on WETH's, and on Morpho's page
"Lend …" and, when the wallet has money there, "Withdraw all my USDC from Morpho", each tagged
"In the app" and listed before the starter it replaces. A row is typed into the prompt, never
run. Rules (`MovesTests`): a token on Base at the phone's pinned address, worth $1 or more;
ETH never gets a row (it pays the fees); a holding's page shows only what spends that holding;
at most three rows; the amount rounded down to what a person would type; no rate, "best" or
"earn" in a sentence. An app that is switched off but holds this wallet's money is listed
after the apps that are on. To know whether "Withdraw" shows, opening (or pulling) the Apps
list or an app's page reads the wallet's Morpho position from Base, at most every 30 seconds;
the Wallet tab itself reads nothing new.

**Slice 2 (2026-12-08): Uniswap's page has a "Swap" button.** It opens the Wallet tab's own
trade sheet, through the same door the wallet's rows use, on "Buy ETH with USDC"; the pair is
then picked in the sheet ("The pair", under "The trade sheet"). No other app's page has it.

- **Where.** One row, "Apps", on the Wallet tab above Activity, with the marks of up to four
  apps that are on. Behind the prompt and behind the bar (focused and empty), the apps that are
  on sit as one row of marks, `AppStrip` (`Apps/AppStrip.swift`, identifiers `app-strip`,
  `app-strip-<app id>`, `app-strip-edit`); a picked mark says its name beside it, and its
  sentences (`AppStarters`) replace the examples. A sentence pressed is typed in, never run.
  At rest no screen gains anything.
- **The list.** One line per app that is on: mark, name, what it does, and one figure when the
  site has one (what is supplied, staked, held). "Add or remove apps", the list's last line, opens the picker: ten
  apps, a switch each. Three are on at first (Uniswap, CoW Swap, Aave); the choice is kept in
  `UserDefaults` (`apps.on`). One store for the whole app (`AppsStore.shared`), so a switch in
  the prompt's picker shows at once in Wallet › Apps.
- **An app's page.** The site's cards for this wallet in that app, folded into one shape: a
  headline figure, up to six rows, then up to six sentences: the wallet's own first, then the
  app's starters (`AppStarters`, the site's `SOURCE_PREVIEWS` in the phone's words, each
  through `AppAskRule`). A card with nothing in it is its short
  title and its sentences. Pull down to read again.
- **A sentence.** Pressing one types it into Ask (`AppRouter.openAsk`). Ask reads it back and the
  person presses Go: a swap on Base between two tokens the app swaps opens the trade sheet on its review, and
  anything else is a question answered in the app (Talk). Nothing runs from the page.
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
- **Release.** The Apps screens are in every build. The gallery (`Apps/AppsGallery.swift`) and
  the sample data are Debug only.
- **The marks** are one-colour drawings from the site's `components/protocol-marks.tsx`, sized
  so they sit optically even in a strip: crop the SVG to a square viewBox centred on its ink;
  side = the ink's longer side divided by `sqrt(0.49 / q)`, where `q` is the square root of the
  ink's area over its longer side, then adjust by eye; `AppMarkTests` says whether it sits in
  the band. `AppMark(app:size:plate:)` is in `Apps/AppMark.swift`.
- **Not there yet.** NEAR Intents sends no card, so its page shows only its starters. No card shows a chart of
  its numbers. The app list is compiled in (`AppCatalog`), not read from the site's directory.

Code: `Pantessa/Apps/` (`AppCatalog`, `AppTiles`, `AppsStore`, `AppsScreen`, `AppStrip`,
`AppMark`), marks in `Assets.xcassets/Apps`, tests `AppsTests`, `AppStartersTests`,
`AppStripTests`, `AppsOneListTests`, `AppMarkTests`, `AppCatalogCoverageTests` and `AppsUITests`.

```bash
Scripts/shot.sh out.png -walletPreview ready -demoLinks YES -walletBalances sample -tab wallet -walletPlace apps
Scripts/shot.sh out.png ... -tab wallet -walletPlace apps -appsOpen aave      # one app's page
Scripts/shot.sh out.png ... -tab wallet -walletPlace apps -appsOn none        # every app off
Scripts/shot.sh out.png ... -tab wallet -walletPlace apps -appsGallery marks  # every mark, every size
Scripts/shot.sh out.png ... -tab wallet -walletPlace apps -appsPicker YES     # the picker
Scripts/shot.sh out.png ... -tab wallet -walletPlace apps -appsOn uniswap,near -appsOpen near   # a page with nothing held
```

## Ask

The site's apps page pairs each app's numbers with a chat that turns a sentence into a trade.
The app has the second half, cut to what the phone can check by itself. Code: `Pantessa/Ask/`.

**Where it is.** On Markets the bar is the way in: a sentence typed there that reads as a
question, then Return, opens the prompt and runs it as if Go were pressed (`submit`; see "The
one bar"). The Ask icon (the cut tile with a prompt in it) is at the top right of the Wallet
tab, in a chart's bar and on a holding's page; Links and About have none. The icon opens a
sheet with one text field, "Go", the apps that are on as a row of marks (`AppStrip`), and
examples that only fill the field. Pick an app and its sentences replace the examples; the
plus ("Add or remove apps"; with every app off it is the strip's only item and reads "Add apps") opens the picker, a sheet whose head is the prompt's and whose
way out is an X (`apps-done`, "Close") (`-askApp <id>` opens the prompt with an app picked).

The prompt is presented ONCE, at the root (`.answersAsk()` on `RootView`, defined in
`Ask/AskSheet.swift`): a request (`router.openAsk`, from the bar, a link, the Home Screen
action, an app's sentence) is answered where the person is, over Links and About too, and
never moves them. The Apps list and an app's page have no Ask icon: their sentences are the
way in.

**It says what Go will do, before Go** (`Ask/AskReading.swift`). As words are typed, two quiet
lines under the field read the sentence back and say where it happens: "Sell $1.32 of ETH for
USDC on Base." / "You review it before anything is signed."; "Opens the BTC chart.";
"Pantessa answers this here." / "Go sends your words to Pantessa. Nothing is signed." (with a
wallet connected: "Go sends your words and your wallet address to Pantessa."); or what to change ("Add who to send to: an address that
starts with 0x."). The line is the reader's own answer put into words, read again on every
keystroke, so it cannot disagree with what Go does. With nothing typed there is no line. While
a sentence the app will run is half typed, the line says it is a question until the last
letter lands.

**It knows where it was opened** (`Ask/AskExamples.swift`). From a chart the examples are about
that market: "Buy $5 of ETH" and "Sell $5 of ETH" on ETH, which the app runs; "Buy $10 of
AAPL" on any other market, which is a question for the chat, and the line says so. From a holding: a swap,
a send and "Chart ETH" for ETH or USDC on Base; for the same tokens elsewhere one sentence
that names the chain ("Swap 5 USDC to ETH on Arbitrum"), so it goes to the chat, never run on
Base.

**Recent sentences** (`Ask/AskRecents.swift`). The last four that led somewhere replace "Try",
with a small "Clear". They are kept in this phone's UserDefaults only. A tap types one back
in. Never kept: a sentence with an address, an `@`, a name with a dot, a run of 20 letters and
digits, a line break, or more than 280 characters; a sentence that became a question is kept
only when the person pressed Go on it and it is two to eleven words long.

**What a sentence does** (`AskReader`, pure, in `Ask/AskCommand.swift`):

| Sentence | Result |
|---|---|
| swap / sell / convert / trade / exchange, or buy, between two of ETH, WETH, USDC, USDbC and DAI ("swap $1.32 worth of ETH to USDC on base", "buy $5 of ETH", "sell 0.001 ETH", "swap 5 usdc to dai"). ETH for WETH is a wrap and goes to the site | the trade sheet, filled in and already on its review when the wallet is ready |
| send / transfer / pay ETH or USDC to an `0x` address | the send sheet, filled in and on its review |
| a sentence one of the phone's recipes takes whole (a **wish**, `Plan/Say/PlanReader.swift`): "lend 50 usdc on morpho", "withdraw all my usdc from morpho", "wrap 0.01 eth", "unwrap all my weth" | read back as "Lend 50 USDC on Morpho on Base." / "You review it before anything is signed."; Go turns the prompt into the plan on the same sheet (see "Plans") |
| chart / price / show me / open (and the like) + a market in the app's list, or the market alone ("chart BTC", "SOL price", "show me AAPL", "bitcoin") | that market's chart, on Markets |
| "receive", "deposit", "my address"; "wallet", "balance"; "activity", "history" | Receive, the Wallet tab, the activity list, through `AppRouter` |
| understood but wrong ("buy 0.001 ETH", a mistyped address, the same token twice) | one sentence in the prompt |
| anything else | "Pantessa answers this here." and, after Go, the Talk screen takes the sheet and the site's chat answers in the app (see "Talk"). "pantessa.com" in Talk's head opens `pantessa.com/chat?prompt=…` with the words typed in, only from that tap |

The reader claims a sentence only when it understands every word. One word left over (another
token, another chain, a venue other than Uniswap, "when it hits", "every week", "all my", a
second amount, a name instead of an address) and the sentence is a question for the chat,
never run as something nearby. `AskTests.anythingElseIsHandedOff` pins the list. The same holds for going
somewhere: a market the app's list does not have, "chart BTC 4h", "receive ETH" and "my ETH"
go to the chat, and a name two markets share names neither.

**A wish** is read as strictly (`PlanReader.read`, which reads only what an offer in
`PlanRecipes.offers` takes, so the next recipe needs no change here). Polite words in front
and behind ("please", "can you", "I want to", "thanks", "now") and "on Base" at the end are
dropped; capitals do not matter. Everything else must fit:

| Sentence | Reads as |
|---|---|
| `lend` / `supply` / `deposit`  MUCH TOKEN  `on` / `to` / `in` / `into`  APP | a lend |
| `withdraw` / `take out` / `pull` / `pull out` / `redeem`  MUCH TOKEN  `from` / `out of`  APP | a withdraw |
| `wrap`  MUCH `ETH`  [`to` / `into` / `as` / `for`  `WETH` or `wrapped eth`] | a wrap |
| `unwrap`  MUCH `WETH`  [[`back`] `to` / `into` / `as` / `for`  `ETH`] | an unwrap |

MUCH is digits ("50", "0.004", ".5"), dollars of a dollar token to the cent ("$50", "50
dollars"; with no token named it is USDC), or all ("all", "all my", "everything", "max").
APP is the app's id or catalog name. A wish is NOT read, and so goes to the chat as before,
with another chain, a schedule ("every week", "when it hits"), a third token, two things at
once, no amount, "about", "half", "50%", "1,000", "50k", an address or a name, a question mark,
any letter that is not plain ASCII, a recovery phrase, or more than 280 characters. Every
sentence the phone writes itself (`PlanWords.sentence`) reads back as the same wish.

**Go on a wish.** With a wallet that can sign, the prompt gives way to the plan on the same
sheet: nothing closes and opens again. Return in the bar opens the sheet straight on the plan.
With no wallet, the send's door: "Log in to your wallet to do this from this iPhone." and Log
in; the plan opens once the log-in closes on a wallet that can sign. While a send, a swap or
another plan has not seen its outcome: "Something you sent is still going through. Try again
when it has landed." From a USDC holding on Base, one example is "Lend 5 USDC on Morpho".

**Return and paste.** Return typed at the very end of the words runs them, as Go does. A line
break that arrives any other way (a paste of several lines, a paste that ends in a break)
becomes a space and waits for Go: pasted text must never run by itself.

**Words from outside the app.** Another screen, a link, the Home Screen action or an intent
can ask for the prompt through `AppRouter.openAsk`. The presenter that is in front, with
nothing over it, opens the prompt with those words TYPED IN. A request may ask to be run
(`submit`, set only by the bar's own Return); a request marked `fromOutside` never runs, its
`submit` is dropped. It never runs words from outside, it waits for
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

**Secrets.** The reader refuses a recovery phrase or a private key typed or pasted into the
prompt (`AskSecret`, `Ask/AskApps.swift`, word list in `Ask/AskSecretWords.swift`).

**Identifiers:** `ask.close`, `ask.field`, `ask.go`, `ask.reading`, `ask.reading.detail`,
`ask.problem`, `ask.outside`, `ask.login`, `ask.app`, `ask.app.sentence`, `ask.app.does`,
`ask.recents`, `ask.recents.clear`, `ask.plan` (the plan on the prompt's sheet).

Not built: any chain but Base, any token beyond the five the app swaps (and ETH and USDC, the two
it sends, and the plans' USDC and WETH) signed in the app itself,
dollars on the review of a send that was sized in dollars.

```sh
Scripts/shot.sh out.png -walletPreview ready -demoLinks YES -walletBalances sample -ask "swap \$1.32 worth of ETH to USDC on base"
Scripts/shot.sh out.png ... -ask "buy \$5 of ETH" -askGo YES -tradeDemo entry
Scripts/shot.sh out.png ... -ask "send 5 USDC to 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed" -askGo YES -sendDemo entry
Scripts/shot.sh out.png ... -ask "Buy \$10 of AAPL" -askGo YES
Scripts/shot.sh out.png ... -ask "show me BTC" -askGo YES -tab wallet       # lands on the BTC chart
Scripts/shot.sh out.png ... -askRoute "buy \$5 of ETH"                       # through the router: typed, not run
Scripts/shot.sh out.png ... -askRoute "" -askContext market:AAPL            # the prompt as a chart opens it
Scripts/shot.sh out.png ... -askRecents "Show me BTC|Buy \$10 of AAPL" -askRoute ""
Scripts/shot.sh out.png ... -askRoute "what is staking" -askSubmit YES -talkFixture reply   # a question, answered from a fixture
Scripts/shot.sh out.png ... -askRoute "buy \$5 of ETH" -askOutside YES     # marked as from a link: typed, never run
Scripts/shot.sh out.png ... -ask "lend 50 usdc on morpho"                  # a wish read back
Scripts/shot.sh out.png ... -ask "lend 50 usdc on morpho" -askGo YES       # the plan takes the sheet
Scripts/shot.sh out.png ... -askRoute "wrap 0.01 eth" -askSubmit YES        # Return in the bar: straight to the plan
```

## Talk

Added 2026-12-08 (squad ios-seamless). A question the phone cannot run itself is answered in
the app by the site's chat. Code: `Pantessa/Talk/` (`TalkClient`, `TalkAnswer`, `TalkText`,
`TalkStore`, `TalkScreen`); the prompt hands the Talk screen its whole sheet.

- **What a turn sends.** One `POST https://www.pantessa.com/api/chat`, the JSON answer, no
  streaming. No `Authorization`, no cookie: the phone's `yfa_` token is never sent. Body:
  `message` (the person's words, at most 1000 characters), `history` (the last 6 answered
  lines, 600 characters each), `activeServers` / `activeServerIds` (the slugs of the apps that
  are on), `turnId`, `walletAddress` (the connected wallet's public address, only when there
  is one) and `workingContext` (the site's own memory, returned unchanged). Nothing else.
- **What an answer may do: nothing by itself.** It is shown as words. Links are not tappable
  (the label, and the host in brackets when it is not pantessa.com); images are dropped; hidden
  and direction-flipping characters are removed; an absurdly long answer is cut. A choice under
  an answer is a button that sends its words only when `AppAskRule.carried` keeps it. A chart
  in the answer is one "Open the chart" row (the sheet closes, then the router opens it). Apps
  the site added show as marks.
- **An answer the phone can do itself** (today: wrap and unwrap ETH, lend on Morpho and
  take it back, on Base) shows the plan card in the conversation. The site's transaction is
  read once into a wish through the phone's recipes (`Plan/Wire/PlanWire.swift`) and thrown
  away; the phone builds its own and signs behind the card's one confirmation. It is read only
  when every transaction in the answer reads strictly on Base, exactly one of them is a recipe's
  and the rest are plain exact approvals, nothing else waits to be signed, the turn carried
  this wallet's address, and the person typed something. The card carries the person's typed
  words only when the phone's own reader reads them as that same plan; words that do not read
  get the phone's own sentence; words that read as a DIFFERENT plan (50 typed, 5,000 built)
  get no card. A choice the person pressed never puts the site's sentence on the card. While
  the plan signs, the conversation does not close; done, the card stays as the receipt.
- **Anything else to finish** (a swap on another chain, Aave, Lido, an order, a vote, a
  job, a card payment, a wallet connection, a sign-in): one card with the app's mark,
  "Aave is finished on pantessa.com", and "Continue on pantessa.com", which opens
  `pantessa.com/chat?prompt=<the last words the person typed>`. The app is named from the
  answer's `buildPath` through the phone's own table (`TalkPath.table`); anything not in it
  names no app.
- **Waiting, slow, offline, a limit, a failure** each have their own calm state; a failed turn
  offers "Try again" and "Continue on pantessa.com". The conversation lives while the screen
  is open; it is not kept across launches.

Tests: the "Talk: …" suites in `PantessaTests/TalkTests.swift`, fixtures
`PantessaTests/Fixtures/talk-*.json` (made by hand from the route's code), `TalkUITests`.
A stand-in launch (any simulator launch without `-wallet YES`) answers from a fixture unless
`-talkLive YES`.

```sh
Scripts/shot.sh out.png -talk "what is staking" -talkFixture reply
Scripts/shot.sh out.png -talk "swap 5 USDC to ETH on Arbitrum" -talkFixture sign   # the card, nothing signs
Scripts/shot.sh out.png -talk "what is staking" -talkFixture down                  # a failed turn
Scripts/shot.sh out.png -walletPreview ready -talk "lend 50 usdc on morpho" -talkFixture lend -planTalkWallet YES   # the plan card in the conversation
Scripts/shot.sh out.png -walletPreview ready -talk "lend 50 usdc on aave" -talkFixture aave -planTalkWallet YES     # Aave is finished on pantessa.com
```

## Plans

Added 2026-12-15 (squad ios-plan). Making a transaction on a blockchain is usually a chore:
pick an app, pick a network, approve, wait, confirm again, wonder what was signed. A plan
joins the steps into one thing: **say it, see it, sign it once.** Code: `Pantessa/Plan/`.

**What a plan is.** A wish (`PlanWish`: a verb, an app, a token, an amount or "all", and the
words that started it) built into the transactions that do it (`Plan`: the steps, the one
line, what leaves and what arrives). Whatever door a wish comes through (the bar, the prompt,
an answer in the conversation, a row on a holding's page, an app's page), it ends in the same
card. A plan is one step, or an exact approval and the step it is for, never more
(`SendGuard.planMostSteps`).

**The phone builds what it signs.** A recipe compiled into the app (`PlanRecipe`) builds each
transaction from the wish and its own pinned addresses, then reads its own bytes back
(`reading(of:wallet:)`, strict: one byte it does not understand and the answer is nil). The
maker (`PlanMaker.make`) keeps a plan only when every step reads back, through every recipe,
as what the plan says. The site's chat understands loose words; a transaction it built is
never signed, stored or shown here. At most one is read into a wish and thrown away, and the
phone builds its own from that wish (see "Talk").

**The recipes and their pins** (`PlanRecipes.all`). Adding an app is adding a recipe.

| Recipe | Does | Pinned | Proved in |
|---|---|---|---|
| `WrapRecipe` (`Plan/Guard/`) | wrap ETH (`deposit()`, the exact ETH) and unwrap WETH (`withdraw(uint256)`, no ETH) | the WETH contract on Base, `0x4200…0006` (`PinnedBase.weth`). "All" on a wrap keeps 0.0002 ETH back for fees; an unwrap needs 0.00001 ETH | `PlanWrapTests` (both selectors from Keccak, 41 one-byte changes refused) |
| `MorphoRecipe` (`Plan/Recipes/`) | lend USDC or WETH on Morpho (`supply`, after an exact approval when the chain does not already allow it) and take it back (`withdraw` by amount; "all" by shares, so no dust is left) | Morpho's singleton `0xbbbb…ffcb`; two markets, each its whole tuple: USDC backed by cbBTC (id `0x9103…1836`) and WETH backed by cbETH (id `0x8466…fe8c`) (`MorphoPins`) | `PlanMorphoTests`: each tuple is what Base answers for its id (recorded from two nodes), keccak of the tuple is the id, and the bytes match a second encoder's |
| `NameRecipe` (`Plan/Recipes/`, 2026-12-16) | register a Base name, `name.base.eth`: one payable `register(request)`, carrying exactly Base's price, owned by and pointing at this wallet, and made the wallet's name. Plain labels only (a to z, 0 to 9, single hyphens, 3 to 20 characters); 1 to 10 years. Said as "register nate.base.eth" | Base's registrar controller `0xa7d2…b322` and resolver `0x426f…0875`; a price ceiling per year by the label's length | `PlanNameTests`: byte for byte the bytes Pantessa's Basenames MCP builds (free-mcps `services/basenames`, its pinned fixture), one changed byte refused, the door signs only its own sentence |

A recipe's numbers are exact: the line says every decimal place that moves, never less than
the bytes carry. A rate is a fact read from the chain at that moment ("a year now"), only on
a lend.

**A Base name is built twice on purpose.** The builder of record is the Basenames MCP, which
the website and outside agents use. The phone does not sign what a server built, so
`NameRecipe` is its own encoder of the same bytes and its strict reader; the MCP's pinned
fixture is copied into `PlanNameTests`, and the two must agree byte for byte. The door
(`SendGuard`) now lets ETH ride on a registration as well as a wrap, and says what is bought
from the reading: "Pay 0.0001 ETH for 1 year of nate.base.eth". The price is read from two
Base nodes; no card or search screen for names is built yet, only the sentence.

**Where the facts come from** (`Plan/Guard/PlanChain.swift`). Balances, an allowance and a
recipe's view calls are asked of two public Base nodes at once (`mainnet.base.org` and
`base-rpc.publicnode.com`), and both must give the same answer; when they are a block apart,
both are asked again at the lower block. An empty answer is unreadable, never zero. A test
process never reaches a node. A stand-in wallet is answered from `PlanChainDemo`, from no
network.

**The door** (the "A plan" section of `Wallet/Guard/SendGuard.swift`). Before Face ID is
asked, `SendGuard.confirm` reads every step again through the registry and refuses (`plan-unread`)
a plan with no steps or more than two, a step on another chain or written any way but the
one canonical way, a step no recipe (or the wrong recipe) reads, ETH on anything but a wrap,
an approval that is unlimited, last, for another spender, token or amount than the step after
it, a last step that is not what the wish asked, or a line that is not the phone's own sentence
for the plan. Then the wallet: nobody logged in is `no-wallet`, a plan made for another
wallet is `plan-wallet`. Face ID says the door's own sentence ("Lend 50 USDC on Morpho"), and
everything is checked again after it.

**One confirmation, 180 seconds.** One hold and one Face ID cover every step
(`PlanConfirmation.lifetime`, 180 s, counted on two clocks, one of which keeps counting
while the phone sleeps). Each step still gets its own permit (`SendGuard.issue(forStep:of:confirmation:)`),
in order and once: another plan, even one byte different, is `plan-changed`; out of order or
twice is `plan-order`; too late is `plan-expired`. The permit carries the bytes the door
read, and the signer's floor (`SendFloor`) refuses anything else. A run that ends, however it
ends, closes its confirmation (`SendGuard.end`).

**The runner** (`Plan/Run/PlanRunner.swift`), modelled on the swap's executor, with the same
pieces: the hold marker (`SendHold`), the transaction number from two nodes, the receipt two
nodes agree on, `WalletTraffic`, `SendFloor`. Its states: ready, confirming, working (checking
the wallet, approving or sending, waiting for Base, one step at a time), done (with a receipt),
failed. Rules: the marker is written before the wallet is asked and cleared only on an
outcome that was seen; nothing is sent twice and nothing retries by itself; if the app has
left the screen since the hold, no new step is asked for. Its failure sentences are plain and
say where the money is, for example:

- "The network rejected the lend." / "The approval went through; the lend did not. Your
  50 USDC is still in your wallet; only the network fee was spent."
- "Your confirmation ran out before the lend could be sent." (the card makes the plan
  again; the chain now allows the amount, so it is one step)
- "The app left the screen before the lend could be sent, so it stopped."
- "We could not confirm whether your lend was sent." Terminal: no retry, the marker stays,
  and it never says "nothing was sent". Look at Activity first.

A finished plan is kept on this phone only (`PlanLedger`, `UserDefaults` key
`plan.ledger.v1`: the words, the line, the app, the wallet, the hashes and the time; never a
balance or a secret), 50 a wallet.

**The card** (`Plan/Card/`: `PlanCard`, `PlanSheet`). Top to bottom, and nothing else at rest:
the person's words (small, and left out when they are exactly the line), the one Fraunces
line, Leaves and Arrives in Geist Mono (and Rate on a lend), the mosaic (one tile per step,
with one small word under each: ALLOW, LEND, WITHDRAW, WRAP, UNWRAP), one line "N checks
passed on this iPhone" that opens the checks, and **Hold to sign**. Hold 0.7 s; let go early
and nothing happens. A tile not sent is an outline, the step in hand is lifted violet, a step
that landed drops into its seat green, a step that stopped is outlined in magenta. VoiceOver
and Switch Control get an ordinary "Sign" button. While a plan runs the sheet cannot be
swiped away. Done, the card is its own receipt: every tile set, the time, one hash per step
with a link to Basescan. In a sheet it sits under "Plan"; in a conversation it is a card of
its own. Identifiers: `plan.sheet`, `plan.card`, `plan.close`, `plan.words`, `plan.line`,
`plan.leaves`, `plan.arrives`, `plan.rate`, `plan.mosaic`, `plan.checks`, `plan.sign`,
`plan.status`, `plan.making`, `plan.done`, `plan.done.close`, `plan.hash.<n>`, `plan.failed`,
`plan.failed.money`, `plan.failed.close`, `plan.retry`, `plan.refused`, `plan.refused.close`,
`plan.login`, `plan.demoBand`.

**Where a wish can come from.**

- Words typed in the app: the prompt's Go, or Return in the bar (`PlanReader`, see "Ask").
- A row the phone composed from what the wallet holds (`Pantessa/Moves/`): on a holding's
  page and an app's page. A row is typed into the prompt, not run; Go makes the plan.
- An answer in the conversation that the phone's recipes read (`PlanWire`, see "Talk").
- A recipe's own reading (`wish(in:)`).

**Where it never can.** Words from outside the app (a link, the Home Screen action, Siri and
the Shortcuts app) are typed under "These words came from a link" and never run, so never
become a plan by themselves. The site's text never becomes the words on a card or a receipt:
a choice the person pressed carries the phone's own sentence. `PlanJourneyTests` pins every
sentence the phone writes through the reader, the maker, the door and the runner, and the
same through the wire, with only the chain, the signer and Face ID faked.

**Not built.** Any chain but Base, typed-data signing (CoW orders, Hyperliquid, votes), a
plan of three steps, Aave and Lido (the site's are on Ethereum). Those are finished on
pantessa.com, and the card says so.

```sh
Scripts/shot.sh out.png -walletPreview ready -walletBalances sample -planWish "supply morpho USDC 50"
Scripts/shot.sh out.png ... -planWish "wrap weth ETH 0.01" -planRun slow
Scripts/shot.sh out.png ... -planWish "withdraw morpho USDC all" -planPosition sample
Scripts/shot.sh out.png ... -planDemo done                          # a state, made by hand
Scripts/shot.sh out.png ... -planWish "wrap weth ETH all" -planFacts empty   # a refusal
```

## The asset page's trade

Added 2026-12-08, slice 1. A chart's "Trade BTC" button used to open pantessa.com in Safari.
It now opens a sheet in the app. Code: `Pantessa/Intent/` (`IntentWish`, `IntentFunds`,
`IntentWays`, `IntentClient`, `IntentSheet`, and the Debug-only `IntentDemo`).

**Slice 1 reads. It builds nothing, signs nothing and sends nothing.** The last step of a way
is pantessa.com, one tap away, with one sentence typed in. Signing in the app comes venue by
venue, each after its own security review. **Slice 2 (below) is the first: bitcoin through
Uniswap on Base.**

1. **What do you want.** Buy or Sell, and a size in dollars ($1 to $100,000, to the cent; the
   site's route table is sized in dollars and reads anything outside that range as $50, so the
   phone refuses it first). On Sell, when the wallet holds the market, "You hold" and an "All"
   button that types what it is worth. "See how" is the only thing that asks the site anything.
2. **How it gets done.**
   - *What can pay* (a buy) or *What you hold* (a sell): the wallet's own holdings that fit,
     from the app's one wallet read (`WalletStore`), richest first, four at most, and one
     sentence when no one holding covers the size. Signed out: one "Log in" button.
   - *Ways to do it*: every venue and chain the site can do it on, each with what comes
     back and where the wallet stands ("You hold 12.50 USDC here", "No USDC on Ethereum
     yet"). The ways the wallet can pay for now come first, then money it can bring from
     another chain (NEAR Intents, LiFi), then the rest in the site's order. A row opens to
     the price, the least received, Pantessa's fee, the network fee, what would be signed,
     and "Continue on pantessa.com" with the sentence it carries shown under it.

**The venues and chains** are the site's own: Uniswap on Base, Ethereum, Arbitrum and
Optimism; tokenized stocks on Robinhood Chain; perps on Hyperliquid (tagged "Perp": a long
or a short, not the coin). Limit orders, lending, staking, stops and the card are in the
site's table and are left out here: they are not a buy or a sell at the market. ETH's chart
keeps its own button and the trade sheet.

**What leaves the phone**: two GETs to pantessa.com (`IntentClient`), both public reads that
build nothing. `GET /api/markets/routes` carries the ticker, the size and the price the chart
shows. `GET /api/markets/routes/funding`, for a buy with a wallet connected, adds that
wallet's public address in the query, as `GET /api/wallet` already does. No `Authorization`,
no cookie; the `yfa_` token is never sent. A stand-in wallet's made-up address never goes to
the live site.

**What an answer may do: nothing by itself.** A venue or a chain is shown only when the phone
has it in its own table, under the phone's own name. A row's title is the phone's words; the
site's label is never shown. The sentence a swap, a stock or a perp hands to pantessa.com is
composed on the phone from the side, the digits typed, the ticker and the phone's name for
the chain; the site's sentence is used only for a row that brings money from another chain,
and only when `AppAskRule.carried` keeps it and it names this market. Estimates are one
cleaned line each, never a link. A row with a fee above 1%, or none, is dropped.

Not yet: signing any way but bitcoin's on Base in the app (slice 2); a size in the token;
limit orders; ETH on this flow. The funding rows have been read against the site's code and a
made-up table only: a real answer needs a real wallet's address, and no agent has one.

### Slice 2: bitcoin on Base, signed in the app (2026-12-08)

**It changes the guard and the trade sheet, so it needs a fresh security review before it
ships.** No agent signed or sent anything; every run was on stand-ins.

On bitcoin's sheet the row "Uniswap on Base" is tagged "In the app". Opened, its first button
is **"Review in the app"**; "Or continue on pantessa.com" stays under it. The button opens the
trade sheet over this one, on Buy or Sell with the dollars carried in, and nothing else: the
row decides nothing about what is signed. From there it is the trade sheet as ETH has it:
build (`POST /api/swap/build`), check (`TradeGuard`), review, Face ID, send.

- **What is traded is cbBTC**, Coinbase's wrapped bitcoin on Base, for USDC and back. The
  sheet says so before the review, the review says so, and so does the row. It is not
  bitcoin on the Bitcoin network.
- **The token is compiled in** (`PinnedBase.marketTokens`): address
  `0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf`, 8 decimals. The site has no static entry
  for it on Base (it resolves the symbol through Uniswap's token list), so the figures come
  from two public lists that agree (tokens.uniswap.org, CoinGecko's Base list) and from what
  the site's own builder answered for the symbol. **Nate: please check that address
  yourself before the first real trade** (basescan, "Coinbase Wrapped BTC").
- **The phone asks for "CBBTC", never "BTC".** On Base's open token lists the ticker "BTC" is
  somebody else's token. The guard then checks the address the site answers against the one
  compiled in, in the `expect` object and again in the swap's own bytes.
- **Narrow on purpose.** cbBTC trades against USDC only. It is in no picker, Ask does not read
  it, it cannot be sent, and the five-token swap list is exactly what it was
  (`BitcoinPinnedTests`).
- **The price.** The guard prices a token only at its own market's figure
  (`PinnedBase.market(of:)`, `TradeIntent.referenceMarket`): cbBTC at the app's own BTC quote
  (`GET /api/quotes`, under five minutes old), one cbBTC counted as one bitcoin, within the
  same 2%. ETH's price can never stand in for bitcoin's or the other way round. If cbBTC ever
  leaves bitcoin's price by more than 2%, honest trades are refused too: the guard stops.
- **One change to the price check, for every pair.** The site writes "You get about" cut to
  six places. A dollar of cbBTC (eight places) reads "0.000021" for about 0.00002146: 2.1%
  low, which alone would be refused. The swap's own minimum, read from its bytes, is exact and
  enforced by the router, so the check now counts what comes back as at least that minimum,
  by no more than the one unit of the sixth place the cut can hide. A token of six decimals
  or fewer (USDC, USDbC) is not affected at all, and for ETH and DAI one unit is a millionth
  of a token. `theRoundingAllowanceIsOneUnitAndNoMore`.
- **Sizes.** Dollars, as on ETH's sheet: cbBTC to all eight places, rounded down. **Max** on a
  sale sells all of it exactly (no dust). ETH still has no Max, and WETH is as it was.
- **Hand-off sentences name the wrapped token** on every chain ("Buy $50 of cbBTC on Base",
  "... on Ethereum", "... on Arbitrum"; WBTC on Optimism), from the phone's own table
  (`IntentChain.token`). A sale counts bitcoin the wallet holds as cbBTC or WBTC.
- **Demo.** On a fixture or a stand-in wallet the button opens the sheet from real builds
  (`TradeDemo.market`, behind the "Demo, nothing is sent" band): $25 fits the buy, Max fits
  the sale.

Tests: `PantessaTests/BitcoinFixtures.swift` (three REAL builds from the site's own builder,
run on a Mac with stand-in balances; nothing funded, signed or sent), `BitcoinSwapTests.swift`
("Bitcoin on Base: ..." suites), "Intent: the one way signed on this iPhone" in
`IntentTests.swift`, and three flows in `IntentUITests`.

```sh
Scripts/shot.sh out.png $W -chart BTC -chartIntent YES -intentAmount 25 -intentGo YES -intentOpen spot:uniswap:8453   # "Review in the app"
```

Tests: the "Intent: …" suites in `PantessaTests/IntentTests.swift` (three saved answers from
the live route, `PantessaTests/Fixtures/intent-routes-*.json`), `IntentUITests`.

```sh
W="-walletPreview ready -demoLinks YES -walletBalances sample"
Scripts/shot.sh out.png $W -chart BTC -chartScroll bottom                          # the button, under the fold
Scripts/shot.sh out.png $W -chart BTC -chartIntent YES                             # 1. what do you want
Scripts/shot.sh out.png $W -chart BTC -chartIntent YES -intentAmount 10 -intentGo YES   # 2. how it gets done
Scripts/shot.sh out.png $W -chart BTC -chartIntent YES -intentAmount 10 -intentGo YES -intentOpen spot:uniswap:8453
Scripts/shot.sh out.png $W -chart AAPL -chartIntent YES -intentAmount 10 -intentGo YES  # a tokenized stock
Scripts/shot.sh out.png $W -chart BTC -chartIntent YES -intentAmount 10 -intentGo YES -intentFixture offline
```

(In zsh write `${=W}`: it does not split a variable into words by itself.)

## Reach

Three ways to the prompt from outside the app (`Pantessa/Reach/`, in every build). None can run a sentence, build a trade, sign or send: each one only puts a
person in front of a screen.

- **A link that types.** `pantessa://ask?q=<sentence>` opens the Ask prompt with the words
  typed in; `pantessa://ask` opens it empty. Like `pantessa://pair`, a link never acts by
  itself, because anyone can make one. The parser (`Reach/AskLink.swift`) is strict: no path,
  no other parameter, `q` once. It turns every kind of white space into one space and drops
  control characters and the invisible ones that change how a line looks (zero-width
  characters, direction overrides). More than 280 characters after cleaning is refused whole,
  never cut: half a sentence can mean something else.
- **"Ask" on the Home Screen.** Press and hold the app icon: "Ask", "Type what you want to
  do". It opens the blank prompt. The line is set in code at launch and each time the app
  leaves the screen (`Reach/QuickAction.swift`, with an app delegate, `ReachAppDelegate`).
- **Two intents** for the Shortcuts app, Spotlight, Siri and the Action button
  (`Reach/ReachIntents.swift`): **"Ask Pantessa"** takes a sentence, or none, and gets the
  link's cleaning and cap; **"Open a chart"** takes a symbol or a market's whole name and asks
  "Which market?" when given none.

The link goes through `route(_:)` in `App/PantessaApp.swift`. The Home Screen action and the
intents leave one request in a one-slot inbox (`Reach/ReachInbox.swift`: the prompt with
cleaned words, or a chart by a symbol taken from the app's own list) and `RootView` hands it
to the router. A request cannot carry a URL, so the inbox is not a second way into `route(_:)`.
Words from any of these are marked `fromOutside`: typed, never run, whatever the request
asks (`AskRequest.submit` is dropped for them).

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
   address, `value` 0.0005 ETH, no input data. The app hands Privy's kit the value as a hex
   quantity of wei (`WalletQuantity.hex`, `0x38d7ea4c68000` for 0.001 ETH);
   no ETH value has been through Privy from this app yet, so the first one is the proof.
6. "We could not confirm whether your send went out": read the wallet on basescan before
   anything else; do not send again until you have. If nothing is there, the first suspect is
   new on 2026-12-09: the wallet is Privy's, and nobody has seen it accept a transaction
   that names its own number and chain (`Wallet/PrivyWallet.swift`, `sendTransaction`).
7. Once a send has worked: start another 1 USDC send and, while the sheet waits for Base,
   swipe the app away. Open it and press Review at once. It must say "Your last transaction
   from this wallet may still be on its way…" or "…did go out", never open a clean review.

## Before the first real plan

Nothing in "Plans" has run on a real iPhone or been signed yet: every run so far is a
simulator with a stand-in wallet. Do the first real send first (above), on the same wallet,
funded small on Base: a little ETH for fees and a few USDC. Watch each step on basescan
against what the card said.

1. **A wrap of a few cents of ETH.** Type "wrap 0.00001 eth" in the bar and press Return. The
   card says "Wrap 0.00001 ETH", one tile (WRAP), Leaves 0.00001 ETH, Arrives 0.00001 WETH.
   Open the checks: "Goes to the WETH contract on Base", the contract `0x4200…0006`.
2. Hold to sign. Face ID says "Wrap 0.00001 ETH" and nothing else. The tile lifts, drops green,
   "Done", one hash. Basescan: `to` is `0x4200000000000000000000000000000000000006`, input
   `0xd0e30db0` (deposit), `value` exactly 0.00001 ETH, status Success. The WETH shows on
   the Wallet tab after a pull, and the activity list has "Wrap 0.00001 ETH" as one row.
3. **Unwrap it.** WETH's holding page offers "Unwrap all my WETH". Tap it: it is typed into
   the prompt, not run. Go, hold, Face ID. Basescan: same contract, input starts `0x2e1a7d4d`
   (withdraw), `value` 0.
4. **A 1 USDC lend on Morpho.** Type "lend 1 usdc on morpho". The card: two tiles (ALLOW,
   LEND), "2 steps, signed once", a rate with "a year now". Open the checks: "Only Morpho on
   Base may take it", "The approval is for exactly 1 USDC", "Into the USDC market backed by
   cbBTC", "Only your wallet can take it back".
5. Hold, Face ID ONCE. Both tiles land in order. Basescan, first transaction: `to` is USDC
   `0x8335…2913`, input `approve(0xbbbbbbbbbb9cc5e90e3b3af64bdaf62c37eeffcb, 1000000)`, never
   an unlimited amount. Second: `to` is Morpho `0xbbbb…ffcb`, input `supply(…)` with the
   USDC/cbBTC market's tuple, assets 1000000, shares 0, `onBehalf` your address, data empty.
   Both Success.
6. **Withdraw it.** Wallet tab, Apps, Morpho (it is listed even if switched off, because it
   holds your money now). "Withdraw all my USDC from Morpho", tagged "In the app". Go, hold,
   Face ID: it says "Withdraw all your USDC from Morpho". One tile. Basescan: `withdraw(…)`
   with assets 0 and your whole share count, `receiver` and `onBehalf` your address. Your
   USDC comes back with what it earned, to the last unit; Morpho shows nothing left.
7. **Locked between two steps.** Lend 1 USDC again. As soon as the first tile (ALLOW) lands,
   lock the phone. Wait a minute, unlock. The card must say "The app left the screen before the
   lend could be sent, so it stopped." and only the approval is on basescan. "Try again"
   makes a one-step plan (the chain already allows it).
8. "We could not confirm whether your … was sent": read the wallet on basescan before anything
   else, and do not sign again until you have.

The full list for a phone in the hand, with what each step should feel like, is kept with
the squad's notes; the steps above are the ones that move money.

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

**The first bitcoin trade** (after slice 2 of the asset page's trade has had its security
review, and after steps 1 to 10 above):

1. On basescan, open `0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf` on Base. It must read
   "Coinbase Wrapped BTC (cbBTC)", 8 decimals. Anything else: stop, and tell whoever
   compiled it in.
2. Markets → BTC → Trade BTC → Buy, **$5** → See how → Uniswap on Base → Review in the app.
3. On the review: an approval for exactly 5 USDC, then one swap "for at least ... cbBTC, to
   your wallet". The line under the rows names the app's own BTC price. A red sentence: stop.
4. Confirm twice with Face ID. On basescan the swap's `to` is 0x2626…e481, cbBTC arrives at
   YOUR address, the fee goes to 0x9cc0…892a.
5. Then sell it back: Sell → Review in the app → **Max** → Review. The small line reads
   "Exactly ... cbBTC" and the approval is for exactly that amount.

## How Links signs in

Link stats are private to a wallet. Since 2026-11-30 the app connects in one of two
easy ways, and both end with the same thing in the Keychain: a **read-only device
token** (`yfa_` + 64 hex). The token can read the account's link stats and identity.
It cannot write, mint, pay, sign or spend, and the site accepts it on three GET
routes only (`/api/app/me`, `/api/intent-links`, `/api/intent-links/handle`).

1. **Sign in on the web** (no door in the app since 2026-12-08: with the wallet in every
   build, Continue with Apple / Google / email use the wallet's in-app sign-in, above; this
   path is kept in the code, `Links/WebSignIn.swift`, and its UI tests are skipped). The app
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
  person presses "Pair" ("Only pair with a code from your own computer"). With a sheet
  up (a trade, a send, the prompt) or the first-run cover, the link opens nothing: it waits
  until the person opens Links themselves (security L3, 2026-12-08). Typing,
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
      entity, not an individual. Enrol Pantessa, Inc. (needs its D-U-N-S number), then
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
- [ ] The privacy page and the App Store privacy answers should say that the app asks two
      public Base nodes (`mainnet.base.org` and `base-rpc.publicnode.com`) about the wallet's
      public address when a plan is made and when the Apps list or an app's page opens (since
      2026-12-15). An address is public; an address beside the phone's IP is not.
- [ ] The privacy page and the App Store privacy answers should say that an open crypto or perp
      chart reads prices straight from Coinbase or Hyperliquid (since 2026-12-08). They see the
      phone's address and which market is open, as they do for a visitor on the website.
- [ ] Review notes and a demo account. Reviewers need a way to see the connected Links
      screen (guideline 2.1). The simplest is an email sign-in on a wallet that has a
      few links, or an access key for it ("Use an access key instead"), in the review
      notes. A draft of the notes is in the listing file.
- [ ] Age rating questionnaire, pricing (free), availability.

Things a reviewer may question, so decide them first:

- A chart's "Trade X" sheet ends in "Continue on pantessa.com" and the board rows open
  `/i/<slug>` in Safari. Both lead to pages where a wallet can trade. A Release build now
  HAS the wallet: it signs a swap of ETH and USDC on Base and a send of either, in the app,
  and since 2026-12-15 a wrap of ETH and a lend on Morpho.
  That is a different review from a read-only app (guideline 3.1.5 and the crypto rules):
  decide it before the first submission.
- `PrivySDK` is the wallet and is used by Release. Its size in a Release build has not been
  measured yet (Coinbase's `CDPCore`, which it replaced on 2026-12-09, was 49 MB of a 62 MB app).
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
- In the app: no trade beyond an ETH and USDC swap on Base, no send beyond ETH or USDC on
  Base, no plan beyond wrap, unwrap and Morpho on Base, no link creation and no payout request. Those stay on the site on purpose.

## Layout

```
Pantessa/
  App/        entry point, tabs, link router, AppRouter (one screen asks for another), tab bar glyphs
  Onboarding/ first-run flows (steps = default, A tiles, B account, C link) and the link parser
  Kit/        TESSERA: tiles, mosaic motion, cut-corner card and buttons, launch moment
  Called/     "Called it" record screen
  API/        APIClient (every route the app calls) and the JSON models
  Markets/    catalog, live quotes, list, the one bar (OneBar: market or question)
  Chart/      candle store, candle chart, chart screen, Live/ (the venue's trade stream for the open chart)
  Account/    THE account flow, the account screen, which wallet client a launch may start (Features)
  Apps/       the apps a wallet uses: the catalog, the marks, the strip, the starters, the site's cards, the store, the list, an app's page, the picker
  Ask/        the prompt: the sentence reader, the line that reads it back, examples, recents, the sheet, the icon
  Reach/      the prompt from outside the app: the ask link, the Home Screen action, the intents
  Talk/       a question answered in the app: the chat client, the answer's shapes, the screen
  Plan/       the plan: the wish and the plan (Plan, PlanMaker, PlanABI, PlanWords), Guard/ (the reads of
              Base, the wrap recipe), Recipes/ (Morpho), Run/ (the runner, the door seam, the ledger),
              Card/ (the card, the sheet, the hold), Say/ (typed words into a wish), Wire/ (the site's
              answer into a wish)
  Moves/      the apps come to you: the rows composed from what the wallet holds, the activity's plan row
  Intent/     the asset page's trade: the wish, what the wallet holds for it, the site's route table, the sheet
  Shell/      the left menu, its button, the pages behind it (Links, About)
  Wallet/     the in-app wallet (AppWallet, the Privy adapter, SIWE, Base RPC), Guard/ (trade, send and plan checks,
              and the hold after an unseen outcome), Tab/ (the Wallet tab), Send/ (the send sheet), screens
  Trade/      the trade sheet, its model, the executor, the wire, the Debug demo
  Links/      account and Keychain, connecting (sign in, pair, key), links store and screens
  About/      about screen
  Theme/      colours and button styles
  Support/    number and date formatting, Coinbase's price steps (PriceTicks), debug launch arguments
  Resources/  markets.json
PantessaTests/     unit tests and saved responses
PantessaUITests/   UI tests against the live site
Scripts/           update-markets.mjs, shot.sh, release-proof.sh
Info.plist         Release; Info-Debug.plist adds local http for Debug builds
AppStore/          store screenshots
```

## Licence and what the code shows

The code in this repository is open under the [Apache License 2.0](LICENSE). The Pantessa
name, wordmark and Cut P mark are not: see [NOTICE](NOTICE). A fork ships under its own name.

What you can check by reading it:

- The app never stores, logs or sends a private key or a seed phrase. The key is held by Privy's embedded wallet kit (`PrivySDK`), which ships as a closed
  binary; this code asks it to sign and checks every request first (`Pantessa/Wallet/Guard/`).
- The app talks to `https://www.pantessa.com`, to Privy (the wallet) and to two public Base
  nodes (balances, a transaction's number and receipt, a plan's reads). While a crypto or perp chart
  is open it also reads public market data straight from the venue
  (`ws-feed.exchange.coinbase.com` and `api.exchange.coinbase.com`, or `api.hyperliquid.xyz`):
  it sends the market's name and nothing about the person. The website that builds each trade
  is a separate, private codebase.

What it does not prove: that a build on a phone was made from this exact source.

Found a security problem? Write to hello@pantessa.com before opening a public issue.

#!/bin/sh
# One app (2026-12-08): a Release build HAS the wallet, Ask, Apps and Reach. What it must
# not have is the debug harness: the launch arguments, the stand-in wallet, the sample data
# and the demo screens. This script checks both halves in the built binaries.
#   Scripts/release-proof.sh <Release Pantessa.app> <Debug Pantessa.app>
#
# Part 1, the debug harness. A line is proof only when the Debug build HAS the thing and
# the Release build does not:
#   ok        in Debug, not in Release
#   LEAK      in Release (the script exits 1)
#   no proof  not in Debug either, so its absence from Release says nothing. Swift keeps a
#             string of 15 bytes or fewer inside the code, where `strings` cannot see it.
# Part 2, the one app: each screen's type must be IN the Release build.
#   ok        in Release
#   MISSING   not in Release (the script exits 1)
#
# Until 2026-12-08 this script proved the opposite (no wallet, no Ask in Release), and
# `release-shape.sh` ran a Release app in a simulator to see it. That script is gone: a
# Release build in a simulator starts the real Coinbase client, which no agent may do.
# Build the two apps first:
#   xcodebuild … -configuration Release -destination 'generic/platform=iOS Simulator' -derivedDataPath build/rel build
#   xcodebuild … -configuration Debug   -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd build
set -u
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
REL="${1:?the Release Pantessa.app}"
DBG="${2:?the Debug Pantessa.app}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# A Debug build keeps its code in Pantessa.debug.dylib; a Release build in the executable.
binaries() { for f in "$1/Pantessa" "$1/Pantessa.debug.dylib"; do [ -f "$f" ] && echo "$f"; done; }

for f in $(binaries "$REL"); do strings -a -arch all "$f"; done > "$TMP/rel.strings" 2>/dev/null
for f in $(binaries "$DBG"); do strings -a -arch all "$f"; done > "$TMP/dbg.strings" 2>/dev/null
for f in $(binaries "$REL"); do nm -arch all "$f" 2>/dev/null; done | xcrun swift-demangle > "$TMP/rel.nm"
for f in $(binaries "$DBG"); do nm -arch all "$f" 2>/dev/null; done | xcrun swift-demangle > "$TMP/dbg.nm"

LEAKS=0; OK=0; NOPROOF=0; MISSING=0
row() { # kind, needle, debug count, release count
  if [ "$4" -gt 0 ]; then LEAKS=$((LEAKS+1)); printf 'LEAK      %-7s %s  (Release %s, Debug %s)\n' "$1" "$2" "$4" "$3"
  elif [ "$3" -gt 0 ]; then OK=$((OK+1)); printf 'ok        %-7s %s  (Debug %s)\n' "$1" "$2" "$3"
  else NOPROOF=$((NOPROOF+1)); printf 'no proof  %-7s %s\n' "$1" "$2"; fi
}

echo "Part 1: the debug harness is not in Release"
# Launch arguments, stand-in and sample text, the debug screens' own words.
while IFS= read -r phrase; do
  [ -z "$phrase" ] && continue
  case "$phrase" in \#*) continue;; esac
  row text "$phrase" "$(grep -cF -- "$phrase" "$TMP/dbg.strings")" "$(grep -cF -- "$phrase" "$TMP/rel.strings")"
done <<'EOF'
# Debug launch arguments
walletPreview
walletBalances
walletPlace
walletScreen
walletSent
walletSpike
tradeDemo
sendDemo
appsDemo
askRoute
askPaste
askRecents
reachProbe
demoLinks
accountFlowNative
# Plans (squad ios-plan)
planWish
planDemo
planFacts
planRun
planPosition
planHoldAt
planPlainSign
planChecksOpen
planSayOffers
planTalkWallet
movesDemo
talkFixture
# The stand-in wallet and the sample data
preview: nothing is signed
preview: nothing is sent
0x8f3a41C07d2bE95A66f01C2d94E7B35A0C1D2E4f
claim at example.com
Your Aave position
health factor 2.41
# The wallet diagnostics screen (About, Debug)
Wallet diagnostics
Debug only. Nothing here moves money.
SDK starts this launch
# The switch that is gone (must be in neither build: "no proof" is the right answer)
Wallet (in development)
features.wallet
EOF

# Types. A leading "Pantessa." keeps "AskLink" from matching "AskLinkTests" in another module.
for type in \
  DebugLaunch PreviewWalletBackend PreviewNativeSignIn SampleBalances SampleWalletView SampleApps \
  WalletSpikeView TradeDemo SendDemo AskDebug AppsDebug KitGallery ChartDemo ReadDemo StudiesDemo LevelsDemo CallsDemo HistoryDemo \
  PlanDemo PlanRunDemo PlanChainDemo MorphoDemo MovesDemo TalkDemo
do
  row type "$type" "$(grep -c "Pantessa\.$type\b" "$TMP/dbg.nm")" "$(grep -c "Pantessa\.$type\b" "$TMP/rel.nm")"
done

echo
echo "Part 2: the one app is in Release"
have() { # what, release count
  if [ "$2" -gt 0 ]; then OK=$((OK+1)); printf 'ok        %s  (Release %s)\n' "$1" "$2"
  else MISSING=$((MISSING+1)); printf 'MISSING   %s\n' "$1"; fi
}
for type in \
  WalletTabView WalletStore WalletHoldingScreen SendSheet SendModel SendExecutor TransferGuard \
  TradeSheet TradeModel ChartHolding AskSheet AskButton AskRunner AskLink \
  AppsScreen AppsStore ReachInbox QuickAction ReachAppDelegate AskPantessaIntent OpenChartIntent \
  AppWallet PrivyWallet WalletSignIn SwapExecutor \
  PlanSheet PlanCard PlanRunner PlanMaker PlanChain WrapRecipe MorphoRecipe FundRecipe PlanLedger
do
  have "type    $type" "$(grep -c "Pantessa\.$type\b" "$TMP/rel.nm")"
done
[ -d "$REL/Metadata.appintents" ] && have "bundle  Metadata.appintents (the two intents)" 1 || have "bundle  Metadata.appintents (the two intents)" 0

echo
echo "In Release and known (not a leak):"
while IFS= read -r phrase; do
  n="$(grep -cF -- "$phrase" "$TMP/rel.strings")"
  [ "$n" -gt 0 ] && printf '  %s  (%s)\n' "$phrase" "$n"
done <<'KNOWN'
Demo, nothing is sent
KNOWN
echo "  (the band is drawn by TradeSheet, SendSheet and the plan card when a model says isDemo;"
echo "   only the stand-ins in Part 1 make such a model, and Part 1 shows none is in Release)"
echo
echo "ok $OK   leaks $LEAKS   missing $MISSING   no proof $NOPROOF"
[ "$LEAKS" -eq 0 ] && [ "$MISSING" -eq 0 ]

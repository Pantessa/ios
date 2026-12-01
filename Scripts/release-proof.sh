#!/bin/sh
# Proof that a Release build holds none of the Debug-only screens.
#   Scripts/release-proof.sh <Release Pantessa.app> <Debug Pantessa.app>
#
# For every phrase and every type name below it counts hits in both builds. A line is proof
# only when the Debug build HAS the thing and the Release build does not:
#   ok        in Debug, not in Release
#   LEAK      in Release (the script exits 1)
#   no proof  not in Debug either, so its absence from Release says nothing. Swift keeps a
#             string of 15 bytes or fewer inside the code, where `strings` cannot see it.
#
# What this does NOT claim: the wallet's core (AppWallet, the guard's types, SwapExecutor,
# SendHold, MockSigner, CDPCore) IS compiled into Release, switched off by the constant
# `Features.wallet`. The README says so ("The account flow and the wallet switch").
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

LEAKS=0; OK=0; NOPROOF=0
row() { # kind, needle, debug count, release count
  if [ "$4" -gt 0 ]; then LEAKS=$((LEAKS+1)); printf 'LEAK      %-7s %s  (Release %s, Debug %s)\n' "$1" "$2" "$4" "$3"
  elif [ "$3" -gt 0 ]; then OK=$((OK+1)); printf 'ok        %-7s %s  (Debug %s)\n' "$1" "$2" "$3"
  else NOPROOF=$((NOPROOF+1)); printf 'no proof  %-7s %s\n' "$1" "$2"; fi
}

# Text a person would read, accessibility identifiers and launch arguments of the Debug-only screens.
while IFS= read -r phrase; do
  [ -z "$phrase" ] && continue
  case "$phrase" in \#*) continue;; esac
  row text "$phrase" "$(grep -cF -- "$phrase" "$TMP/dbg.strings")" "$(grep -cF -- "$phrase" "$TMP/rel.strings")"
done <<'EOF'
# The trade sheet
Demo, nothing is sent
Allow the Uniswap router to take exactly
Checking your wallet on Base
Signed in your own wallet on this iPhone
Waiting for Base to confirm
# The hold (its file is compiled into Release; the linker drops what nothing calls)
may still be on its way
Nothing was sent just now.
The app could not reach Base to check your wallet.
This code names no network.
# The Wallet tab, holdings, Send
Small balances
Only send assets on Base to this address.
A send cannot be undone. Check the address.
Confirm with Face ID
This iPhone can read this wallet.
Move it on pantessa.com
Nothing here yet.
Send ETH or USDC on Base to your address.
Log in to your wallet to receive here.
See the chart
Swap to USDC
Bridge my
wallet-tab-total
holding-amount
# Ask
What do you want to do
This one runs on pantessa.com
You review it before anything is signed
Continue on pantessa.com
Opens Receive
Add who to send to
Pick two different tokens
A letter in that address is off
These words came from a link.
ask.reading
ask.recents
# The chart, with the switch on
You hold on
Share this chart
chart.holding
# Reach
Ask Pantessa
Type what you want to do
Which market?
Pantessa does not chart that market.
com.pantessa.app.ask
reach-probe
# Debug launch arguments
walletPreview
walletBalances
walletPlace
walletSent
tradeDemo
sendDemo
askRoute
askPaste
askRecents
reachProbe
demoLinks
EOF

# Types. A leading "Pantessa." keeps "AskLink" from matching "AskLinkTests" in another module.
for type in \
  AskSheet AskButton AskRunner AskReader AskReading AskRecents AskExamples AskSeed AskField \
  AskLink ReachInbox ReachRequest QuickAction ReachAppDelegate ReachSceneDelegate \
  AskPantessaIntent OpenChartIntent ReachShortcuts \
  WalletTabView WalletStore WalletHoldingScreen WalletHoldingPlan WalletOwnAddress SampleWalletView \
  SendSheet SendModel SendExecutor TransferGuard SendDemo \
  TradeSheet TradeModel TradeDemo ChartHolding DebugLaunch
do
  row type "$type" "$(grep -c "Pantessa\.$type\b" "$TMP/dbg.nm")" "$(grep -c "Pantessa\.$type\b" "$TMP/rel.nm")"
done

# What iOS itself would read from the bundle.
[ -d "$REL/Metadata.appintents" ] && { LEAKS=$((LEAKS+1)); echo "LEAK      bundle  Metadata.appintents is in the Release app"; } || echo "ok        bundle  no Metadata.appintents in Release ($( [ -d "$DBG/Metadata.appintents" ] && echo "Debug has it" || echo "Debug has none either: no proof" ))"
if otool -L "$REL/Pantessa" 2>/dev/null | grep -q AppIntents; then LEAKS=$((LEAKS+1)); echo "LEAK      bundle  Release links AppIntents.framework"; else echo "ok        bundle  Release does not link AppIntents.framework"; fi
if plutil -p "$REL/Info.plist" 2>/dev/null | grep -q UIApplicationShortcutItems; then LEAKS=$((LEAKS+1)); echo "LEAK      bundle  UIApplicationShortcutItems in the Release Info.plist"; else echo "ok        bundle  no UIApplicationShortcutItems in the Release Info.plist"; fi

echo
echo "In Release by design (the wallet's core, switched off by Features.wallet):"
grep -oE "Pantessa\.(AppWallet|CDPWallet|WalletSignIn|SwapExecutor|MockSigner|SendHoldMarker|AppRouter)\b" "$TMP/rel.nm" | sort -u | tr '\n' ' '
echo
echo "Sentences of the wallet's core that ARE in Release (no screen there shows them):"
while IFS= read -r phrase; do
  n="$(grep -cF -- "$phrase" "$TMP/rel.strings")"
  [ "$n" -gt 0 ] && printf '  %s  (%s)\n' "$phrase" "$n"
done <<'KNOWN'
Face ID or the passcode did not match.
but the wallet that would sign is
Opening your wallet
Log in to your wallet again to sign from this iPhone.
A trade is signed in a wallet only you control.
cdp-oauth-callback
KNOWN
echo
echo "ok $OK   leaks $LEAKS   no proof $NOPROOF"
[ "$LEAKS" -eq 0 ]

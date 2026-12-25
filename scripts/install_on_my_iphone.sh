#!/bin/bash
# Builds this redesign and installs it on the iPhone plugged into this Mac,
# signed with a free Apple account. Run it again within seven days to renew the
# app or to get the newest version; the app keeps its data.
#
# Everything it creates is in ~/strap-app. It never asks for a password itself:
# macOS may ask for the Mac's own password once, to let Xcode sign the app.
set -u

REPO=https://github.com/SamuelLeeJiaSheng/edge
BRANCH=redesign/today
HOME_DIR="$HOME/strap-app"
CODE="$HOME_DIR/code"
FLUTTER_VERSION=3.41.6
APP_ID=com.samuelleejiasheng.strapedge
LOG="$HOME_DIR/install.log"

mkdir -p "$HOME_DIR"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

say()  { printf '\n\033[1m%s\033[0m\n' "$*"; }
stop() { printf '\n\033[1mSTOPPED: %s\033[0m\n' "$*"; sleep 1; exit 1; }

export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

# ── 1. Xcode ──
say "1/6  Checking Xcode"
[ -d /Applications/Xcode.app ] || stop "Xcode is not in the Applications folder."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
sw_vers -productVersion
xcodebuild -version || stop "Open Xcode once, accept what it asks, then run this again."
xcrun --sdk iphoneos --show-sdk-version ||
  stop "Xcode has no iPhone support yet. In Xcode: Settings > Components, get iOS."
free_gb=$(df -g "$HOME" | awk 'NR==2 {print $4}')
echo "Free space: ${free_gb} GB"
[ "$free_gb" -ge 10 ] || stop "This needs about 10 GB free. Please clear some space first."

# ── 2. The Apple account signed in to Xcode ──
say "2/6  Finding your Apple account in Xcode"
teams=$(defaults export com.apple.dt.Xcode - 2>/dev/null | xcrun python3 -c '
import plistlib, sys
try:
    root = plistlib.loads(sys.stdin.buffer.read())
except Exception:
    sys.exit()
found = {}
def walk(x):
    if isinstance(x, dict):
        if x.get("teamID"):
            found[x["teamID"]] = x
        for v in x.values(): walk(v)
    elif isinstance(x, list):
        for v in x: walk(v)
for key in ("IDEProvisioningTeamByIdentifier", "IDEProvisioningTeams"):
    walk(root.get(key))
for t in found.values():
    free = "free" if t.get("isFreeProvisioningTeam") else "paid"
    print("%s\t%s\t%s" % (t["teamID"], free, t.get("teamName", "")))
')
if [ -z "$teams" ]; then
  open -a Xcode
  stop "No Apple account in Xcode yet. In Xcode: Settings > Accounts > +, sign in, wait for \"Personal Team\", then run this again."
fi
count=$(printf '%s\n' "$teams" | wc -l | tr -d ' ')
pick=1
if [ "$count" -gt 1 ]; then
  echo "Xcode knows more than one team:"
  printf '%s\n' "$teams" | awk -F'\t' '{printf "  %d) %s (%s)\n", NR, $3, $2}'
  printf 'Type the number of the one to use, then press Return: '
  read -r pick < /dev/tty
fi
line=$(printf '%s\n' "$teams" | sed -n "${pick}p")
TEAM=$(printf '%s' "$line" | cut -f1)
[ -n "$TEAM" ] || stop "That number is not in the list."
echo "Using: $(printf '%s' "$line" | cut -f3) ($(printf '%s' "$line" | cut -f2))"

# ── 3. Flutter, in its own folder so any other copy is left alone ──
say "3/6  Getting Flutter $FLUTTER_VERSION"
if [ "$(uname -m)" = arm64 ]; then
  zip=flutter_macos_arm64_$FLUTTER_VERSION-stable.zip
  sum=15a71cc371abe6dafbb267f43fcdd9b4be26c4d5e5dbf49283a79f58dcf9072d
else
  zip=flutter_macos_$FLUTTER_VERSION-stable.zip
  sum=06ec83370d3a112c27d90374943dfabf88e6554f21b32e543d0158ecc76f8baf
fi
if [ ! -x "$HOME_DIR/flutter/bin/flutter" ]; then
  curl -fL --progress-bar -o "$HOME_DIR/$zip" \
    "https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/$zip" ||
    stop "Flutter could not be downloaded. Check the internet and run this again."
  echo "$sum  $HOME_DIR/$zip" | shasum -a 256 -c - || stop "The Flutter download is damaged. Run this again."
  echo "Unpacking..."
  unzip -q "$HOME_DIR/$zip" -d "$HOME_DIR" || stop "Flutter could not be unpacked."
  rm -f "$HOME_DIR/$zip"
fi
export PATH="$HOME_DIR/flutter/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v pod >/dev/null; then
  command -v brew >/dev/null || stop "CocoaPods is missing, and so is Homebrew, which installs it."
  brew install cocoapods || stop "CocoaPods could not be installed."
fi
echo "CocoaPods $(pod --version)"

# ── 4. The app's code ──
say "4/6  Getting your app's code"
if [ -d "$CODE/.git" ]; then
  # Undo only the two files step 5 edits, then move to the newest version.
  git -C "$CODE" checkout -q -- ios/Runner.xcodeproj/project.pbxproj ios/Runner/Info.plist
  git -C "$CODE" pull --ff-only || stop "The code could not be updated."
else
  git clone --depth 1 -b "$BRANCH" "$REPO" "$CODE" || stop "The code could not be downloaded."
fi
cd "$CODE" || stop "The code folder is missing."
git log -1 --format='Version: %h, %s'

# ── 5. Set it up for a free account ──
say "5/6  Setting it up for your account"
cat > ios/Config/Signing.xcconfig <<EOF
APP_BUNDLE_IDENTIFIER = $APP_ID
APP_WIDGET_BUNDLE_IDENTIFIER = \$(APP_BUNDLE_IDENTIFIER).OpenStrapWidget
APP_GROUP_IDENTIFIER = group.$APP_ID
APPLE_DEVELOPMENT_TEAM = $TEAM
EOF
# The Watch app cannot be signed by an account with no Apple Watch registered,
# and it would stop the iPhone app from building.
bash scripts/leave_out_watch_app.sh || stop "The project could not be prepared."
/usr/libexec/PlistBuddy -c 'Set :CFBundleDisplayName Strap Redesign' ios/Runner/Info.plist
flutter pub get || stop "The app's parts could not be downloaded."

# ── 6. Build and install ──
say "6/6  Looking for your iPhone"
find_phone() {
  flutter devices --machine 2>/dev/null | xcrun python3 -c '
import json, sys
text = sys.stdin.read()
try:
    devices = json.loads(text[text.index("["):])
except ValueError:
    sys.exit()
for d in devices:
    if d.get("targetPlatform") == "ios" and not d.get("emulator"):
        print("%s\t%s\t%s" % (d["id"], d["name"], d.get("sdk", ""))); break
'
}
phone=$(find_phone)
tries=0
while [ -z "$phone" ] && [ $tries -lt 8 ]; do
  [ $tries -eq 0 ] && echo "Not found yet. Plug it in, unlock it, tap Trust, and turn on Settings > Privacy & Security > Developer Mode."
  sleep 10; tries=$((tries + 1)); phone=$(find_phone)
done
[ -n "$phone" ] || { flutter devices; stop "The Mac cannot see the iPhone. Fix the points above and run this again."; }
echo "Found: $(printf '%s' "$phone" | cut -f2), $(printf '%s' "$phone" | cut -f3)"

say "Building. The first time takes 10 to 20 minutes. Keep the iPhone plugged in and unlocked."
echo "If macOS asks to use a key in your keychain, type your MAC password and click Always Allow."
echo "When you see \"Flutter run key commands\", the app is on your iPhone: press q to finish."
flutter run --release -d "$(printf '%s' "$phone" | cut -f1)" < /dev/tty
result=$?

if [ $result -eq 0 ]; then
  say "DONE. Look for \"Strap Redesign\" on your iPhone."
else
  say "It did not finish cleanly. If \"Strap Redesign\" is on your iPhone anyway, that is fine."
fi
echo "First time only: on the iPhone, Settings > General > VPN & Device Management > your Apple ID > Trust."
echo "It works for 7 days. Run this again to renew it, and do not delete the app."
sleep 1

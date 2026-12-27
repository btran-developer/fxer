#!/bin/bash
# Updates a made-up old FXer to a new one for real, with a feed on this Mac and a throwaway key. It then offers one made by a stranger, which has to be refused.
# Your own FXer is not touched: the made-up one has another name, identifier and preferences. It opens windows for about three minutes.
source "$(dirname "$0")/env.sh"
stop() { echo "FAIL  $1" >&2; exit 1; }
register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
port=8767 id=dev.btran.fxer.rehearsal name="FXer Rehearsal"
if lsof -nP -iTCP:$port -sTCP:LISTEN > /dev/null 2>&1; then stop "something else uses port $port"; fi
work="$PWD/.build-rehearsal" server=""
rm -rf "$work"; mkdir -p "$work/keys"
# Only ever the made-up one, by its full path.
running() { pgrep -f "^$work/[a-z]*/$name.app/Contents/MacOS/FXer" || true; }
finish() {
  if [[ -n "$server" ]]; then kill "$server" 2> /dev/null || true; fi
  for p in $(running); do kill "$p" 2> /dev/null || true; done
  for _ in $(seq 10); do [[ -n "$(running)" ]] || break; sleep 0.5; done
  rm -rf "$work/keys"
  # What an app leaves in a home folder, only under the made-up name.
  defaults delete "$id" > /dev/null 2>&1 || true
  rm -rf "$HOME/Library/Application Support/$name" "$HOME/Library/Caches/$id" "$HOME/Library/HTTPStorages/$id" "$HOME/Library/Saved Application State/$id.savedState" "$HOME/Library/Preferences/$id.plist"
  # And macOS should not offer it for opening folders.
  for app in "$work"/*/"$name.app"; do "$register" -u "$app" > /dev/null 2>&1 || true; done
}
trap finish EXIT

cat > "$work/keys/make.swift" <<'S'
import CryptoKit
let k = Curve25519.Signing.PrivateKey()
print(k.rawRepresentation.base64EncodedString(), k.publicKey.rawRepresentation.base64EncodedString())
S
read -r good public < <(swift "$work/keys/make.swift")
read -r bad stranger < <(swift "$work/keys/make.swift")
printf %s "$good" > "$work/keys/good"; printf %s "$bad" > "$work/keys/bad"
# Python's own command looks up this Mac's name first, and macOS then asks about the local network.
cat > "$work/serve.py" <<'S'
import functools, http.server, socketserver, sys
socketserver.TCPServer.allow_reuse_address = True
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=sys.argv[2])
socketserver.ThreadingTCPServer(("127.0.0.1", int(sys.argv[1])), handler).serve_forever()
S

FXER_FEED="http://localhost:$port/appcast.xml" FXER_PUBLIC_KEY="$public" scripts/build.sh --out "$work/built"
# make FOLDER VERSION KEY
make() {
  local app="$work/$1/$name.app" plist
  mkdir -p "$work/$1"; ditto "$work/built/FXer.app" "$app"
  plist="$app/Contents/Info.plist"
  plutil -replace CFBundleIdentifier -string "$id" "$plist"
  plutil -replace CFBundleName -string "$name" "$plist"
  plutil -replace CFBundleDisplayName -string "$name" "$plist"
  plutil -replace CFBundleVersion -string "$2" "$plist"
  plutil -replace CFBundleShortVersionString -string "$2" "$plist"
  plutil -replace SUPublicEDKey -string "$3" "$plist"
  # The real feed is https. This one is not.
  plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$plist"
  scripts/sign.sh "$app"
}
version() { plutil -extract CFBundleVersion raw "$1/Contents/Info.plist" 2> /dev/null || true; }
# offer FOLDER KEY: puts that app in the feed, signed with that key
offer() {
  rm -rf "$work/feed"; mkdir -p "$work/feed"
  hdiutil create -quiet -volname "$name" -srcfolder "$work/$1" -fs HFS+ -format UDZO "$work/feed/FXer.dmg"
  .build/artifacts/sparkle/Sparkle/bin/generate_appcast --ed-key-file "$work/keys/$2" --download-url-prefix "http://localhost:$port/" "$work/feed"
  grep -q "sparkle:edSignature" "$work/feed/appcast.xml" || stop "the feed for $1 is not signed, so it proves nothing"
  : > "$work/server.log"
  python3 "$work/serve.py" $port "$work/feed" 2>> "$work/server.log" & server=$!
  for _ in $(seq 20); do nc -z 127.0.0.1 $port 2> /dev/null && return; sleep 0.5; done
  stop "the feed did not start"
}
close() { kill "$server"; wait "$server" 2> /dev/null || true; server=""; }
# An empty folder to show, so that macOS has nothing to ask about.
mkdir -p "$work/folder"
start() { open -n -g "$work/$1/$name.app" --args "$work/folder" -hasWelcomed YES -ApplePersistenceIgnoreState YES; }
quit() {
  osascript -e "tell application id \"$id\" to quit" > /dev/null 2>&1 || for p in $(running); do kill "$p"; done
  for _ in $(seq 20); do [[ -z "$(running)" ]] && return; sleep 0.5; done
}

make new 9.0.0 "$public"; make old 0.1.0 "$public"; make guard 0.1.0 "$public"; make fake 9.0.0 "$stranger"
requirement() { codesign -d -r- "$1" 2> /dev/null; }
before="$(requirement "$work/old/$name.app")"

echo "An old FXer looks for an update"
offer new good; start old
for _ in $(seq 60); do sleep 2; if grep -q "FXer.dmg" "$work/server.log"; then break; fi; done
grep -q "FXer.dmg" "$work/server.log" || { cat "$work/server.log"; stop "it did not fetch the update in two minutes"; }
sleep 10
[[ "$(version "$work/old/$name.app")" == 0.1.0 ]] || stop "it changed the app while that was in use"
quit
for _ in $(seq 30); do sleep 1; if [[ "$(version "$work/old/$name.app")" == 9.0.0 ]]; then break; fi; done
[[ "$(version "$work/old/$name.app")" == 9.0.0 ]] || stop "the update was not put in after quitting"
echo "ok    it fetched the new version by itself, and put it in after quitting"
codesign --verify --deep --strict "$work/old/$name.app" || stop "the updated app's signature is broken"
[[ -n "$before" && "$(requirement "$work/old/$name.app")" == "$before" ]] || stop "macOS would take it for another app, and forget its permissions"
echo "ok    macOS knows it as the same app, so its permissions stay"
close

echo "Another old one is offered an update made by a stranger"
# It has the same preferences, which say that it looked just now, and then it wouldn't again for a week.
defaults delete "$id" > /dev/null
rm -rf "$HOME/Library/Caches/$id"
offer fake bad; start guard
for _ in $(seq 30); do sleep 2; if grep -q "appcast.xml" "$work/server.log"; then break; fi; done
grep -q "appcast.xml" "$work/server.log" || stop "it never looked, so this proves nothing"
sleep 20; quit; sleep 10
[[ "$(version "$work/guard/$name.app")" == 0.1.0 ]] || stop "it installed a stranger's update"
echo "ok    it refused the stranger's update"
close
echo "all passed"

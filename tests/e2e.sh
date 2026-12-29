#!/usr/bin/env bash
# Real install with sudo, launchd/systemd and a stand-in app process. Only for disposable CI machines.
set -euo pipefail

[ "${CI:-}" = true ] || { echo "e2e.sh changes the system: run it only in CI" >&2; exit 1; }

repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
export CLIP="$work/clipboard"
mkdir "$work/fake-bin"
for tool in osascript pbcopy xclip; do
	# shellcheck disable=SC2016 # expanded by the generated script
	printf '#!/bin/sh\ncat >"$CLIP"\n[ ! -s "$CLIP" ] || cp "$CLIP" "$CLIP.last"\n' >"$work/fake-bin/$tool"
	chmod +x "$work/fake-bin/$tool"
done
export PATH="$work/fake-bin:$PATH"

if [ "$(uname -s)" = Darwin ]; then
	app=/Applications/Claude.app/Contents/MacOS/Claude
	hook="/Library/Application Support/ClaudeCode/managed-settings.d/claudent.json"
	service=/Library/LaunchDaemons/dev.claudent.watcher.plist
else
	app=/usr/lib/claude-desktop/claude-desktop
	hook=/etc/claude-code/managed-settings.d/claudent.json
	service=/etc/systemd/system/claudent.service
fi

step() { echo "--- $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
unlocked() { [ ! -e "$hook" ] && [ ! -e /etc/claudent.lock ] && [ ! -e "$service" ]; }
app_running() { pgrep -f "^$app " >/dev/null; }

step install
"$repo/install.sh"

step lock
echo | claudent lock 1m
grep -q 'Locked until' <<<"$(claudent status)" || fail "not locked"
[ -e "$hook" ] && [ -e /etc/claudent.lock ] && [ -e "$service" ] || fail "lock files missing"

step "the watcher closes the app"
# shellcheck disable=SC2016
bash -c 'exec -a "$1" bash -c "sleep 300; :"' _ "$app" &
sleep 8
! app_running || fail "app still running"

step "wrong password"
! echo wrong | claudent unlock || fail "wrong password accepted"
[ -e "$hook" ] || fail "unlocked with a wrong password"

step unlock
claudent unlock <"$CLIP.last"
unlocked || fail "files left after unlock"
# shellcheck disable=SC2016
bash -c 'exec -a "$1" bash -c "sleep 30; :"' _ "$app" &
sleep 5
app_running || fail "app closed after unlock"
pkill -f "^$app " || true

step expiry
echo | claudent lock 1m
sleep 75
unlocked || fail "files left after expiry"
grep -q Unlocked <<<"$(claudent status)" || fail "still locked after expiry"

step uninstall
claudent uninstall
[ ! -e /usr/local/bin/claudent ] || fail "binary left behind"
echo "End-to-end test passed."

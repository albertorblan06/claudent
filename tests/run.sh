#!/usr/bin/env bash
# Unprivileged tests: claudent runs against a throwaway root with a fake clipboard.
set -uo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export CLIP="$work/clipboard"

mkdir "$work/fake-bin"
for tool in osascript pbcopy wl-copy xclip xsel; do
	# shellcheck disable=SC2016 # expanded by the generated script
	printf '#!/bin/sh\ncat >"$CLIP"\n[ ! -s "$CLIP" ] || cp "$CLIP" "$CLIP.last"\n' >"$work/fake-bin/$tool"
	chmod +x "$work/fake-bin/$tool"
done
export PATH="$work/fake-bin:$PATH"
mkdir "$work/shadow"
printf '#!/bin/sh\necho 9999999999\n' >"$work/shadow/date"
chmod +x "$work/shadow/date"
unset WAYLAND_DISPLAY

failures=0
check() {
	local name=$1
	shift
	if "$@" >/dev/null 2>&1; then
		echo "ok   $name"
	else
		echo "FAIL $name"
		failures=$((failures + 1))
	fi
}
claudent() { bash "$repo/claudent" "$@"; }
# shellcheck disable=SC2329 # called through check
refuses() { ! "$@"; }
# Returns the exit status of a background job of this shell.
# shellcheck disable=SC2329
wait_for() { wait "$1"; }
json_field() {
	python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["hooks"][sys.argv[2]][0]["hooks"][0]["command"])' "$1" "$2"
}
hook_status() {
	local status=0
	/bin/sh -c "$1" >/dev/null 2>&1 || status=$?
	echo "$status"
}

for os in Darwin Linux; do
	echo "--- $os"
	export CLAUDENT_OS=$os CLAUDENT_ROOT="$work/$os"
	state="$CLAUDENT_ROOT/etc/claudent.lock"
	if [ $os = Darwin ]; then
		hook="$CLAUDENT_ROOT/Library/Application Support/ClaudeCode/managed-settings.d/claudent.json"
		service="$CLAUDENT_ROOT/Library/LaunchDaemons/dev.claudent.watcher.plist"
	else
		hook="$CLAUDENT_ROOT/etc/claude-code/managed-settings.d/claudent.json"
		service="$CLAUDENT_ROOT/etc/systemd/system/claudent.service"
	fi

	for bad in 0m 25h 1441m 10 1d 99999h -5m '1h;id'; do
		check "rejects duration $bad" refuses bash -c "echo | bash '$repo/claudent' lock '$bad'"
	done
	check "cancelled lock (EOF) fails" refuses bash -c "bash '$repo/claudent' lock </dev/null"
	check "cancelled lock writes nothing" test ! -e "$state" -a ! -e "$hook"
	check "cancelled lock clears clipboard" test ! -s "$CLIP"

	check "status when unlocked" bash -c "bash '$repo/claudent' status | grep -q Unlocked"
	check "lock succeeds" bash -c "echo | bash '$repo/claudent' lock 1h"
	password=$(cat "$CLIP.last")
	# shellcheck disable=SC2016
	check "password is 40 alphanumerics" bash -c '[[ $1 =~ ^[A-Za-z0-9]{40}$ ]]' _ "$password"
	check "clipboard cleared after lock" test ! -s "$CLIP"
	check "password not stored" refuses grep -rq "$password" "$CLAUDENT_ROOT"
	check "status when locked" bash -c "bash '$repo/claudent' status | grep -q 'Locked until'"

	for event in UserPromptSubmit PreToolUse; do
		command=$(json_field "$hook" $event)
		check "$event hook blocks" test "$(hook_status "$command")" = 2
		expired=$(printf '%s' "$command" | sed -E 's/-ge [0-9]+/-ge 1/')
		shadowed="PATH=$work/shadow:\$PATH; $command"
		check "$event hook ignores a fake date in PATH" test "$(hook_status "$shadowed")" = 2
		check "$event hook allows after expiry" test "$(hook_status "$expired")" = 0
	done

	if [ $os = Darwin ] && command -v plutil >/dev/null; then
		check "plist is valid" plutil -lint "$service"
	fi
	if [ $os = Linux ] && command -v systemd-analyze >/dev/null; then
		check "unit is valid" systemd-analyze verify "$service"
	fi

	check "second lock refused" refuses bash -c "echo | bash '$repo/claudent' lock 1m"
	check "uninstall refused while locked" refuses claudent uninstall
	check "wrong password rejected" refuses bash -c "echo nope | bash '$repo/claudent' unlock"
	check "still locked after wrong password" test -e "$hook"
	check "password with stray spaces unlocks" bash -c "echo ' $password ' | bash '$repo/claudent' unlock"
	check "unlock removes files" test ! -e "$state" -a ! -e "$hook" -a ! -e "$service"
	check "unlock when unlocked fails" refuses claudent unlock

	echo | claudent lock 1m >/dev/null 2>&1
	check "unlock accepts a password without newline" bash -c "bash '$repo/claudent' unlock <'$CLIP.last'"

	(sleep 2; echo) | claudent lock 1m >/dev/null 2>&1 &
	pending=$!
	sleep 1
	echo | claudent lock 8h >/dev/null 2>&1
	check "a pending lock cannot replace an active one" refuses wait_for "$pending"
	check "the active lock is kept" test "$(sed -n 1p "$state")" -gt $(($(date +%s) + 3600))
	bash "$repo/claudent" unlock <"$CLIP.last" >/dev/null 2>&1

	bash "$repo/claudent" unlock <"$CLIP.last" >/dev/null 2>&1
	check "Ctrl-C keeps the terminal usable" python3 -I "$repo/tests/tty_test.py"

	# An expired lock left behind must not count, and the watcher must clean it up.
	echo | claudent lock 1m >/dev/null 2>&1
	printf '1\nx\n' >"$state"
	check "expired lock reads as unlocked" bash -c "bash '$repo/claudent' status | grep -q Unlocked"
	check "can lock again after expiry" bash -c "echo | bash '$repo/claudent' lock 1m"

	script=$(if [ $os = Darwin ]; then
		sed -n 's|^		<string>\(while.*\)</string>$|\1|p' "$service" | sed -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
	else
		sed -n "s|^ExecStart=/bin/sh -c '\(.*\)'$|\1|p" "$service" | sed -e 's/%%/%/g' -e 's/\$\$/$/g'
	fi)
	check "watcher script extracted" test -n "$script"
	check "watcher cleans up after expiry" /bin/sh -c "$(printf '%s' "$script" | sed -E 's/-lt [0-9]+/-lt 1/')"
	check "watcher removed files" test ! -e "$state" -a ! -e "$hook" -a ! -e "$service"

	pattern=$(printf '%s' "$script" | sed -n 's/.*pkill -f "\([^"]*\)".*/\1/p')
	# shellcheck disable=SC2329
	matches() { grep -Eq "$pattern" <<<"$1"; }
	if [ $os = Darwin ]; then
		check "matches the app" matches "/Applications/Claude.app/Contents/MacOS/Claude"
		check "matches a per-user app" matches "/Users/a/Applications/Claude.app/Contents/MacOS/Claude --flag"
		check "spares Claude Usage" refuses matches "/Applications/Claude Usage.app/Contents/MacOS/Claude Usage"
		check "spares the bundled CLI" refuses matches "/Users/a/.local/share/claude/versions/bundles/x/claude.app/Contents/MacOS/claude"
	else
		check "matches the app" matches "/usr/lib/claude-desktop/claude-desktop"
		check "matches the launcher" matches "/usr/bin/claude-desktop --flag"
	fi
	check "spares claudent" refuses matches "bash /usr/local/bin/claudent lock"
	check "spares the CLI" refuses matches "claude"
done

echo
[ $failures -eq 0 ] && echo "All tests passed." || echo "$failures test(s) failed."
exit $((failures > 0))

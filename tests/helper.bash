# Shared setup: every test runs in its own directory, with a PATH that contains only
# the needed system tools and fake versions of wg, podman, docker, curl, crontab and id.

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

common_setup() {
	BIN="$BATS_TEST_TMPDIR/bin"
	WORK="$BATS_TEST_TMPDIR/work"
	CONFIG="$WORK/.config"
	export WG_DUMP="$BATS_TEST_TMPDIR/dump"
	export CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
	export API_RESPONSE="$BATS_TEST_TMPDIR/api.json"
	mkdir -p "$BIN" "$WORK"
	touch "$CURL_LOG"

	local tool
	for tool in bash awk sed date tail head cat mkdir grep mv jq install mktemp rm rmdir; do
		ln -s "$(type -P "$tool")" "$BIN/$tool"
	done
	stub sleep 'exit 0'
	cd "$WORK" || return 1
}

# stub <name> <body>: create a fake command
stub() {
	printf '#!/bin/bash\n%s\n' "$2" > "$BIN/$1"
	chmod +x "$BIN/$1"
}

# fake wg: prints the content of $WG_DUMP
stub_wg() {
	stub wg 'if [ "$2" = interfaces ]; then echo wg0; else cat "$WG_DUMP"; fi'
}

# fake curl: logs the arguments, and answers to the WGDashboard API with $API_RESPONSE
stub_curl() {
	stub curl 'echo "$*" >> "$CURL_LOG"
case "$*" in *getWireguardConfigurationInfo*) [ -f "$API_RESPONSE" ] || exit 7; cat "$API_RESPONSE" ;; esac'
}

# peer <public key> <minutes since the last handshake, or "never">
peer() {
	local seen=0
	[ "$2" = never ] || seen=$(($(date +%s) - $2 * 60))
	[ -f "$WG_DUMP" ] || printf 'private\tpublic\t51820\toff\n' > "$WG_DUMP"
	printf '%s\t(none)\t1.2.3.4:5678\t10.8.0.2/32\t%s\t0\t0\toff\n' "$1" "$seen" >> "$WG_DUMP"
}

guardian() {
	run env PATH="$BIN" bash "$REPO/wg-clients-guardian.sh" "$CONFIG"
}

assert_status() {
	[ "$status" -eq "$1" ] || { echo "expected status $1, got $status: $output"; return 1; }
}

assert_output_contains() {
	[[ "$output" == *"$1"* ]] || { echo "missing \"$1\" in: $output"; return 1; }
}

# assert_client <name> <online|offline>
assert_client() {
	[ "$(cat "$WORK/clients/$1.txt")" = "$2" ] || { echo "$1 is not $2"; ls "$WORK/clients"; return 1; }
}

# assert_calls <count> <text>: how many curl calls contain the text
assert_calls() {
	local count
	count=$(grep -cF -- "$2" "$CURL_LOG" || true)
	[ "$count" -eq "$1" ] || { echo "expected $1 calls to $2, got $count"; cat "$CURL_LOG"; return 1; }
}

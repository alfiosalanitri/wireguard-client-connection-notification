#!/usr/bin/env bats

load helper

KEY="AbC+12/3="
SAFE_KEY="AbC123"

setup() {
	common_setup
	stub_wg
	stub_curl
	cat > "$CONFIG" <<-EOF
		notification_channel=both
		timeout=5
		chat=42
		token=TOKEN
		gotify_host=https://gotify.test
		gotify_app_token=APP
		gotify_title=WG
	EOF
}

use_dashboard() {
	printf 'wgdashboard_api_url=https://dash.test\nwgdashboard_api_key=KEY\n' >> "$CONFIG"
}

api_returns_name() {
	printf '{"data":{"configurationPeers":[{"id":"%s","name":"%s","other":1}]}}' "$KEY" "$1" > "$API_RESPONSE"
}

# write_cache <age in seconds> <name>
write_cache() {
	mkdir -p clients
	printf '%s\n{"id":"%s","name":"%s"}\n' "$(($(date +%s) - $1))" "$KEY" "$2" > clients/.api_cache
}

# --- wg detection ---

@test "fails if wg is neither on the host nor in a container" {
	mv "$BIN/wg" "$BIN/hidden-wg"
	guardian
	assert_status 1
	assert_output_contains "wireguard is required"
}

@test "uses wg from the host" {
	peer "$KEY" never
	guardian
	assert_status 0
}

@test "uses wg from a docker or podman container" {
	peer "$KEY" never
	mv "$BIN/wg" "$BIN/container-wg"
	for engine in docker podman; do
		stub "$engine" '[ "$3" = which ] && exit 0; shift 3; exec container-wg "$@"'
		guardian
		assert_status 0
		assert_output_contains "$SAFE_KEY is offline"
		stub "$engine" 'exit 1'
	done
}

# --- arguments ---

@test "fails without a config file" {
	run env PATH="$BIN" bash "$REPO/wg-clients-guardian.sh"
	assert_status 1
	assert_output_contains "config file is required"
	run env PATH="$BIN" bash "$REPO/wg-clients-guardian.sh" missing
	assert_status 1
	assert_output_contains "doesn't exist"
}

@test "fails if there are no clients" {
	printf 'private\tpublic\t51820\toff\n' > "$WG_DUMP"
	guardian
	assert_status 1
	assert_output_contains "No wireguard clients"
}

# --- status changes ---

@test "notifies once when a client connects" {
	peer "$KEY" 1
	guardian
	assert_status 0
	assert_client "$SAFE_KEY" online
	assert_calls 1 "api.telegram.org"
	assert_calls 2 "$SAFE_KEY is connected from ip address 1.2.3.4"
	guardian
	assert_status 0
	assert_calls 1 "api.telegram.org"
}

@test "notifies when a client exceeds the timeout" {
	mkdir clients && echo online > "clients/$SAFE_KEY.txt"
	peer "$KEY" 10
	guardian
	assert_status 0
	assert_client "$SAFE_KEY" offline
	assert_output_contains "$SAFE_KEY is disconnected"
}

@test "keeps a client online until the timeout" {
	mkdir clients && echo online > "clients/$SAFE_KEY.txt"
	peer "$KEY" 4
	guardian
	assert_client "$SAFE_KEY" online
	assert_output_contains "no notification"
}

@test "notifies when an online client has no handshake anymore" {
	mkdir clients && echo online > "clients/$SAFE_KEY.txt"
	peer "$KEY" never
	guardian
	assert_client "$SAFE_KEY" offline
	assert_output_contains "$SAFE_KEY is disconnected"
}

@test "handles several clients" {
	peer "$KEY" 1
	peer "Other=" never
	guardian
	assert_status 0
	assert_client "$SAFE_KEY" online
	assert_client Other offline
}

# --- notification channel ---

@test "sends only to telegram" {
	peer "$KEY" 1
	sed -i 's/^notification_channel=.*/notification_channel=telegram/' "$CONFIG"
	guardian
	assert_calls 1 "api.telegram.org/botTOKEN"
	assert_calls 0 "gotify.test"
}

@test "sends only to gotify" {
	peer "$KEY" 1
	sed -i 's/^notification_channel=.*/notification_channel=gotify/' "$CONFIG"
	guardian
	assert_calls 0 "api.telegram.org"
	assert_calls 1 "https://gotify.test/message"
}

@test "an unreachable channel does not stop the other one or the next clients" {
	stub curl 'echo "$*" >> "$CURL_LOG"; exit 7'
	peer "$KEY" 1
	peer "Other=" 1
	guardian
	assert_status 0
	assert_calls 2 "api.telegram.org"
	assert_calls 2 "gotify.test"
	assert_client Other online
	assert_output_contains "Unable to reach Telegram"
	assert_output_contains "Unable to reach Gotify"
}

# --- names from wg0.conf ---

@test "reads the name from wg0.conf and migrates the old status file" {
	printf '[Peer]\n# peer_laptop\nPublicKey = %s\n' "$KEY" > wg0.conf
	echo "wg0_conf_path=$WORK/wg0.conf" >> "$CONFIG"
	mkdir clients && echo online > "clients/$SAFE_KEY.txt"
	peer "$KEY" 1
	guardian
	assert_status 0
	assert_client laptop online
	[ ! -e "clients/$SAFE_KEY.txt" ]
	assert_calls 0 "api.telegram.org"
}

# --- names from WGDashboard ---

@test "WGDashboard: without cache calls the API and stores the answer" {
	use_dashboard
	api_returns_name laptop
	peer "$KEY" 1
	guardian
	assert_status 0
	assert_client laptop online
	guardian
	assert_status 0
	assert_calls 1 "dash.test"
}

@test "WGDashboard: a fresh cache avoids the API call" {
	use_dashboard
	write_cache 60 laptop
	peer "$KEY" 1
	guardian
	assert_status 0
	assert_client laptop online
	assert_calls 0 "dash.test"
}

@test "WGDashboard: an expired cache is refreshed" {
	use_dashboard
	write_cache 90000 old
	api_returns_name new
	peer "$KEY" 1
	guardian
	assert_status 0
	assert_client new online
}

@test "WGDashboard: API unreachable, the expired cache is still used" {
	use_dashboard
	write_cache 90000 laptop
	peer "$KEY" 1
	guardian
	assert_status 0
	assert_client laptop online
	assert_calls 3 "dash.test"
}

@test "WGDashboard: API unreachable and no cache, the public key is used" {
	use_dashboard
	peer "$KEY" 1
	guardian
	assert_status 0
	assert_client "$SAFE_KEY" online
	assert_calls 1 "api.telegram.org"
}

@test "WGDashboard: names can contain spaces" {
	use_dashboard
	api_returns_name "My Phone"
	peer "$KEY" 1
	guardian
	assert_status 0
	assert_client "My Phone" online
	assert_output_contains "The client My Phone is connected"
}

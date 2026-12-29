#!/usr/bin/env bats

load helper

setup() {
	common_setup
	stub_wg
	stub id 'echo 0'
	stub crontab 'exit 1'
	ln -s "$(type -P curl)" "$BIN/curl"
	export WGN_BASE_URL="file://$REPO"
	export WGN_INSTALL_DIR="$BATS_TEST_TMPDIR/opt/wgn"
	export WGN_CRON_DIR="$BATS_TEST_TMPDIR/cron.d"
	CRON_FILE="$WGN_CRON_DIR/wireguard-client-connection-notification"
	mkdir -p "$WGN_CRON_DIR"
}

installer() {
	run env PATH="$BIN" bash "$REPO/install.sh" "$@"
}

@test "installs script, private config and cron job" {
	installer
	assert_status 0
	[ -x "$WGN_INSTALL_DIR/wg-clients-guardian.sh" ]
	cmp "$WGN_INSTALL_DIR/.config" "$REPO/.config-example"
	[ "$(stat -c %a "$WGN_INSTALL_DIR/.config")" = 600 ]
	[ "$(stat -c %a "$CRON_FILE")" = 644 ]
	grep -qF "* * * * * root cd $WGN_INSTALL_DIR && ./wg-clients-guardian.sh $WGN_INSTALL_DIR/.config" "$CRON_FILE"
}

@test "works when piped to bash" {
	run env PATH="$BIN" bash -c 'cat "$1" | bash' _ "$REPO/install.sh"
	assert_status 0
	[ -f "$CRON_FILE" ]
	run env PATH="$BIN" bash -c 'cat "$1" | bash -s -- --uninstall' _ "$REPO/install.sh"
	assert_status 0
	[ ! -e "$CRON_FILE" ]
}

@test "does nothing if the download of the installer is truncated" {
	run env PATH="$BIN" bash -c 'head -n -1 "$1" | bash' _ "$REPO/install.sh"
	[ ! -e "$WGN_INSTALL_DIR" ]
	[ ! -e "$CRON_FILE" ]
}

@test "an update keeps configuration and clients status" {
	installer
	echo mine > "$WGN_INSTALL_DIR/.config"
	echo old > "$WGN_INSTALL_DIR/wg-clients-guardian.sh"
	mkdir "$WGN_INSTALL_DIR/clients"
	echo online > "$WGN_INSTALL_DIR/clients/a.txt"
	installer
	assert_status 0
	[ "$(cat "$WGN_INSTALL_DIR/.config")" = mine ]
	[ "$(cat "$WGN_INSTALL_DIR/clients/a.txt")" = online ]
	cmp "$WGN_INSTALL_DIR/wg-clients-guardian.sh" "$REPO/wg-clients-guardian.sh"
}

@test "does not create a second cron job if the root crontab has one" {
	stub crontab 'echo "* * * * * cd /x && /x/wg-clients-guardian.sh /x/.config"'
	installer
	assert_status 0
	assert_output_contains "WARNING"
	[ ! -e "$CRON_FILE" ]
}

@test "ignores a commented line in the root crontab" {
	stub crontab 'echo "# * * * * * /x/wg-clients-guardian.sh /x/.config"'
	installer
	[ -f "$CRON_FILE" ]
}

@test "requires root" {
	stub id 'echo 1000'
	installer
	assert_status 1
	assert_output_contains "as root"
	[ ! -e "$WGN_INSTALL_DIR" ]
}

@test "requires cron" {
	WGN_CRON_DIR="$BATS_TEST_TMPDIR/missing" installer
	assert_status 1
	assert_output_contains "Install cron"
	[ ! -e "$WGN_INSTALL_DIR" ]
}

@test "requires wireguard" {
	mv "$BIN/wg" "$BIN/hidden-wg"
	installer
	assert_status 1
	assert_output_contains "wireguard is required"
	[ ! -e "$WGN_INSTALL_DIR" ]
}

@test "a failed download leaves the installation untouched" {
	installer
	echo current > "$WGN_INSTALL_DIR/wg-clients-guardian.sh"
	WGN_BASE_URL="file:///missing" installer
	assert_status 1
	assert_output_contains "can't download"
	[ "$(cat "$WGN_INSTALL_DIR/wg-clients-guardian.sh")" = current ]
}

@test "--uninstall removes the cron job and keeps the data" {
	installer
	installer --uninstall
	assert_status 0
	[ ! -e "$CRON_FILE" ]
	[ -f "$WGN_INSTALL_DIR/.config" ]
}

@test "--purge removes all our data" {
	installer
	mkdir "$WGN_INSTALL_DIR/clients"
	installer --purge
	assert_status 0
	[ ! -e "$CRON_FILE" ]
	[ ! -e "$WGN_INSTALL_DIR" ]
}

@test "--purge keeps files that are not ours" {
	installer
	touch "$WGN_INSTALL_DIR/other"
	installer --purge
	assert_status 0
	[ "$(ls -A "$WGN_INSTALL_DIR")" = other ]
}

@test "rejects unknown options and unsafe paths" {
	installer --wrong
	assert_status 1
	WGN_INSTALL_DIR="/tmp/a b" installer
	assert_status 1
	assert_output_contains "invalid install directory"
}

@test "the README installs the same version as install.sh" {
	version=$(sed -n 's/^readonly VERSION="\(.*\)"$/\1/p' "$REPO/install.sh")
	[ -n "$version" ]
	urls=$(grep -o 'connection-notification/[^/]*/install.sh' "$REPO/README.md")
	[ -n "$urls" ]
	! grep -vF "/$version/" <<< "$urls"
}

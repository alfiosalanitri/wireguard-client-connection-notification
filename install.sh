#!/bin/bash
# Install, update or remove wireguard-client-connection-notification.
#
#   install or update:         sudo bash install.sh
#   remove the cron job:       sudo bash install.sh --uninstall
#   remove also all the data:  sudo bash install.sh --purge
#
# Everything is inside functions and main is called on the last line, so nothing is
# installed if the download of this file is interrupted while it is piped to bash.
set -e

# release to install: keep it aligned with the git tag and the README
readonly VERSION="v1.0.0"
readonly NAME="wireguard-client-connection-notification"

readonly BASE_URL="${WGN_BASE_URL:-https://raw.githubusercontent.com/alfiosalanitri/$NAME/$VERSION}"
readonly INSTALL_DIR="${WGN_INSTALL_DIR:-/opt/$NAME}"
readonly CRON_DIR="${WGN_CRON_DIR:-/etc/cron.d}"
readonly CRON_FILE="$CRON_DIR/$NAME"
readonly SCRIPT="$INSTALL_DIR/wg-clients-guardian.sh"
readonly CONFIG="$INSTALL_DIR/.config"

TMP_DIR=""

fail() {
	printf "Error: %s\n" "$1" >&2
	exit 1
}

usage() {
	printf "Usage: install.sh [--uninstall | --purge]\n"
	printf "  (no option)  install, or update keeping configuration and clients status\n"
	printf "  --uninstall  remove the cron job, keep %s\n" "$INSTALL_DIR"
	printf "  --purge      remove the cron job, the script, the configuration and the clients status\n"
}

cleanup() {
	if [ -n "$TMP_DIR" ]; then
		rm -rf "${TMP_DIR:?}"
	fi
}

wireguard_exists() {
	command -v wg >/dev/null 2>&1 ||
		podman exec wireguard which wg >/dev/null 2>&1 ||
		docker exec wireguard which wg >/dev/null 2>&1
}

# true if the root crontab already runs the script (manual installation)
crontab_has_script() {
	crontab -l 2>/dev/null | grep -v '^[[:space:]]*#' | grep -q 'wg-clients-guardian\.sh'
}

write_cron_file() {
	cat > "$TMP_DIR/cron" <<EOF
# Created by $NAME/install.sh
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
* * * * * root cd $INSTALL_DIR && ./wg-clients-guardian.sh $CONFIG > /dev/null 2>&1
EOF
	install -m 644 "$TMP_DIR/cron" "$CRON_FILE"
}

install_all() {
	command -v curl >/dev/null 2>&1 || fail "curl is required. Install it and try again."
	wireguard_exists || fail "wireguard is required, on the host or in a container named \"wireguard\"."
	[ -d "$CRON_DIR" ] || fail "$CRON_DIR doesn't exist. Install cron and try again."

	TMP_DIR=$(mktemp -d)
	trap cleanup EXIT

	# download everything before touching the current installation
	local file
	for file in wg-clients-guardian.sh .config-example; do
		curl -fsSL "$BASE_URL/$file" -o "$TMP_DIR/$file" || fail "can't download $BASE_URL/$file"
	done
	bash -n "$TMP_DIR/wg-clients-guardian.sh" || fail "the downloaded script is not valid."

	mkdir -p "$INSTALL_DIR"
	install -m 755 "$TMP_DIR/wg-clients-guardian.sh" "$SCRIPT"
	install -m 644 "$TMP_DIR/.config-example" "$INSTALL_DIR/.config-example"
	printf "Script %s installed in %s\n" "$VERSION" "$INSTALL_DIR"

	if [ -f "$CONFIG" ]; then
		printf "Existing configuration kept: %s\n" "$CONFIG"
	else
		# only root can read it, because it contains the tokens
		install -m 600 "$TMP_DIR/.config-example" "$CONFIG"
		printf "Configuration created: %s\n" "$CONFIG"
	fi

	if crontab_has_script; then
		printf "\nWARNING: the root crontab already runs wg-clients-guardian.sh.\n"
		printf "The new cron job was NOT created, to avoid duplicate notifications. To switch to it:\n"
		printf "  1. copy your .config file and the clients directory to %s\n" "$INSTALL_DIR"
		printf "  2. remove the old line with: sudo crontab -e\n"
		printf "  3. run this installer again\n"
		return 0
	fi

	write_cron_file
	printf "Cron job created: %s\n" "$CRON_FILE"
	printf "\nNext steps:\n"
	printf "  1. edit the configuration: sudo nano %s\n" "$CONFIG"
	printf "  2. try it: sudo bash -c 'cd %s && ./wg-clients-guardian.sh .config'\n" "$INSTALL_DIR"
}

uninstall() {
	rm -f "${CRON_FILE:?}"
	printf "Cron job removed: %s\n" "$CRON_FILE"
	if crontab_has_script; then
		printf "WARNING: the root crontab still runs wg-clients-guardian.sh, remove it with: sudo crontab -e\n"
	fi
}

purge() {
	uninstall
	# remove only our files, never the whole directory
	rm -f "${SCRIPT:?}" "${CONFIG:?}" "${INSTALL_DIR:?}/.config-example"
	rm -rf "${INSTALL_DIR:?}/clients"
	if [ -d "$INSTALL_DIR" ] && ! rmdir "${INSTALL_DIR:?}" 2>/dev/null; then
		printf "%s contains other files and was kept.\n" "$INSTALL_DIR"
	else
		printf "Data removed: %s\n" "$INSTALL_DIR"
	fi
}

main() {
	case "${1:-}" in
		-h|--help) usage; return 0 ;;
		""|--uninstall|--purge) ;;
		*) usage >&2; exit 1 ;;
	esac

	[ "$(id -u)" -eq 0 ] || fail "run this script as root (sudo)."
	# the path ends up in a cron line and in rm: accept only simple absolute paths
	[[ "$INSTALL_DIR" =~ ^/[A-Za-z0-9._/-]+$ ]] || fail "invalid install directory: $INSTALL_DIR"

	case "${1:-}" in
		--uninstall) uninstall ;;
		--purge) purge ;;
		*) install_all ;;
	esac
}

main "$@"

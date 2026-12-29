#!/bin/bash
# Test lab: a real WireGuard server and client in Docker, with fake notification services.
#
#   docker/lab.sh test [scenario...]     run the end-to-end tests in parallel (default: all)
#   docker/lab.sh check                  run "make check" in a container, no tools needed on the computer
#   docker/lab.sh up <scenario>          start an environment, install the script, connect the client
#   docker/lab.sh shell <scenario>       open a shell on the server
#   docker/lab.sh run <scenario>         run the cron command once and show status and notifications
#   docker/lab.sh connect <scenario>     connect the client
#   docker/lab.sh disconnect <scenario>  disconnect the client
#   docker/lab.sh down <scenario>        remove the environment
set -eo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

# debian, ubuntu, fedora: wg on the host and the real cron daemon
# docker, podman:         wg in a container
# wg0conf, pivpn, wgdashboard: the sources of the client names
readonly SCENARIOS=(debian ubuntu fedora docker podman wg0conf pivpn wgdashboard)
readonly INSTALL_DIR=/opt/wireguard-client-connection-notification
readonly CRON_FILE=/etc/cron.d/wireguard-client-connection-notification

usage() {
	sed -n '2,/^set/{/^#/s/^# \{0,1\}//p}' lab.sh
	printf "\nScenarios: %s\n" "${SCENARIOS[*]}"
	exit 1
}

fail() {
	printf "FAILED: %s\n" "$1" >&2
	exit 1
}

# select_scenario <name> <project prefix>
select_scenario() {
	[[ " ${SCENARIOS[*]} " == *" $1 "* ]] || usage
	export SCENARIO="$1" SERVER_IMAGE=wgn-server-debian PRIVILEGED=false
	export COMPOSE_PROJECT_NAME="$2-$1"
	case "$1" in
		ubuntu|fedora) SERVER_IMAGE="wgn-server-$1" ;;
		docker|podman) SERVER_IMAGE="wgn-engine-$1" PRIVILEGED=true ;;
	esac
}

# build <image> <target> [build options]
build() {
	local image="$1" target="$2" log
	shift 2
	log=$(docker build -q -t "$image" --target "$target" "$@" . 2>&1) || { printf "%s\n" "$log" >&2; return 1; }
}

build_images() {
	local pids=() pid
	printf "Building the images...\n"
	build wgn-client client & pids+=($!)
	build wgn-mock mock & pids+=($!)
	for name in "$@"; do
		case "$name" in
			ubuntu) build wgn-server-ubuntu server --build-arg BASE_IMAGE=ubuntu:latest & pids+=($!) ;;
			fedora) build wgn-server-fedora server --build-arg BASE_IMAGE=fedora:latest & pids+=($!) ;;
			docker) build wgn-engine-docker engine --build-arg ENGINE_PACKAGES="docker.io docker-cli" & pids+=($!) ;;
			podman) build wgn-engine-podman engine --build-arg ENGINE_PACKAGES="podman crun" & pids+=($!) ;;
		esac
	done
	build wgn-server-debian server & pids+=($!)
	for pid in "${pids[@]}"; do
		wait "$pid" || fail "can't build the images"
	done
}

on() {
	docker compose exec -T "$@"
}

installer() {
	on server bash -c 'set -o pipefail; curl -fsSL file:///repo/install.sh | bash -s -- "$@"' _ "$@"
}

start() {
	docker compose up -d --wait --quiet-pull
	installer
	on server sed -i \
		-e 's/^timeout=.*/timeout=0/' \
		-e 's/^chat=.*/chat=42/' \
		-e 's/^token=.*/token=TEST/' \
		-e 's|^gotify_host=.*|gotify_host=http://mock:8080|' \
		-e 's/^gotify_app_token=.*/gotify_app_token=TEST/' \
		"$INSTALL_DIR/.config"
	case "$SCENARIO" in
		wg0conf) on server sed -i 's|^wg0_conf_path=.*|wg0_conf_path=/etc/wireguard/wg0.conf|' "$INSTALL_DIR/.config" ;;
		wgdashboard) on server sed -i \
			-e 's|^wgdashboard_api_url=.*|wgdashboard_api_url=http://mock:8080|' \
			-e 's/^wgdashboard_api_key=.*/wgdashboard_api_key=TEST/' "$INSTALL_DIR/.config" ;;
	esac
}

# run the command of the cron file, with the same minimal environment
run_job() {
	on server bash -c '
		command=$(sed -n "s/^\* \* \* \* \* root //p" "$1")
		path=$(sed -n "s/^PATH=//p" "$1")
		env -i HOME=/root PATH="$path" sh -c "$command"' _ "$CRON_FILE"
}

connect() {
	on client touch /shared/connect
	local _
	for _ in {1..50}; do
		if on client wg show wg0 latest-handshakes 2>/dev/null | awk '$2 > 0 { found = 1 } END { exit !found }'; then
			return 0
		fi
		sleep 0.2
	done
	fail "the client can't connect"
}

requests() {
	on mock cat /tmp/requests
}

# expect_requests <telegram and gotify messages, in any order>
expect_requests() {
	local expected actual
	expected=$(printf '%s\n' "$@" | sort)
	actual=$(requests | sort)
	[ "$actual" = "$expected" ] || fail "$(printf 'expected notifications:\n%s\nreceived:\n%s' "$expected" "$actual")"
}

expect_status() {
	[ "$(on server cat "$INSTALL_DIR/clients/$1.txt")" = "$2" ] || fail "$1 is not $2"
}

# show the logs of a failed scenario and remove its containers
finish_scenario() {
	local status=$?
	[ "$status" -eq 0 ] || docker compose logs --tail 30
	docker compose down -v -t 1 >/dev/null 2>&1
	exit "$status"
}

test_scenario() {
	trap finish_scenario EXIT
	start

	local name ip online offline _
	case "$SCENARIO" in
		wg0conf|pivpn) name="laptop" ;;
		wgdashboard) name="My Laptop" ;;
		*) name=$(on server cat /shared/client.pub | tr -cd 'a-zA-Z0-9') ;;
	esac
	ip=$(on client hostname -i | tr -d '[:space:]')
	online=("telegram: 🐉 Wireguard: \`$name is connected from ip address $ip\`" "gotify: $name is connected from ip address $ip")
	offline=("telegram: 🐉 Wireguard: \`$name is disconnected from ip address $ip\`" "gotify: $name is disconnected from ip address $ip")

	echo "- the client never connected: no notification"
	run_job
	expect_status "$name" offline
	[ -z "$(requests)" ] || fail "unexpected notifications"

	case "$SCENARIO" in
		debian|ubuntu|fedora)
			echo "- cron notifies the connection"
			on server sh -c 'if command -v crond; then crond; else cron; fi'
			connect
			for _ in {1..75}; do
				[ "$(requests | wc -l)" -lt 2 ] || break
				sleep 1
			done
			expect_requests "${online[@]}"
			expect_status "$name" online

			echo "- uninstall keeps the configuration"
			installer --uninstall
			on server sh -c "[ ! -e $CRON_FILE ] && [ -f $INSTALL_DIR/.config ]" || fail "wrong uninstall"

			echo "- no second cron job if the root crontab runs the script"
			on server sh -c 'echo "0 0 1 1 * /old/wg-clients-guardian.sh /old/.config" | crontab -'
			installer | grep WARNING
			on server test ! -e "$CRON_FILE" || fail "duplicate cron job"

			echo "- purge removes everything"
			installer --purge
			on server test ! -e "$INSTALL_DIR" || fail "wrong purge"
			;;
		*)
			echo "- the connection is notified once"
			connect
			run_job
			run_job
			expect_requests "${online[@]}"
			expect_status "$name" online

			echo "- the disconnection is notified after the timeout"
			docker compose stop -t 1 client
			sleep 61
			run_job
			expect_requests "${online[@]}" "${offline[@]}"
			expect_status "$name" offline
			;;
	esac
}

test_all() {
	local names=("$@") pids=() i failed=0
	[ "$#" -gt 0 ] || names=("${SCENARIOS[@]}")
	for i in "${names[@]}"; do
		[[ " ${SCENARIOS[*]} " == *" $i "* ]] || usage
	done
	build_images "${names[@]}"

	LOGS=$(mktemp -d)
	trap 'rm -rf "${LOGS:?}"' EXIT
	printf "Running %s scenarios in parallel, it takes about a minute and a half...\n" "${#names[@]}"
	for i in "${names[@]}"; do
		"$BASH" ./lab.sh _test "$i" > "$LOGS/$i" 2>&1 &
		pids+=($!)
	done
	for i in "${!names[@]}"; do
		if wait "${pids[$i]}"; then
			printf "ok      %s\n" "${names[$i]}"
		else
			failed=1
			printf "FAILED  %s\n" "${names[$i]}"
			sed 's/^/        /' "$LOGS/${names[$i]}"
		fi
	done
	return "$failed"
}

command="${1:-}"
[ "$#" -eq 0 ] || shift
case "$command" in
	test) test_all "$@" ;;
	check)
		build wgn-tools tools
		docker run --rm -v "$PWD/..:/repo:ro" -w /repo wgn-tools make check
		;;
	# internal: one scenario, with the images already built
	_test) select_scenario "${1:-}" wgn-test; test_scenario ;;
	up|shell|run|connect|disconnect|down)
		select_scenario "${1:-}" wgn-dev
		case "$command" in
			up)
				build_images "$SCENARIO"
				start
				connect
				printf "\nReady. Try: docker/lab.sh run %s\n" "$SCENARIO"
				;;
			shell) docker compose exec -w "$INSTALL_DIR" server bash || true ;;
			run)
				run_job
				on server sh -c "cd $INSTALL_DIR/clients && grep -H . -- *.txt"
				printf "\nNotifications received so far:\n"
				requests
				;;
			connect) docker compose start client; connect ;;
			disconnect) docker compose stop -t 1 client ;;
			down) docker compose down -v -t 1 ;;
		esac
		;;
	*) usage ;;
esac

#!/bin/bash
# WireGuard server: prepares the environment described by $SCENARIO
set -e

wait_for() {
	until "$@" >/dev/null 2>&1; do sleep 0.2; done
}

# cgroup v2: move the processes to a child group, needed to run containers inside a container
prepare_cgroup() {
	[ -f /sys/fs/cgroup/cgroup.controllers ] || return 0
	mkdir -p /sys/fs/cgroup/init
	# retry: the healthcheck can start a new process in the parent group in the meantime
	local _
	for _ in {1..50}; do
		xargs -rn1 < /sys/fs/cgroup/cgroup.procs > /sys/fs/cgroup/init/cgroup.procs 2>/dev/null || true
		if sed -e 's/ / +/g' -e 's/^/+/' < /sys/fs/cgroup/cgroup.controllers 2>/dev/null > /sys/fs/cgroup/cgroup.subtree_control; then
			return 0
		fi
		sleep 0.1
	done
	echo "can't prepare the cgroups" >&2
	return 1
}

wait_for test -s /shared/client.pub
wait_for test -s /shared/ca.pem
client_key=$(cat /shared/client.pub)

# trust the fake api.telegram.org
echo 'cacert = /shared/ca.pem' > /root/.curlrc

wg_prefix=()
case "$SCENARIO" in
	docker)
		prepare_cgroup
		dockerd --iptables=false --ip6tables=false --bridge=none --storage-driver=vfs > /var/log/dockerd.log 2>&1 &
		wait_for docker info
		;;
	podman)
		prepare_cgroup
		# overlay does not work inside another container
		mkdir -p /etc/containers
		printf '[storage]\ndriver = "vfs"\ngraphroot = "/var/lib/containers/storage"\nrunroot = "/run/containers/storage"\n' > /etc/containers/storage.conf
		;;
	wg0conf)
		printf '[Peer]\n# peer_laptop\nPublicKey = %s\nAllowedIPs = 10.8.0.2/32\n' "$client_key" > /etc/wireguard/wg0.conf
		;;
	pivpn)
		mkdir -p /etc/wireguard/keys
		echo "$client_key" > /etc/wireguard/keys/laptop_pub
		;;
esac

if [ "$SCENARIO" = docker ] || [ "$SCENARIO" = podman ]; then
	tar -C /opt/wireguard-root -c . | "$SCENARIO" import - localhost/wireguard >/dev/null
	"$SCENARIO" run -d --name wireguard --privileged --network host localhost/wireguard sleep infinity >/dev/null
	wg_prefix=("$SCENARIO" exec wireguard)
fi

"${wg_prefix[@]}" sh /lab/wg-server.sh "$client_key" > /shared/server.pub
touch /shared/ready
exec sleep infinity

# WireGuard Client Connection Notification

Receive notifications via Telegram or Gotify whenever a client connects or disconnects from a WireGuard tunnel.

> 🎬 Video walkthrough: [Get a Telegram or Gotify alert when a WireGuard client connects or disconnects](https://www.youtube.com/watch?v=ED18swyaBU0)

> 📖 Full write-up (how it works, design choices, limitations): [alfiosalanitri.it/projects/wireguard-client-connection-notification](https://www.alfiosalanitri.it/projects/wireguard-client-connection-notification)

## Installation and Setup

### Quick install

Run this command on your WireGuard server. It needs `curl`, cron and root privileges:

```bash
curl -fsSL https://raw.githubusercontent.com/alfiosalanitri/wireguard-client-connection-notification/v1.0.0/install.sh | sudo bash
```

If you prefer to read the script before running it:

```bash
curl -fsSL -O https://raw.githubusercontent.com/alfiosalanitri/wireguard-client-connection-notification/v1.0.0/install.sh
less install.sh
sudo bash install.sh
```

The installer:

- puts the script in `/opt/wireguard-client-connection-notification`
- creates the `.config` file there, readable only by root
- runs the script every minute with `/etc/cron.d/wireguard-client-connection-notification`

Then edit the configuration (see [Configure the Service](#2-configure-the-service) for the available options):

```bash
sudo nano /opt/wireguard-client-connection-notification/.config
```

**Update:** run the `install.sh` of the new version. Configuration and clients status are kept.

**Uninstall:** `--uninstall` removes the cron job and keeps your data, `--purge` removes everything:

```bash
curl -fsSL https://raw.githubusercontent.com/alfiosalanitri/wireguard-client-connection-notification/v1.0.0/install.sh | sudo bash -s -- --uninstall
```

**Already installed manually?** If the root crontab already runs the script, the installer does not add a second cron job and tells you how to switch.

## Manual installation

Follow these steps if you prefer to set up everything by hand.

### 1. Download the Files

Start by getting the required files onto your server with `curl`:

```bash
curl -L -O https://raw.githubusercontent.com/alfiosalanitri/wireguard-client-connection-notification/main/.config-example
curl -L -O https://raw.githubusercontent.com/alfiosalanitri/wireguard-client-connection-notification/main/wg-clients-guardian.sh
```

Alternatively use `wget`:

```bash
wget https://raw.githubusercontent.com/alfiosalanitri/wireguard-client-connection-notification/main/.config-example
wget https://raw.githubusercontent.com/alfiosalanitri/wireguard-client-connection-notification/main/wg-clients-guardian.sh
```


### 2. Configure the Service

1. Rename the configuration file template:

   ```bash
   mv .config-example .config
   ```

2. Edit the `.config` file to include your notification settings. Make sure to configure either Telegram or Gotify server details.

   Optional: Integrate with `wgdashboard` to resolve peer public keys to client names. This is done via the `getWireguardConfigurationInfo` API: set `wgdashboard_api_url` to the base URL of your wgdashboard (e.g. `https://localhost:8080`) and `wgdashboard_api_key` to your API key.

   Optional: Resolve client names from your WireGuard server configuration. Set `wg0_conf_path` to the path of your server config (e.g. `/etc/wireguard/wg0.conf`). The script reads the `# peer_<name>` comment placed before each `PublicKey` entry and uses it as the client name. This lookup runs first, before PiVPN keys and the wgdashboard API. Clients that were previously tracked under their sanitized public key are migrated automatically to the resolved name.

   ```ini
   [Peer]
   # peer_laptop
   PublicKey = AbC123...
   AllowedIPs = 10.8.0.2/32
   ```

### 3. Set Up Permissions and Schedule the Script

1. Grant execution permissions to the main script:

   ```bash
   sudo chmod +x /path/to/wireguard-client-connection-notification/wg-clients-guardian.sh
   ```

2. Add the script to the root user's cron job to run it periodically. Elevated privileges are required to access WireGuard tunnel information.

   - Open the root crontab editor:

     ```bash
     sudo crontab -e
     ```

   - Add the following line to execute the script every minute:

     ```bash
     * * * * * cd /path/to/wireguard-client-connection-notification && /path/to/wireguard-client-connection-notification/wg-clients-guardian.sh /path/to/wireguard-client-connection-notification/.config > /dev/null 2>&1
     ```

### 4. Start Receiving Notifications

Once everything is set up, the script will check for client connections or disconnections every minute and send a notification through your configured method.

## Development

The tests use fake `wg` and `docker` commands and never send notifications, so they don't need a WireGuard server. They require `bats`, `jq` and `shellcheck`:

```bash
make check   # lint and tests
make test    # only the tests
make lint    # only shellcheck
```

If you have Docker you don't need to install those tools: use `make docker-check`.

### Test lab with a real WireGuard

The `docker` directory recreates the supported environments, with a WireGuard server and a client that really connect. You need a Linux kernel with the WireGuard module, Docker with Compose, and nothing else. Telegram, Gotify and WGDashboard are replaced by a fake service, and the containers have no Internet access.

```bash
make e2e                            # test all the scenarios in parallel
make e2e SCENARIO="docker podman"   # only some of them
```

| Scenario | What it recreates |
|---|---|
| `debian`, `ubuntu`, `fedora` | WireGuard on the host, script started by the real cron |
| `docker`, `podman` | WireGuard in a container named `wireguard` |
| `wg0conf`, `pivpn`, `wgdashboard` | the sources of the client names |

To work by hand in one environment:

```bash
docker/lab.sh up debian           # start it, install the script and connect the client
docker/lab.sh run debian          # run the cron command once, show status and notifications
docker/lab.sh disconnect debian   # then wait a minute and run it again
docker/lab.sh connect debian
docker/lab.sh shell debian        # open a shell on the server
docker/lab.sh down debian         # remove it
```

The repository is mounted in `/repo`: after a change, run `bash /repo/install.sh` in the shell to update the installed script.

The `docker` and `podman` scenarios use a privileged container, because they run a container inside another one.

To publish a release, update the version in `install.sh` and in this file, then create the git tag with the same name.

## Acknowledgements

This project was inspired by and built upon the work done by the [PiVPN](https://github.com/pivpn/pivpn) project. Special thanks to the PiVPN team for their `clientSTAT.sh` script, which served as a foundation for understanding and managing WireGuard client connections. You can find the original script [here](https://github.com/pivpn/pivpn/blob/master/scripts/wireguard/clientSTAT.sh).
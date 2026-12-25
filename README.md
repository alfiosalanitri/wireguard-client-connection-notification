# WireGuard Client Connection Notification

Receive notifications via Telegram or Gotify whenever a client connects or disconnects from a WireGuard tunnel.

> 🎬 Video walkthrough: [Get a Telegram or Gotify alert when a WireGuard client connects or disconnects](https://www.youtube.com/watch?v=YvMNmV2XfXA)

> 📖 Full write-up (how it works, design choices, limitations): [alfiosalanitri.it/projects/wireguard-client-connection-notification](https://www.alfiosalanitri.it/projects/wireguard-client-connection-notification)

## Installation and Setup

Follow these steps to set up the notification service on your WireGuard server.

### 1. Clone the Repository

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

## Acknowledgements

This project was inspired by and built upon the work done by the [PiVPN](https://github.com/pivpn/pivpn) project. Special thanks to the PiVPN team for their `clientSTAT.sh` script, which served as a foundation for understanding and managing WireGuard client connections. You can find the original script [here](https://github.com/pivpn/pivpn/blob/master/scripts/wireguard/clientSTAT.sh).
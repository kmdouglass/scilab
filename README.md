# scilab
Self-hosted services for a science lab

See [REMOTE.md](REMOTE.md) for lebpc39's remote GPU development setup
(TigerVNC + VirtualGL).

## Deployments

### Deployment command

Apply the configuration from the server's directory:

```console
nix run nixpkgs#nixos-rebuild -- switch --flake .#<SERVER_NAME> \
  --target-host <USER>@<SERVER_NAME> --build-host <USER>@<SERVER_NAME> --ask-sudo-password
```

### Checking which commit is deployed

Each system records the git commit of this repo it was built from. On the
server, run:

```console
nixos-version --configuration-revision
```

It prints a commit hash, with `-dirty` appended if the build came from a
checkout with uncommitted changes. Compare it with the head of `main` to
check that the weekly automatic upgrade ran. Because the commit is part of
the system, every new commit on `main` gives a new system generation, even
one that only changes documentation. Nothing restarts or reboots for that.

### Upgrading to a new NixOS release

NixOS releases come out around the end of May and November, and each one is
supported for about a month after the next. The weekly update workflow only
follows the release named in a server's `flake.nix`, so moving to a new one is
a manual job. Do it while someone is on site, in case the machine doesn't come
back after a reboot.

1. Read the release notes at <https://nixos.org/manual/nixos/stable/release-notes>
   for removed or renamed options.
2. In `servers/<SERVER_NAME>/flake.nix`, change the `nixpkgs.url` release, for
   example from `nixos-26.05` to `nixos-26.11`.
3. From the server's directory, update the lock file and build without
   activating:

   ```console
   nix flake update nixpkgs
   nix build --no-link '.#nixosConfigurations.<SERVER_NAME>.config.system.build.toplevel'
   ```

4. Merge the change into `main` through a pull request, then deploy it with
   the command above and reboot.

Do not change `system.stateVersion`. It tracks the release a machine was first
installed with, not the one it runs.

### Out-of-band files

These files must be deployed out-of-band to the target machine:

- `/etc/mosquitto/secrets/laboleb.password` - The password for the laboleb mosquitto user
- `/etc/influxdb2/secrets/laboleb.password` - The password for the laboleb InfluxDB2 user (must be owned by the `influxdb2:influxdb2` Linux user:group)
- `/etc/influxdb2/secrets/laboleb.token` - API token generated with the command `openssl rand -hex 32`
- `/etc/influxdb2/secrets/grafana.token` - Read-only API token for the
  `leb_time_series_data` bucket, used by Grafana's InfluxDB datasource.
  Generate it with `openssl rand -hex 32`. Must be owned by the
  `influxdb2:influxdb2` Linux user:group with mode `600`; InfluxDB2 won't
  start without it.
- `/etc/telegraf/secrets.env` - Credentials Telegraf uses to connect to the local Mosquitto broker as the laboleb user, and to authenticate to InfluxDB2:

  ```
  MQTT_USERNAME=laboleb
  MQTT_PASSWORD=<same password as /etc/mosquitto/secrets/laboleb.password>
  INFLUX_TOKEN=<same token as /etc/influxdb2/secrets/laboleb.token>
  ```

- `/etc/tigervnc/secrets/douglass.password` - VNC password for the TigerVNC
  remote desktop session, generated on the target machine with:

  ```console
  mkdir -p /etc/tigervnc/secrets
  vncpasswd /etc/tigervnc/secrets/douglass.password
  ```

  Also run `loginctl enable-linger douglass` once so the on-demand
  `systemctl --user start tigervnc` session survives closing the SSH
  connection that started it. See [REMOTE.md](REMOTE.md) for full setup and
  usage.

- `/etc/caddy/secrets.env` - Password hash for the PhD goals page at
  `/goals/` (username `leb`). Without it the page stays locked. Generate the
  hash on any machine with Nix (it prompts for the password):

  ```console
  nix-shell -p caddy --run 'caddy hash-password'
  ```

  Then, on the target machine:

  ```console
  sudo mkdir -p /etc/caddy
  echo 'GOALS_AUTH_HASH=<hash>' | sudo tee /etc/caddy/secrets.env
  sudo chmod 600 /etc/caddy/secrets.env
  sudo systemctl restart caddy
  ```

  Use single quotes so the shell leaves the `$` signs in the hash alone.

- `/etc/grafana/secrets/admin.password` - Password for Grafana's `admin`
  user. Grafana only reads it when it first creates that user, so after the
  first start change the password in the UI (or with
  `grafana cli admin reset-admin-password`) instead.
- `/etc/grafana/secrets/secret.key` - Key Grafana encrypts datasource secrets
  with, generated with `openssl rand -hex 32`. Don't change it once Grafana
  has started, or the secrets it has stored can't be decrypted.

  Both are read by systemd, so they can be owned by root with mode `600`.
  Grafana won't start without them.

- `/etc/scilab-private/servers/lebpc39/network-local.nix` - Copy of the file
  from the `scilab-private` repo. The weekly automatic upgrade runs on the
  server, where the repo's `flake.lock` path to `scilab-private` doesn't
  exist, so it reads this copy instead. Update it whenever the original
  changes.

- `/etc/cifs/secrets/sb-nas1.credentials` - Login for the `sb-nas1` network
  drive mounted at `/mnt/sb-nas1` (read-only) and `/mnt/nixel-analyses`
  (a single folder, writable). Must be owned by root with mode `600`:

  ```
  username=douglass
  password=<password>
  ```

### Accessing InfluxDB2

InfluxDB2's UI is intentionally not exposed on the firewall or reverse-proxied
(its web UI hardcodes absolute paths and has no subpath config, so it can't
be proxied cleanly under a path prefix). Reach it via an SSH tunnel, the same
way VNC is accessed (see [REMOTE.md](REMOTE.md)):

```console
ssh -L 8086:localhost:8086 douglass@lebpc39
```

Then browse `http://localhost:8086`.

### Accessing Grafana

Grafana is at <http://lebpc39.epfl.ch/grafana/> and opens on the lab
environment dashboard (temperature and humidity). Anyone can view dashboards
without logging in; sign in as `admin` (password in
`/etc/grafana/secrets/admin.password` on first start) to explore data.

Dashboards are defined in `servers/lebpc39/dashboards/` and are read-only in
the UI; change them there and redeploy. To add a sensor or rename one, edit
the `sensors` list in `dashboards/environment.nix`. A sensor that isn't in
the list still shows up, under its MQTT topic.

### Private flake input

Nix flakes only see files tracked by Git, so anything with real
host-specific values (currently just network settings) lives outside this
repo, in its own private, local-only git repository, and is pulled in as a
flake input named `scilab-private`.

On whichever machine you run the deploy command from, set it up once:

```console
mkdir -p ~/src/scilab-private/servers/<SERVER_NAME>
cd ~/src/scilab-private
git init
cat > servers/<SERVER_NAME>/network-local.nix <<'EOF'
{
  address = "w.w.w.w";
  prefixLength = 24;
  gateway = "x.x.x.x";
  nameservers = [ "y.y.y.y" "z.z.z.z" ];
}
EOF
git add servers/<SERVER_NAME>/network-local.nix
git commit -m "Add <SERVER_NAME> network settings"
```

`flake.nix` points at `git+file:///home/kmd/src/scilab-private` by default. If
you're deploying from a different machine or user, override it:

```console
nix run nixpkgs#nixos-rebuild -- switch --flake .#<SERVER_NAME> \
  --override-input scilab-private git+file:///path/to/your/scilab-private \
  --target-host root@<SERVER_NAME>
```

Whenever you edit a file under `scilab-private`, commit it there before
deploying (Nix reads the latest committed revision of that repo).

### hardware-configuration.nix

Each server's `hardware-configuration.nix` is generated on that machine by
`nixos-generate-config` and committed as-is into this repo (unlike
`network-local.nix`, it holds no sensitive values — just filesystem labels
and detected kernel modules — and the flake needs it to evaluate at all). If
a server's hardware changes (disk swapped, NIC added, etc.), regenerate it
there and copy the updated file back into this repo.

Then commit the update. Deploying without doing this risks the config
referencing stale device labels.

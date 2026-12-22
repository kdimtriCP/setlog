# Deploying setlog

This directory contains the systemd unit files, environment configuration, and supporting files for running setlog as a user-level service on a Linux host. The service exposes gRPC on the tailnet with a `tailscale cert` TLS certificate and HTTP on localhost.

## Install once

Enable HTTPS in the Tailscale admin console, then set up the service directories, certificate permissions, environment configuration, and systemd units. Machine-specific values are not in git: the files carry `@HOME@`, `@USER@`, `@TAILNET_IP@` and `@TAILNET_NAME@`, and the `sed` commands below fill them in.

```
# admin console → DNS → HTTPS Certificates → Enable HTTPS (MagicDNS is already on)
tailscale status --json | jq -r '.CertDomains[]'        # the name the certificate is issued for
git clone git@github.com:kdimtriCP/setlog.git ~/setlog/src
install -d -m 700 ~/setlog ~/setlog/bin ~/setlog/data ~/setlog/tls
sed "s|@USER@|$USER|" ~/setlog/src/server/deploy/tailscaled-permit-cert.conf \
    | sudo install -D -m 644 /dev/stdin /etc/systemd/system/tailscaled.service.d/setlog-cert.conf
sudo systemctl daemon-reload && sudo systemctl restart tailscaled
install -m 600 ~/setlog/src/server/deploy/env.example ~/setlog/env
sed -i -e "s|@HOME@|$HOME|" \
    -e "s|@TAILNET_IP@|$(tailscale ip -4)|" \
    -e "s|@TAILNET_NAME@|$(tailscale status --json | jq -r '.CertDomains[0]')|" \
    -e "s|^AUTH_TOKEN=.*|AUTH_TOKEN=$(openssl rand -hex 32)|" ~/setlog/env
(cd ~/setlog/src/server && go build -o ~/setlog/bin/ ./cmd/...)
install -D -m 644 -t ~/.config/systemd/user/ ~/setlog/src/server/deploy/setlog.service \
    ~/setlog/src/server/deploy/setlog-cert.service \
    ~/setlog/src/server/deploy/setlog-cert.timer
sudo loginctl enable-linger "$USER"
systemctl --user daemon-reload
systemctl --user start setlog-cert.service
systemctl --user enable --now setlog.service setlog-cert.timer
```

## Rebuild after a merge

Pull the latest changes and rebuild the binary.

```
git -C ~/setlog/src pull --ff-only
(cd ~/setlog/src/server && go build -o ~/setlog/bin/ ./cmd/...)
systemctl --user restart setlog.service
```

If `server/deploy/` changed too, repeat the unit `install` line and run `daemon-reload`. Variables that are new in `env.example` have to be added to `~/setlog/env` by hand: without `TLS_CERT_DOMAIN` the certificate renewal fails.

## Operate

Monitor the service, check the certificate status, and run commands against the live database.

```
systemctl --user status setlog.service
journalctl --user -u setlog.service -f
go version -m ~/setlog/bin/api | grep vcs.revision        # deployed commit
openssl x509 -noout -enddate -in ~/setlog/tls/cert.pem
systemctl --user list-timers setlog-cert.timer
journalctl --user -u setlog-cert.service -n 5                # renewal result
tailscale ip -4   # must equal the host part of GRPC_ADDR in ~/setlog/env
TOKEN=$(sed -n 's/^AUTH_TOKEN=//p' ~/setlog/env)              # the token a client needs
(set -a; . ~/setlog/env; exec ~/setlog/bin/cli <command>)     # cli against the live db
curl -s 127.0.0.1:8080/stats | jq                             # sync counters, log size, cursors
(set -a; . ~/setlog/env; exec ~/setlog/bin/cli stats) | jq    # the same without the api
```

Counters live in the database and survive restarts; they start at zero when the migration that adds them is applied. A push is rejected whole, so `rejected` counts every event of the refused batch: a number that keeps growing means a client is retrying a bad batch. `last_push_at` and `cursor.pulled_at` tell when a device was last heard from.

## Restore from a snapshot

Stop the service, restore the database from a snapshot, and restart.

```
sudo -n snapper -c home list
systemctl --user stop setlog.service
mkdir -p ~/setlog/data/pre-restore && mv ~/setlog/data/setlog.db* ~/setlog/data/pre-restore/
cp "$(dirname "$HOME")"/.snapshots/<N>/snapshot/"$USER"/setlog/data/setlog.db* ~/setlog/data/ \
    && rm -f ~/setlog/data/setlog.db-shm \
    && systemctl --user start setlog.service
```

Copy `setlog.db` and `setlog.db-wal` from the same snapshot, never one without the other: the snapshot is atomic, so together they are a consistent, crash-safe state. The same goes for `env` and `tls/` if they were lost. This relies on passwordless `sudo -n` for `snapper` and on the user's read ACL on the `.snapshots` directory already being set up.

## Staging

A second instance for client tests, next to the live one. The event log is append-only, so a test event sent to the live server stays there for good; staging can be wiped. It runs the same binary with the same certificate, and has its own token, ports and database in `~/setlog-staging`.

| | live | staging |
|---|---|---|
| address for a client | `TLS_CERT_DOMAIN` from `~/setlog/env`, port 9090 | the same name, port 9091 |
| HTTP, localhost only | `127.0.0.1:8080` | `127.0.0.1:8081` |
| token | `AUTH_TOKEN` in `~/setlog/env` | `AUTH_TOKEN` in `~/setlog-staging/env` |
| database | `~/setlog/data` | `~/setlog-staging/data` |

Install once, after the live instance. The last command creates the database, loads the seed and starts the service:

```
install -d -m 700 ~/setlog-staging ~/setlog-staging/data
install -m 600 ~/setlog/src/server/deploy/env.staging.example ~/setlog-staging/env
sed -i -e "s|@HOME@|$HOME|" \
    -e "s|@TAILNET_IP@|$(tailscale ip -4)|" \
    -e "s|^AUTH_TOKEN=.*|AUTH_TOKEN=$(openssl rand -hex 32)|" ~/setlog-staging/env
install -m 644 ~/setlog/src/server/deploy/staging-seed.csv ~/setlog-staging/seed.csv
install -D -m 644 -t ~/.config/systemd/user/ ~/setlog/src/server/deploy/setlog-staging.service \
    ~/setlog/src/server/deploy/setlog-staging-reset.service
systemctl --user daemon-reload
systemctl --user enable setlog-staging.service
systemctl --user start setlog-staging-reset.service
```

Reset: stop, wipe the database, migrate, import the seed, start. The command returns when staging answers again:

```
systemctl --user start setlog-staging-reset.service
```

The seed is synthetic, and its event ids are the same after every reset. A client that has synced with staging before must drop its replica and cursor too: `server_seq` starts from 1 again.

```
journalctl --user -u setlog-staging-reset.service -n 20       # why a reset failed; staging stays stopped
TOKEN=$(sed -n 's/^AUTH_TOKEN=//p' ~/setlog-staging/env)      # the token a client needs
SQLITE_PATH=~/setlog-staging/data/setlog.db ~/setlog/bin/cli verify
```

Restarting `setlog.service` restarts staging as well, so it picks up a rebuilt binary and a renewed certificate. Stopping `setlog.service` stops staging, and starting it again does not bring staging back: run `systemctl --user start setlog-staging.service`.

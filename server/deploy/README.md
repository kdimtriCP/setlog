# setlog on dell

This directory contains the systemd unit files, environment configuration, and supporting files for running setlog as a user-level service on dell. The service exposes gRPC on the tailnet with a `tailscale cert` TLS certificate and HTTP on localhost.

## Install once

Enable HTTPS in the Tailscale admin console, then set up the service directories, certificate permissions, environment configuration, and systemd units.

```
# admin console → DNS → HTTPS Certificates → Enable HTTPS (MagicDNS is already on)
tailscale status --json | jq -r '.CertDomains[]'        # → nsdev.tail5948a4.ts.net
git clone git@github.com:kdimtriCP/setlog.git ~/setlog/src
install -d -m 700 ~/setlog ~/setlog/bin ~/setlog/data ~/setlog/tls
sudo install -D -m 644 ~/setlog/src/server/deploy/tailscaled-permit-cert.conf \
    /etc/systemd/system/tailscaled.service.d/setlog-cert.conf
sudo systemctl daemon-reload && sudo systemctl restart tailscaled
install -m 600 ~/setlog/src/server/deploy/env.example ~/setlog/env
sed -i "s/^AUTH_TOKEN=.*/AUTH_TOKEN=$(openssl rand -hex 32)/" ~/setlog/env
(cd ~/setlog/src/server && go build -o ~/setlog/bin/ ./cmd/...)
install -D -m 644 -t ~/.config/systemd/user/ ~/setlog/src/server/deploy/setlog.service \
    ~/setlog/src/server/deploy/setlog-cert.service \
    ~/setlog/src/server/deploy/setlog-cert.timer
sudo loginctl enable-linger kdimtri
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

If `server/deploy/` changed too, repeat the unit `install` line and run `daemon-reload`.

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
```

## Restore from a snapshot

Stop the service, restore the database from a snapshot, and restart.

```
sudo -n snapper -c home list
systemctl --user stop setlog.service
mkdir -p ~/setlog/data/pre-restore && mv ~/setlog/data/setlog.db* ~/setlog/data/pre-restore/
cp /home/.snapshots/<N>/snapshot/kdimtri/setlog/data/setlog.db* ~/setlog/data/ \
    && rm -f ~/setlog/data/setlog.db-shm \
    && systemctl --user start setlog.service
```

Copy `setlog.db` and `setlog.db-wal` from the same snapshot, never one without the other: the snapshot is atomic, so together they are a consistent, crash-safe state. The same goes for `env` and `tls/` if they were lost. This relies on passwordless `sudo -n` for `snapper` and on the user's read ACL on `/home/.snapshots` already being set up.

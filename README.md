# octarineServer

A personal home server image: a [bootc](https://github.com/bootc-dev/bootc) image built on Universal Blue's
[uCore](https://github.com/ublue-os/ucore) HCI (Fedora CoreOS), signed and rebuilt daily. It makes one home server reproducible
and is shared in case parts of it are useful to you. It is one person's configuration with no promises: read what it changes before you
run it.

## Build status

| Image | main | testing |
|---:|---:|---:|
| octarine-server | [![main](https://github.com/redcodeworks/octarine-server/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/redcodeworks/octarine-server/actions/workflows/build.yml?query=branch%3Amain) | [![testing](https://github.com/redcodeworks/octarine-server/actions/workflows/build.yml/badge.svg?branch=testing)](https://github.com/redcodeworks/octarine-server/actions/workflows/build.yml?query=branch%3Atesting) |

## Requirements

- A machine that runs Fedora CoreOS or uCore (or any other bootc based system that can rebase to an OCI image), with UEFI boot.
- An internet connection for the install and for updates.

## What this is for

This image is the home of the author's open-source lakehouse stack: PostgreSQL, Valkey, SeaweedFS (S3-compatible storage), Kafka,
Lakekeeper (Iceberg catalog), Trino (SQL engine) and pgAdmin, with Traefik and Gluetun in front, all as Podman services. **Every service is opt-in and off**: the image enables and starts
nothing, and every port is bound to `127.0.0.1` only. You turn on what you need, and nothing is reachable from the network until you
decide so.

The host basics come from the uCore HCI base: Cockpit (the web console and its modules), libvirt and QEMU, Podman, Tailscale and
automatic update staging. Tailscale is installed but disabled; enable it with `sudo systemctl enable --now tailscaled` and
`sudo tailscale up`.

| Service | Port on 127.0.0.1 |
|---|---|
| PostgreSQL | 5432 |
| Valkey | 6379 |
| SeaweedFS S3 / master / filer | 8333 / 9333 / 8889 |
| Kafka | 9092 |
| Lakekeeper (Iceberg REST catalog) | 8181 |
| Trino | 8080 |
| pgAdmin | 9876 |
| Traefik | 80, 443 |

### Use the services

Create the passwords once, as root (random values, never shown; an existing secret is not overwritten):

```
head -c 24 /dev/urandom | base64 | sudo podman secret create postgresql-password -
head -c 24 /dev/urandom | base64 | sudo podman secret create valkey-password -
head -c 24 /dev/urandom | base64 | sudo podman secret create pgadmin-password -
head -c 24 /dev/urandom | base64 | sudo podman secret create lakekeeper-db-password -
head -c 32 /dev/urandom | base64 | sudo podman secret create lakekeeper-encryption-key -
ak=$(head -c 96 /dev/urandom | base64 -w0 | tr -d '/+=' | cut -c1-20)
sk=$(head -c 96 /dev/urandom | base64 -w0 | tr -d '/+=' | cut -c1-40)
printf %s "$ak" | sudo podman secret create s3-access-key -
printf %s "$sk" | sudo podman secret create s3-secret-key -
printf '{"identities":[{"name":"admin","credentials":[{"accessKey":"%s","secretKey":"%s"}],"actions":["Admin","Read","Write","List","Tagging"]}]}\n' "$ak" "$sk" \
  | sudo podman secret create seaweedfs-s3-config -
```

Then start and stop services with systemd (the SeaweedFS keys are read back with
`sudo podman secret inspect --showsecret seaweedfs-s3-config`):

```
sudo systemctl start datastore-pod     # PostgreSQL, Valkey, SeaweedFS
sudo systemctl start kafka-pod         # Kafka
sudo systemctl start pgadmin           # web client for PostgreSQL
sudo systemctl start catalog-pod       # Lakekeeper (first runs its init steps, see below)
sudo systemctl start trino-pod         # Trino (starts everything it needs)
sudo systemctl stop datastore-pod kafka-pod pgadmin
```

To make a service start at boot, `sudo systemctl enable` it after a drop-in adds a `[Install]` section with
`WantedBy=multi-user.target`. To reach a service from the network on purpose, copy its unit from `/usr/share/containers/systemd/` to
`/etc/containers/systemd/`, change its `PublishPort=127.0.0.1:...` lines (and open the firewall port yourself), and run
`sudo systemctl daemon-reload`. Data lives in Podman volumes on the server; they are not backed up by this image.

The Lakekeeper and Trino units chain small init units (all `Type=oneshot`, run by the same `systemctl start`, in this order):
`init-postgres` (roles and databases), `init-s3-bucket` (buckets `warehouse` and `exchange`), `init-lakekeeper-migrate` (schema),
Lakekeeper itself, `init-lakekeeper` (bootstrap, warehouse `lakehouse`, namespaces `default`, `bronze`, `silver`, `gold`, `bi`),
`init-trino-conf` (writes Trino's catalogs), then Trino. They are idempotent; `sudo systemctl restart init-trino-conf` rewrites
Trino's configuration after a secret changed.

pgAdmin starts without any server defined. Log in as `admin@example.com` with the `pgadmin-password` secret and add a server: host
`pgsql`, port 5432, user `postgres`, password from the `postgresql-password` secret.

### Traefik and Gluetun

Two more units ship off and loopback only: Traefik (reverse proxy on `127.0.0.1:80` and `:443`) and Gluetun (VPN client). Start them with
`sudo systemctl start traefik` and `sudo systemctl start gluetun`.

- Traefik reads its routers, services and certificates from files in `/etc/traefik/dynamic` (an empty directory, yours to fill). The
  dashboard, the API, certificate automation and the container provider are not configured.
- Gluetun reads its settings from `/etc/gluetun/gluetun.env` (a root-only directory, you create the file with mode 600). Set at least
  `VPN_SERVICE_PROVIDER`, `VPN_TYPE` (`wireguard` or `openvpn`), the credentials (`WIREGUARD_PRIVATE_KEY`, or `OPENVPN_USER` and
  `OPENVPN_PASSWORD`) and `SERVER_COUNTRIES`; the variables for your provider are in the Gluetun wiki. Route another container through
  it with `Network=gluetun.container` in that container's Quadlet.

## Install

On a machine that already runs a bootc based system, switch to the image and reboot (the image carries its own signature policy, so the
first switch from a system that does not have it uses `ostree-unverified-registry:` once):

```
sudo bootc switch --enforce-container-sigpolicy ghcr.io/redcodeworks/octarine-server:latest
sudo systemctl reboot
```

The `latest` tag is the tested image from the `main` branch, `testing` follows the `testing` branch. Updates are staged automatically
and applied at the next reboot; `sudo bootc rollback` returns to the previous image.

The images are signed with [cosign](https://github.com/sigstore/cosign); the public key is [`cosign.pub`](cosign.pub):

```
cosign verify --key cosign.pub ghcr.io/redcodeworks/octarine-server:latest
```

## Contributing

This is a personal image; see `AGENTS.md`. Fork it rather than sending changes here.

## License

Apache-2.0, see `LICENSE`.

## Credits

This image is built on [Universal Blue](https://universal-blue.org)'s [uCore](https://github.com/ublue-os/ucore) (`ucore-hci`, itself
built on [Fedora CoreOS](https://fedoraproject.org/coreos/)), and its signature is checked against uCore's public key before every build.

The build scripts, the signing and the CI pipeline are derived from the author's desktop image
[octarine-os](https://github.com/redcodeworks/octarine-os), whose numbered build scripts follow
[Bluefin](https://github.com/ublue-os/bluefin) (Universal Blue, Apache-2.0). Layers are split with
[chunkah](https://github.com/coreos/chunkah).

## About this repo

This is a personal project, assisted by Claude (Anthropic's coding assistant), so please excuse the slop.
I have only tested it on my own server and will not actively maintain it beyond my own needs.

### Fork it

If you find something valuable here, you are encouraged to fork it: change the image name and organization in `config/image.env`,
generate your own signing key and replace `cosign.pub`, and adjust the package list (`packages/packages.txt`) and the files under
`system_files/` to your taste. The steps are in `CLAUDE.md`.

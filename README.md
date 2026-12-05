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

## Highlights

From the uCore HCI base, not added here: Cockpit (the web console and its modules), libvirt and QEMU, Podman, Tailscale and automatic update staging.

Added here: a ready-to-start data stack, shipped **off**. PostgreSQL, Valkey and SeaweedFS (S3-compatible object store) run in one
Podman pod, and Kafka in a second one. Nothing starts at boot, and every port is bound to `127.0.0.1` only, so nothing is reachable from
the network until you decide so.

| Service | Port on 127.0.0.1 |
|---|---|
| PostgreSQL | 5432 |
| Valkey | 6379 |
| SeaweedFS S3 / master / filer | 8333 / 9333 / 8889 |
| Kafka | 9092 |

### Use the data stack

Create the passwords once, as root (random values, never shown; an existing secret is not overwritten):

```
head -c 24 /dev/urandom | base64 | sudo podman secret create postgresql-password -
head -c 24 /dev/urandom | base64 | sudo podman secret create valkey-password -
ak=$(head -c 96 /dev/urandom | base64 -w0 | tr -d '/+=' | cut -c1-20)
sk=$(head -c 96 /dev/urandom | base64 -w0 | tr -d '/+=' | cut -c1-40)
printf '{"identities":[{"name":"admin","credentials":[{"accessKey":"%s","secretKey":"%s"}],"actions":["Admin","Read","Write","List","Tagging"]}]}\n' "$ak" "$sk" \
  | sudo podman secret create seaweedfs-s3-config -
```

Then start and stop the pods (the SeaweedFS keys are read back with `sudo podman secret inspect --showsecret seaweedfs-s3-config`):

```
sudo systemctl start datastore-pod     # PostgreSQL, Valkey, SeaweedFS
sudo systemctl start kafka-pod         # Kafka
sudo systemctl stop datastore-pod kafka-pod
```

To make a pod start at boot, run `sudo systemctl enable datastore-pod` (or `kafka-pod`) after a drop-in adds a `[Install]` section with
`WantedBy=multi-user.target`. To reach a service from the network on purpose, copy the unit from `/usr/share/containers/systemd/` to
`/etc/containers/systemd/`, change its `PublishPort=127.0.0.1:...` lines (and open the firewall port yourself), and run
`sudo systemctl daemon-reload`. Data lives in Podman volumes on the server; they are not backed up by this image.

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

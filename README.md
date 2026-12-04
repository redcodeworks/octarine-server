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

This image adds nothing on top of the base yet. It is the place where the server's own packages and configuration will go, built and
signed by the same pipeline as the author's desktop image.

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

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/logo/octarine-logo-dark-512.png"><source media="(prefers-color-scheme: light)" srcset="assets/logo/octarine-logo-light-512.png"><img src="assets/logo/octarine-logo-neutral-512.png" alt="octarineSvr logo" width="560"></picture></p>

# octarineSvr

A personal home server image: a [bootc](https://github.com/bootc-dev/bootc) image built on Universal Blue's
[uCore](https://github.com/ublue-os/ucore) HCI (Fedora CoreOS), signed and rebuilt daily. It makes one home server reproducible
and is shared in case parts of it are useful to you. It is one person's configuration with no promises: read what it changes before you
run it.

It is the image for the author's open-source lakehouse stack. One image you can deploy on one machine or on several: every lakehouse
service (PostgreSQL, Valkey, SeaweedFS, Kafka, Trino, Spark, Hadoop, Airflow, Superset and more) is a Podman service that is **off by
default**, and a small file, `/etc/octarine-server/stack.env`, decides which services run on which host and where each one finds the
others. A service is downloaded only when you first start it.

## Build status

| Image | main | testing |
|---:|---:|---:|
| octarine-server | [![main](https://github.com/redcodeworks/octarine-server/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/redcodeworks/octarine-server/actions/workflows/build.yml?query=branch%3Amain) | [![testing](https://github.com/redcodeworks/octarine-server/actions/workflows/build.yml/badge.svg?branch=testing)](https://github.com/redcodeworks/octarine-server/actions/workflows/build.yml?query=branch%3Atesting) |

## Requirements

- A machine that runs Fedora CoreOS or uCore (or any other bootc based system that can rebase to an OCI image), with UEFI boot.
- An internet connection for the install and for updates.

## What it runs

The image enables and starts nothing. The host basics come from the uCore HCI base: Cockpit (the web console and its modules), libvirt
and QEMU, Podman, Tailscale and automatic update staging. Tailscale is installed but disabled; enable it with
`sudo systemctl enable --now tailscaled` and `sudo tailscale up`.

Every port below is published on `BIND_ADDRESS` (default `127.0.0.1`: this host only). "Units" are what `ujust start <service>` starts,
in this order; the init units run once per start, are idempotent, and create roles, buckets, schemas and users.

| Service | What it is | Port | Secrets it needs | Units |
|---|---|---|---|---|
| `postgresql` | Relational database | 5432 | `postgresql-password` | `postgresql` |
| `valkey` | In-memory key-value store | 6379 | `valkey-password` | `valkey` |
| `seaweedfs` | S3-compatible object store | 8333 (S3), 9333, 8889 | `seaweedfs-s3-config` (holds the S3 key pair) | `seaweedfs`, `init-s3-bucket` |
| `pgadmin` | Web client for PostgreSQL | 9876 | `pgadmin-password` | `pgadmin` |
| `kafka` | Streaming (single-node KRaft broker) | 9092 | none | `kafka` |
| `lakekeeper` | Iceberg REST catalog | 8181 | `postgresql-password`, `lakekeeper-db-password`, `lakekeeper-encryption-key`, `s3-access-key`, `s3-secret-key` | `lakekeeper`, `init-postgres-lakekeeper`, `init-lakekeeper-migrate`, `init-lakekeeper` |
| `trino` | SQL engine over Iceberg and PostgreSQL | 8080 | `postgresql-password`, `s3-access-key`, `s3-secret-key` | `init-trino-conf`, `trino` |
| `airflow` | Workflow orchestration | 8085 | `postgresql-password`, `airflow-db-password`, `airflow-fernet-key`, `airflow-secret-key`, `airflow-jwt-secret`, `airflow-admin-password`, `s3-access-key`, `s3-secret-key` | `init-postgres-airflow`, `init-airflow`, `airflow-apiserver`, `airflow-scheduler`, `airflow-dag-processor` |
| `connect` | Kafka Connect with Debezium and the Iceberg sink | 8083 | `s3-access-key`, `s3-secret-key` | `connect` |
| `superset` | Dashboards | 8088 | `postgresql-password`, `superset-db-password`, `superset-secret-key`, `superset-admin-password`, `valkey-password` | `init-postgres-superset`, `init-superset`, `superset` |
| `dbt` | dbt build against your project (batch job, see below) | none | none | `dbt` |
| `spark` | Spark standalone (master, worker) | 7077, 8082, 8084 | none | `spark-master`, `spark-worker` |
| `hadoop` | HDFS (namenode, datanode; no YARN) | 8020, 9870, 9864 | none | `hadoop-namenode`, `hadoop-datanode` |
| `traefik` | Reverse proxy | 80, 443 | none | `traefik` |
| `gluetun` | VPN client | none | none (settings file, see below) | `gluetun` |

Groups: `datastore` (postgresql, valkey, seaweedfs, pgadmin), `kafka`, `lakehouse` (lakekeeper, trino, airflow, connect, superset),
`batch` (dbt), `spark-hadoop` and `proxy` (traefik, gluetun).

### A desktop, when you need one

Xfce (with the LightDM login screen) is installed but **off**: the machine boots headless exactly as without it. It is for a local graphical
session when you need one at the console; the normal way to administer the server stays Cockpit and the web UIs of the services.
`ujust desktop on` makes the next boot graphical (`ujust desktop off` undoes it, `ujust desktop status` shows where it stands);
`sudo systemctl isolate graphical.target` starts it right away.

## Use the services

Create the passwords once (random values, never shown; secrets that exist are left alone; this asks for sudo once):

```
ujust secrets                 # for the services listed in SERVICES, or for all of them when SERVICES is empty
ujust secrets --list trino    # which secrets a service needs and which exist, no values
```

Then start and stop services, a group or this host's own list:

```
ujust start postgresql seaweedfs      # services, in the order given
ujust start lakehouse                 # a group
ujust status
ujust stop lakehouse
ujust list                            # services, groups and this host's SERVICES
```

Start order for a whole stack on one host: `ujust start datastore kafka lakehouse` (each unit waits until its service is healthy; the
init units wait up to three minutes for the service they use). The init of the catalog and the query engine registers the warehouse
`lakehouse` and the namespaces `default`, `bronze`, `silver`, `gold` and `bi`. Airflow runs your own code from
`/var/lib/lakehouse/{dags,pipelines,jobs,dbt}` (empty directories, mounted read-only). Airflow, Kafka Connect and Superset run from
images this repository builds and signs (`ghcr.io/redcodeworks/octarine-server-airflow`, `-connect`, `-superset`). Spark, Hadoop and
the other containers are pulled from their projects when first started; the image itself contains no Spark, Hadoop or Java.

Nothing starts at boot. To start this host's services at every boot, `ujust enable` (and `ujust disable` to undo it). To log in:
pgAdmin uses `admin@example.com` with `pgadmin-password`, Airflow and Superset use the user `admin` with their admin-password secret;
read a value with `sudo podman secret inspect --showsecret <name> --format '{{.SecretData}}'`. pgAdmin starts with no server defined:
add host `pgsql`, port 5432, user `postgres` and the `postgresql-password`.

### dbt

dbt is a batch job, not a service. Put your dbt project and its `profiles.yml` in `/var/lib/lakehouse/dbt` (nothing is shipped); Trino
is found through `TRINO_HOST` and `TRINO_PORT`. `ujust dbt run` runs `dbt build` once and shows the result. `ujust dbt schedule on`
runs it on `DBT_SCHEDULE` from `stack.env` (default `hourly`; any systemd calendar value), `ujust dbt schedule off` stops that, and
`ujust dbt schedule status` shows the timer and the last result. Nothing is scheduled by default.

## One image, several hosts

Several servers can run this same image and differ only in which services they start. One optional file per host,
`/etc/octarine-server/stack.env`, says which services this host runs (`SERVICES`), where the services it depends on live, and which
address its ports bind to. Without the file, everything is local. Plain steps:

1. On each host, copy `/usr/share/octarine-server/stack.env.example` to `/etc/octarine-server/stack.env` and uncomment the layout you
   want (all in one, a dedicated PostgreSQL host, a dedicated Superset host); every possible setting is listed with its default in
   `/usr/share/octarine-server/stack.defaults`.
2. On a host that serves others, set `BIND_ADDRESS` to its tailnet or LAN IP (Tailscale is in the image). Nothing is opened in the
   firewall for you: allow only the ports of the services you serve, for example
   `sudo firewall-cmd --permanent --add-port=5432/tcp && sudo firewall-cmd --reload`.
3. On a host that uses a service elsewhere, set the matching variable (`POSTGRES_HOST`, `VALKEY_HOST`, `S3_ENDPOINT`,
   `KAFKA_BOOTSTRAP`, `LAKEKEEPER_URL`, `TRINO_HOST`, `SPARK_MASTER_URL`, ...) to that host's name or IP.
4. Services on different hosts share some secrets (the PostgreSQL password, the S3 key pair, the Valkey password). Create them on one
   host with `ujust secrets`, read a value there and pipe it into the other host, never as a command-line argument:
   `sudo podman secret inspect --showsecret postgresql-password --format '{{.SecretData}}' | ssh other-host ujust secrets --import postgresql-password`.
5. Run `ujust start` (it starts exactly the `SERVICES` of that host); only the images of those services are downloaded. Services that
   create their own role in PostgreSQL (Lakekeeper, Airflow, Superset) need the `postgresql-password` on their own host, because their
   init unit creates the role in the PostgreSQL that `POSTGRES_HOST` points to.

Memory limits are optional: set `MEMORY_MAX_<SERVICE>` (for example `MEMORY_MAX_TRINO=6G`) in `stack.env`; the default is no limit. The
heavy services have one: Kafka, Trino, the Spark master and worker, Superset and the three Airflow processes.

## Security and TLS

What the image ships: every service is off, every port is bound to `127.0.0.1` unless you set `BIND_ADDRESS`, no secret is shipped, and
no certificate or TLS setting is configured. Between services the protocols are plain (PostgreSQL, Kafka, S3 over http). The rest of
this section is advice, not configuration:

- **Hosts of one lakehouse talk over Tailscale.** WireGuard already encrypts and authenticates host-to-host traffic, so there is no
  per-service TLS. Set `BIND_ADDRESS` to the host's tailnet IP (`tailscale ip -4`) and keep the LAN closed. The base image installs
  firewalld; its default zone and open services were not checked here, so look with `sudo firewall-cmd --list-all`.
- **Limit who reaches what with Tailscale ACLs.** For example, only the Superset host may reach PostgreSQL on 5432 (tag the machines
  in the admin console, then in the policy file):

  ```
  {
    "tagOwners": {"tag:superset": ["autogroup:admin"], "tag:postgres": ["autogroup:admin"]},
    "acls": [
      {"action": "accept", "src": ["tag:superset"], "dst": ["tag:postgres:5432"]}
    ]
  }
  ```

- **Browser UIs (Superset, Airflow, Trino, pgAdmin) go behind Traefik with a certificate** from `sudo tailscale cert`, or from ACME
  if the host is public. The image ships neither a certificate nor an ACME setting: you provide them in `/etc/traefik/dynamic`. An
  example of one TLS router (not shipped; put the files in place with `tailscale cert --cert-file ... --key-file ... <name>.<tailnet>.ts.net`):

  ```yaml
  # /etc/traefik/dynamic/superset.yml  (example)
  tls:
    certificates:
      - certFile: /etc/traefik/dynamic/certs/host.crt
        keyFile: /etc/traefik/dynamic/certs/host.key
  http:
    routers:
      superset:
        rule: Host(`host.example.ts.net`)
        entryPoints: [websecure]
        service: superset
        tls: {}
    services:
      superset:
        loadBalancer:
          servers:
            - url: http://superset:8088
  ```

- **Revisit per-service TLS** (PostgreSQL `sslmode`, Kafka SSL, S3 over https) as soon as any host communicates outside the tailnet.

## Traefik and Gluetun

Both ship off and bound to `BIND_ADDRESS`.

- Traefik reads its routers, services and certificates from files in `/etc/traefik/dynamic` (an empty directory, yours to fill). The
  dashboard, the API, certificate automation and the container provider are not configured.
- Gluetun reads its settings from `/etc/gluetun/gluetun.env` (a root-only directory, you create the file with mode 600). Set at least
  `VPN_SERVICE_PROVIDER`, `VPN_TYPE` (`wireguard` or `openvpn`), the credentials (`WIREGUARD_PRIVATE_KEY`, or `OPENVPN_USER` and
  `OPENVPN_PASSWORD`) and `SERVER_COUNTRIES`; the variables for your provider are in the Gluetun wiki. Route another container through
  it with `Network=gluetun.container` in that container's Quadlet.

## Install

The starting point is Fedora CoreOS: install it with a small Ignition file, then rebase it onto this image. Needs a Fedora CoreOS machine
or VM (UEFI or BIOS) with a network connection. Other install routes (disk images such as qcow2, PXE) are not documented yet.

**1. Install Fedora CoreOS.** Copy [`examples/install.bu`](examples/install.bu), put your own SSH public key in it, turn it into an
Ignition file and install from the Fedora CoreOS live ISO:

```
butane --pretty --strict install.bu > install.ign     # or run the quay.io/coreos/butane:release container
sudo coreos-installer install /dev/<disk> --ignition-file install.ign
```

If you would rather have the two rebases of step 2 happen by themselves on the first boot, start from
[`examples/autorebase.bu`](examples/autorebase.bu) instead and skip step 2. (A PXE install with the same Ignition file also works in
principle; that is not covered here.)

**2. Rebase onto octarineSvr.** Boot into Fedora CoreOS, log in as `core`, and rebase in two steps, rebooting after each. The first step
does not check the image signature (the image that carries the signature policy is not there yet); the second one does:

```
sudo rpm-ostree rebase ostree-unverified-registry:ghcr.io/redcodeworks/octarine-server:latest
sudo systemctl reboot
sudo rpm-ostree rebase ostree-image-signed:docker://ghcr.io/redcodeworks/octarine-server:latest
sudo systemctl reboot
```

The `latest` tag is the tested image from the `main` branch; `testing` follows the `testing` branch.

**3. Check it.** `rpm-ostree status` shows the image, and `cat /etc/os-release` names octarineSvr. To verify the signature yourself, with
the public key [`cosign.pub`](cosign.pub) from this repository:

```
cosign verify --key cosign.pub ghcr.io/redcodeworks/octarine-server:latest
```

**4. First steps on the node.**

- `ujust list` shows the services. Copy `/usr/share/octarine-server/stack.env.example` to `/etc/octarine-server/stack.env` and choose
  what this node runs (see "One image, several hosts" above); without the file, everything is local.
- `ujust secrets`, then `ujust start <service>` (for example `ujust start datastore`).
- Cockpit and the web UIs of the services are the normal way to look after the node.
- Tailscale for reaching the node and linking nodes: `sudo systemctl enable --now tailscaled`, then `sudo tailscale up`.
- A local desktop, if you want one: `ujust desktop on`.

**Updates and rollback.** The image is rebuilt daily and updates are staged automatically; they apply at the next reboot. To check now,
run `sudo rpm-ostree upgrade`, then reboot. `sudo rpm-ostree rollback` (and a reboot) returns to the previous image.

## Contributing

This is a personal image; see `AGENTS.md`. Fork it rather than sending changes here.

## License

Apache-2.0, see `LICENSE`.

## Credits

The logo is a recolored version of the Fedora Silverblue logo; Fedora and the Fedora logo are trademarks of Red Hat, Inc.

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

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
Lakekeeper (Iceberg catalog), Trino (SQL engine), Spark, Hadoop (HDFS), Airflow, Kafka Connect, Superset and pgAdmin, with Traefik and Gluetun in front, all as Podman services. **Every service is opt-in and off**: the image enables and starts
nothing. Each service is its own container, so a host runs exactly the ones you choose. By default every port is bound to `127.0.0.1`
only, so nothing is reachable from the network until you decide so.

The host basics come from the uCore HCI base: Cockpit (the web console and its modules), libvirt and QEMU, Podman, Tailscale and
automatic update staging. Tailscale is installed but disabled; enable it with `sudo systemctl enable --now tailscaled` and
`sudo tailscale up`.

| Service (unit name) | Port |
|---|---|
| PostgreSQL (`postgresql`) | 5432 |
| Valkey (`valkey`) | 6379 |
| SeaweedFS (`seaweedfs`): S3 / master / filer | 8333 / 9333 / 8889 |
| Kafka (`kafka`) | 9092 |
| Lakekeeper (`lakekeeper`), Iceberg REST catalog | 8181 |
| Trino (`trino`) | 8080 |
| Spark master / worker (`spark-master`, `spark-worker`): RPC, web UIs | 7077; 8082, 8084 |
| HDFS namenode / datanode (`hadoop-namenode`, `hadoop-datanode`): RPC, web UIs | 8020; 9870, 9864 |
| Airflow (`airflow-apiserver`, `airflow-scheduler`, `airflow-dag-processor`) | 8085 |
| Kafka Connect (`connect`) | 8083 |
| Superset (`superset`) | 8088 |
| pgAdmin (`pgadmin`) | 9876 |
| Traefik (`traefik`) | 80, 443 |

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

Then start and stop services with systemd, one unit per service (the SeaweedFS keys are read back with
`sudo podman secret inspect --showsecret seaweedfs-s3-config`):

```
sudo systemctl start postgresql valkey seaweedfs kafka pgadmin
sudo systemctl stop pgadmin kafka seaweedfs valkey postgresql
```

The catalog and the query engine need small one-time init steps, which are units too (`Type=oneshot`, idempotent). Start in this order
(each start waits until the service is healthy; the init units also wait for their dependency):

```
sudo systemctl start postgresql seaweedfs init-s3-bucket   # storage and the buckets warehouse and exchange
sudo systemctl start lakekeeper init-lakekeeper            # runs init-postgres-lakekeeper and init-lakekeeper-migrate first
sudo systemctl start trino                                 # runs init-trino-conf first (writes Trino's catalogs)
```

`init-lakekeeper` registers the warehouse `lakehouse` and the namespaces `default`, `bronze`, `silver`, `gold` and `bi`.
Airflow, Kafka Connect and Superset run from three images that this repository builds and signs
(`ghcr.io/redcodeworks/octarine-server-airflow`, `-connect`, `-superset`; tag `latest`). Airflow runs your own code from
`/var/lib/lakehouse/{dags,pipelines,jobs,dbt}` (empty directories, mounted read-only). Start Airflow with
`sudo systemctl start airflow-apiserver airflow-scheduler airflow-dag-processor`, Connect with `sudo systemctl start connect`, Superset
with `sudo systemctl start superset`; each first runs its init unit (`init-postgres-airflow` and `init-airflow`,
`init-postgres-superset` and `init-superset`), which creates the PostgreSQL role, migrates the schema and creates the `admin` user with
the password from its secret (`airflow-admin-password`, `superset-admin-password`). The Superset init also registers the Trino
connections `Iceberg Lakehouse` and `PostgreSQL`.

Spark (standalone master and worker, Spark 4 on Java 21) and HDFS (namenode and datanode, no YARN) are plain containers:
`sudo systemctl start spark-master spark-worker` and `sudo systemctl start hadoop-namenode hadoop-datanode`. The image contains no Spark, Hadoop or
Java; a container image is downloaded only when its service is started for the first time. HDFS data is best read from containers on
the `lakehouse` network (the datanode announces its container name).

`sudo systemctl restart init-trino-conf` rewrites Trino's configuration after a secret changed. The Lakekeeper init needs the
PostgreSQL admin password (`postgresql-password`) on the host that runs Lakekeeper, because it creates Lakekeeper's role and database.

To make a service start at boot, `sudo systemctl enable` it after a drop-in adds a `[Install]` section with
`WantedBy=multi-user.target`. Data lives in Podman volumes on the server; they are not backed up by this image.

pgAdmin starts without any server defined. Log in as `admin@example.com` with the `pgadmin-password` secret and add a server: host
`pgsql`, port 5432, user `postgres`, password from the `postgresql-password` secret.

### One image, several hosts

Several servers can run this same image and differ only in which services they start. One optional file per host,
`/etc/octarine-server/stack.env`, says where the services this host depends on live and which address the ports bind to. Without the
file, everything is local. Plain steps:

1. On each host, copy `/usr/share/octarine-server/stack.env.example` to `/etc/octarine-server/stack.env` and uncomment the layout you
   want (all in one, a dedicated PostgreSQL host, a dedicated Superset host); every possible setting is listed with its default in
   `/usr/share/octarine-server/stack.defaults`.
2. On a host that serves others, set `BIND_ADDRESS` to its tailnet or LAN IP (Tailscale is in the image). Nothing is opened in the
   firewall for you: allow only the ports of the services you serve, for example
   `sudo firewall-cmd --permanent --add-port=5432/tcp && sudo firewall-cmd --reload`.
3. On a host that uses a service elsewhere, set the matching variable (`POSTGRES_HOST`, `VALKEY_HOST`, `S3_ENDPOINT`,
   `KAFKA_BOOTSTRAP`, `LAKEKEEPER_URL`, `TRINO_HOST`, ...) to that host's name or IP.
4. Services on different hosts share some passwords (for example the PostgreSQL one): create the same secret value on each host that
   needs it.
5. Start only what the host runs: `sudo systemctl start <unit>`; only the container images of those services are pulled.

Memory limits are optional: set `MEMORY_MAX_<SERVICE>` (for example `MEMORY_MAX_TRINO=6G`) in `stack.env`; the default is no limit. The
heavy services have one: Kafka, Trino, the Spark master and worker, Superset and the three Airflow processes.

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

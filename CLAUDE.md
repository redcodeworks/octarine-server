# CLAUDE.md

Project guidance for Claude Code. This file is the project's memory: keep durable rules and decisions here, not in the global
`~/.claude` memory. It is public, so never put secrets, hostnames or personal data in it.

## What this is

A personal, publicly shared bootc image for a home server: `ghcr.io/redcodeworks/octarine-server`, built on Universal Blue's uCore HCI
(`ghcr.io/ublue-os/ucore-hci`, Fedora CoreOS; the tag is `stable`, `testing` also exists; Fedora 45 at the start). It started from the
author's desktop image octarine-os (the pipeline model, the signing, the build-script layout) with variants and
octarine-bins left out; those arrive only on a real need, as small pull requests. The server roles (which services run on the box) are
the oss-lakehouse stack of the owner (see the Quadlet bullets under Layout); do not invent other services. Standing rule (Kevin, 2026-12-04): every service is OPT-IN and OFF: no `[Install]` section, no preset, no enabled symlink, no timer; the owner starts services with `ujust`/`systemctl` and enables them by hand. `smoke.sh` fails if one of our units would start on boot. `README.md` is the user-facing description.

## README policy

The README is user-facing, for people who just need the concise what, why and basic how to use it. It carries no technical implementation
details (those go here). Sections: Build status, Requirements, Highlights, Install, Contributing, License, Credits, About this repo (the
disclaimer, last; its `### Fork it` heading is linked from `AGENTS.md`). American English throughout. Checked by hand; no test reads the README.

## Branches and flow (GitLab Flow, like octarine-os)

- Work happens on a feature branch (`feat/`, `fix/`), pushed at once; one pull request per item into `testing`. Required checks on a PR into
  `testing`: `test`, `secrets`. A merge into `testing` builds and publishes `:testing`.
- ONE promotion pull request from `testing` into `main` stays open (amended, never a second one). Required checks on it: `test`, `secrets`,
  `Build and push image` (the result of the build of the testing tip) and `require-testing-branch`. The owner merges it; the push to `main`
  builds again and publishes `:latest` (see "Differences from octarine-os").
- Agents commit by explicit paths (never `git add -A`), no Co-Authored-By trailer, and never merge into `main`. `main` is only for the initial
  commit and promotions.

## Layout

- `Containerfile`: `FROM ${BASE_IMAGE}:${BASE_TAG}[@BASE_PIN]` and one build step, `build_files/build.sh`, then `bootc container lint` (not
  fatal-warnings yet; tighten once the first build is known green). The ARGs sit before the first FROM and have no defaults: `just build`
  and CI pass them from `config/image.env`.
- `config/image.env`: image name, base image and tag defaults, label values. The repository variables `BASE_IMAGE` and `BASE_TAG` override the
  two base values in CI (changing a variable starts no build: dispatch the build by hand). `config/chunkah.env`: the chunkah pin (digest;
  `chunkah-ref.sh` verifies its keyless cosign signature before use).
- `build_files/`: `build.sh` is the orchestrator (Bluefin shape: numbered scripts, one concern each, log groups, an error trap).
  `00-image-info` logs the base, `01-signature-policy` adds our sigstore rule to `/etc/containers/policy.json` (uCore's own rules stay; we use
  `jq`, which uCore's own cleanup also relies on) and installs the key and the registries.d file, `02-system-files` guards against secrets
  and copies `system_files/`, `04-packages` installs `packages/packages.txt` (one dnf transaction, empty today), `21-image-identity` writes
  `IMAGE_ID=octarine-server`, `IMAGE_VERSION` and `PRETTY_NAME="octarineSvr (<version>)"` (the boot menu title), `final-cleanup` empties
  `/boot`, `/run`, `/tmp` and `/var` (except the build cache) like uCore's `cleanup.sh`. There is no initramfs step (nothing here changes it;
  add `19-initramfs.sh` if a package ever does) and no `/var` tmpfiles generator (add octarine-os's `final-cleanup.sh` logic when a package
  ships files under `/var`).
- `packages/packages.txt`, `system_files/`: the place for a server role. A role is one PR: its packages in the list, its configuration under
  `system_files/` (a file that needs a mode, for example a sudoers.d file, gets a `chmod` in a build script: git keeps only the executable bit).
- Datastore Quadlets (Kevin, 2026-12-04): `system_files/usr/share/containers/systemd/` holds system (root) Quadlets for PostgreSQL,
  Valkey, SeaweedFS and Kafka (one container each, NO pods), their four volumes and the `lakehouse` network (not Kafka Connect,
  Lakekeeper, Trino, Airflow or Superset). Adapted from the rootless bundle `datastore-images` (octarine-images, same author), using
  its rendered, digest-pinned `Image=` lines (exact tag and digest, no `AutoUpdate=`: changing an image means editing the unit in a PR;
  PostgreSQL's major version is never bumped by an image update). OFF: no `[Install]` sections, nothing enabled; generated units are
  `postgresql`, `valkey`, `seaweedfs`, `kafka` `.service`, `lakehouse-network.service` and `<volume>-volume.service`. Every `PublishPort` is `${BIND_ADDRESS}` (default `127.0.0.1`). Secrets are never
  shipped: `postgresql-password` (PostgreSQL), `valkey-password` (Valkey), `seaweedfs-s3-config` (SeaweedFS, an S3 identities JSON
  mounted as a file); Kafka needs none (plaintext, loopback). The README gives the root commands to create them. Widening to the LAN
  is `BIND_ADDRESS` in `stack.env`. `smoke.sh` checks the files exist,
  no `[Install]` section, and that `podman-system-generator --dryrun` (with `QUADLET_UNIT_DIRS` on a copy of our files, without the base's cockpit-ws) accepts everything, makes each unit in the `units=` list (extend it with every service that ships), and that no generated unit is enabled by a preset or a `.wants` symlink.
- Per-host config (Kevin, 2026-12-04, several hosts run this image and start different services): ONE optional file
  `/etc/octarine-server/stack.env` (systemd EnvironmentFile format, bash-sourceable, no secrets). Shipped read-only:
  `/usr/share/octarine-server/stack.defaults` (every variable with its all-local default: `SERVICES`, `BIND_ADDRESS`, the endpoints
  `POSTGRES_HOST/PORT`, `VALKEY_HOST/PORT`, `S3_ENDPOINT`, `SEAWEEDFS_MASTER/FILER`, `KAFKA_BOOTSTRAP`, `KAFKA_ADVERTISED_HOST`,
  `LAKEKEEPER_URL`, `TRINO_HOST/PORT`, `SPARK_MASTER_URL`, `HDFS_NAMENODE`, `AIRFLOW_API_URL`) and `stack.env.example` (three commented
  layouts). Mechanism: every unit that uses a variable has, in `[Service]`, `EnvironmentFile=/usr/share/octarine-server/stack.defaults`
  then `EnvironmentFile=-/etc/octarine-server/stack.env` (systemd has no `${VAR:-default}`, so the defaults are a file; the later file
  wins). Quadlet passes `${VAR}` through untouched in `PublishPort=`, `Environment=` and `Exec=`, and systemd expands it in `ExecStart`
  (verified with `quadlet -dryrun`). Containers get endpoints with `Environment=NAME=${NAME}`. Consequences kept on purpose: NO pods
  (a pod `Wants=` every member, so starting one service pulled in all of them and published all their ports; a container per service
  with `NetworkAlias=` on the `lakehouse` network lets a host run any subset); NO `Requires=`/`Wants=` between different services
  (a dependency may be remote), only `After=` (soft order) and a bounded wait in the init scripts; `Requires=` only between a service
  and its own init units. The start order of a whole stack lives in the ujust recipes. `tests/stack-env.sh` checks that every
  variable used in a unit has a default and that each such unit reads both files.
- pgAdmin (Kevin, 2026-12-04): `pgadmin.container` (own container on the `lakehouse` network), image pinned by tag and
  digest, host port 9876, login `admin@example.com` (env, change by a copy in `/etc/containers/systemd/`), password from the secret
  `pgadmin-password`; no `servers.json` is shipped (credentials never in a file; the README says how to add the server by hand).
- Lakekeeper and Trino (Kevin, 2026-12-04; from the author's lakehouse `podman/quadlets`, private repo, scrubbed): `lakekeeper.container`
  (8181) and `trino.container` (8080), no pods, volumes `trino-data` and `trino-conf`. The author's init scripts became `Type=oneshot`
  Quadlets that run a small POSIX shell script from `system_files/usr/libexec/octarine-server/` (mounted read-only at `/scripts`), in the
  image of the service they talk to (postgres, seaweedfs, trino for `curl`): `init-postgres-lakekeeper` (role and database of Lakekeeper; one
  generic `init-postgres.sh` driven by `ROLE`, `DB`, `ROLE_PASSWORD`, one unit per role; it needs the postgres admin password on the host
  that runs the service, a deliberate trade so a dedicated postgres host needs no other service's password), `init-s3-bucket` (`weed shell`,
  runs where SeaweedFS runs), `init-lakekeeper-migrate`, `init-lakekeeper` (bootstrap, warehouse `lakehouse` on `S3_ENDPOINT`, namespaces),
  `init-trino-conf` (writes catalogs `iceberg`, `postgresql` into the `trino-conf` volume: Trino cannot read secrets from the environment).
  Each init unit runs where the service it initializes runs and reaches its dependencies through the stack.env variables; scripts wait
  up to three minutes for a dependency. `Requires=` only between a service and its own init units; cross-service order is `After=` plus the
  start order in the docs/recipes. Long-running services use `Notify=healthy` (postgresql, seaweedfs, lakekeeper, trino) so "started" means
  healthy. Secrets: `postgresql-password`, `lakekeeper-db-password`, `lakekeeper-encryption-key`, `s3-access-key`, `s3-secret-key` (the pair
  inside `seaweedfs-s3-config` must be the same one). Dropped from the author's scripts: AWS/Azure backends, extra demo catalogs,
  `update-warehouse-credentials` (rerun by hand if the S3 keys rotate). Tests: `tests/init-scripts.sh`. Lakekeeper (`v0.13.1`) and Trino (`483`) are
  pinned by tag and digest (manifest digests checked 2026-12-04). S3 buckets: `init-s3-bucket.sh` lists, then creates, with ONE `weed shell`
  command per invocation (stdin, no terminal; only the last command decides the exit status; `s3.bucket.create` fails when the bucket
  exists, so it is never run blindly; the list output is matched loosely because its format is not an interface). Buckets are created
  without `-owner`, so they are admin-only: the identity in `seaweedfs-s3-config` (created by `ujust secrets`) has the `Admin` action
  and is the one `s3-access-key`/`s3-secret-key` carry for every service (lakekeeper, trino, airflow, connect). SELinux: the init
  units bind `/usr/libexec/octarine-server` and the Superset config from `/usr/share` read-only WITHOUT `:z`/`:Z` (no relabeling of `/usr`
  or `/etc` paths; a read-only bind of `bin_t` files is readable from `container_t`). That was derived from policy (sesearch on a Fedora
  desktop), NOT from a real start on Fedora CoreOS: after the first start run `sudo ausearch -m avc -ts recent`. Host data directories
  under `/var/lib` do use `:z`.
- Airflow, Kafka Connect, Superset (Kevin, 2026-12-04; from the author's private lakehouse repo, scrubbed): containers `airflow-apiserver`
  (alias `airflow`, 8085), `airflow-scheduler` (LocalExecutor), `airflow-dag-processor`, `connect` (Debezium plus the Iceberg sink, 8083),
  `superset` (8088); volumes `airflow-logs`, `superset-home`. Custom images: built by `.github/workflows/build-images.yml` from
  `images/{airflow,connect,superset}/` (Containerfiles derived from the author's; the airflow image has no project code: DAGs, pipelines,
  jobs and dbt models are the owner's, mounted from `/var/lib/lakehouse/*`, created empty by tmpfiles), pushed as
  `ghcr.io/redcodeworks/octarine-server-<name>`. Tag scheme: `testing-<sha7>`/`latest-<sha7>` immutable (pushed by the build job),
  moving `testing` (testing branch) and `latest` (main) moved by the sign job (environment `signing`, same key, `sign-images` action) only
  after signing; the units use `:latest` (floating on purpose: our own images). The workflow runs when `images/**` changes or by hand,
  not daily (the four upstream bases are pinned by tag and digest in the `FROM` lines, checked 2026-12-04). Packages must be made public once in
  GitHub (package settings, not possible from the workflow). `01-signature-policy.sh` adds a sigstore rule for each of these names
  (`SERVICE_IMAGE_SUFFIXES`, default `airflow connect superset`). The author's `ExecStartPre` migrations and `docker-init.sh || true` became
  `init-airflow` and `init-superset` oneshots (scripts `init-airflow.sh`, `init-superset.sh`; superset also registers the Trino
  connections `Iceberg Lakehouse` and `PostgreSQL`) behind `init-postgres-airflow` and `init-postgres-superset` (same generic
  `init-postgres.sh`). The database URL of Airflow is assembled inside the container from `AIRFLOW_DB_PASSWORD` and `POSTGRES_HOST/PORT`
  (so no derived `airflow-db-url` secret, and a remote PostgreSQL works): in `Exec=` a variable that the CONTAINER shell must expand is
  written `$${VAR}` (systemd collapses `$$`), a `${VAR}` is expanded by systemd from the stack files. The author's `app-pg-url` (the
  owner's application database) is not shipped; add a drop-in with the secret if your DAGs need it. Superset reads `/usr/share/octarine-server/superset/superset_config.py`
  (environment and secrets only). Secrets: `airflow-db-password`, `airflow-fernet-key` (base64 of 32 bytes), `airflow-secret-key`,
  `airflow-jwt-secret`, `airflow-admin-password`, `s3-access-key`/`s3-secret-key` (scheduler, connect), `superset-db-password`,
  `superset-secret-key`, `superset-admin-password`, `valkey-password`.
- TLS and Tailscale position (Kevin, 2026-12-04): NO per-service TLS shipped. Hosts of one lakehouse talk over Tailscale (WireGuard
  encrypts and authenticates host to host); `BIND_ADDRESS` is the host's tailnet IP; Tailscale ACLs limit which host reaches which port;
  browser UIs sit behind Traefik, whose certificate comes from `tailscale cert` (or ACME on a public host) and is supplied by the owner
  in `/etc/traefik/dynamic`. Shipped: the defaults (off, loopback, plain protocols, no certificate, no ACME), and Traefik on the
  `lakehouse` network (so a router can use `http://<alias>:<port>` for services on the same host; a service on another host is
  reached by its tailnet name and published port). Advice only, in the README: the ACL snippet, the TLS router example, the
  firewalld pointer. firewalld IS installed by the base (`install-ucore-minimal.sh` lists it); its default zone and services were NOT
  verified, so the README says to run `sudo firewall-cmd --list-all`. Revisit per-service TLS (PostgreSQL `sslmode`, Kafka SSL, S3 over
  https) when any host communicates outside the tailnet. Not added on purpose: storage-durability notes and Ignition/PXE docs (not asked).
- Install route 1, from Fedora CoreOS (Kevin, 2026-12-04; README "Install", `examples/install.bu`, `examples/autorebase.bu`). Facts and
  open points. (1) Method: install FCOS with an Ignition file made from a Butane file, then `rpm-ostree rebase` in two steps with a reboot
  after each: `ostree-unverified-registry:` first (the signature policy for this registry path comes WITH the image, so step 1 cannot
  enforce it), then `ostree-image-signed:docker://` (enforced with the signature policy this image installs, see `01-signature-policy.sh`).
  This mirrors uCore's documented rebase path (the docs live on projectucore.org, which I cannot read; what I verified is
  `ublue-os/ucore` `examples/ucore-autorebase.butane`, whose two oneshot units, marker files and `rpm-ostree rebase --bypass-driver`
  our `autorebase.bu` adapts). (2) Which tool manages an FCOS-based node is NOT confirmed: the image installs `bootc` (ucore's
  `install-ucore-minimal.sh` lists it, and the Containerfile runs `bootc container lint`) and the base is rpm-ostree based (our smoke
  test reads `/etc/rpm-ostreed.conf`), so both exist; the README uses `rpm-ostree` throughout, and `bootc switch
  --enforce-container-sigpolicy` is ucore's wording for bootc-managed hosts (the earlier README text), not verified on an FCOS node.
  (3) Updates: the base sets `AutomaticUpdatePolicy=stage` (smoke checks it); that the `rpm-ostreed-automatic.timer` is enabled was NOT
  verified, so the README says "staged automatically" (the base's documented behavior) and also gives `rpm-ostree upgrade`. (4)
  Secure Boot: ucore replaces the kernel with Universal Blue's akmods kernel and ships the akmods public key through the
  `ublue-os-ucore-addons` package ("provide ublue-akmods public_key for MOK enroll" in `install-ucore-minimal.sh`), so on Secure Boot hardware the key
  must be enrolled (`sudo mokutil --import /etc/pki/akmods/certs/akmods-ublue.der`, then confirm in the MOK manager at the next boot).
  The path and the need are UNVERIFIED for `ucore-hci` and not in the README. (5) Ignition runs only at the FIRST boot of FCOS, so the
  rebase never re-runs it; `/etc` survives the rebase and updates, hence `/etc/octarine-server/stack.env` is written by hand or by Ignition
  at install time (a commented example is in `install.bu`) and read after the rebase. (6) The Butane files are EXAMPLES, unverified on
  a real first boot until tested (version `1.6.0`, placeholders for the key, no password hash, no hostnames of ours); `tests/butane-examples.sh`
  parses them as YAML and checks the keys, the hub runs `butane --strict` over them. Other routes (qcow2 disk images, PXE) are not documented.
- Xfce (Kevin, 2026-12-04; this replaces the earlier "no desktop" rule): INSTALLED, OFF, like every service; Kevin does not care about image
  size. Fedora 45 ships Xfce 4.20 (X11; `xfce4-session-wayland-session` exists but is not used). Packages (`packages/packages.txt`, names
  checked against the Fedora 45 repository metadata with `dnf5 repoquery`, no group, weak dependencies off): `xfce4-session` (session
  manager), `xfwm4` (window manager), `xfce4-panel`, `xfdesktop` (desktop and wallpaper), `xfce4-settings` (settings daemon and
  manager), `xfce4-terminal`, `Thunar` (file manager), `xorg-x11-server-Xorg` (the X server; pulls the libinput driver and
  mesa-dri-drivers), `lightdm` and `lightdm-gtk` (display manager and its GTK greeter). No browser, office, or other extras. Size: a
  dry-run transaction into an EMPTY root (`dnf5 --installroot ... --assumeno`, offline from cached metadata) gives 388 packages, 256 MiB
  download, 860 MiB installed; that counts base packages the image already has, so the real delta is smaller (estimate 400 to
  500 MiB, not measured). PRESET FINDING: Fedora's `85-display-manager.preset` contains `enable lightdm.service` (and gdm, sddm, ...), so
  installing the lightdm RPM can enable it through its scriptlet; whether the CoreOS base carries that preset file was NOT verified, so
  `build_files/05-desktop-off.sh` (after `04-packages.sh`) runs `systemctl disable lightdm.service`, `systemctl set-default
  multi-user.target` and removes the `display-manager.service` alias, with a comment saying why. Smoke checks (on the real image): the
  session packages are installed, `systemctl get-default` is `multi-user.target`, `lightdm.service` is not enabled and
  `/etc/systemd/system/display-manager.service` does not exist, `ujust --list` has `desktop`; the existing generic check still fails
  on any unit of ours enabled by a preset or symlink. `ujust desktop on|off|status` is `cmd_desktop` in `stack.sh` (on and off are root
  verbs through the usual single sudo): `on` = `set-default graphical.target` plus `enable lightdm.service` (no `--now`: it prints the
  next step, reboot or `systemctl isolate graphical.target`), `off` = `set-default multi-user.target` plus `disable lightdm.service`
  (a running session is not stopped), no argument or `status` prints the default target and lightdm's enabled and active state.
  `tests/stack.sh` checks the calls against a fake `systemctl`; `tests/desktop-off.sh` checks the build step. Remote access is NOT
  shipped (not asked); possible later, unverified: `xrdp` for the Xfce X11 session, or `wayvnc` if the Wayland session were used.
- ujust control (Kevin, 2026-12-04): ucore-hci ships neither `just` nor `ujust`, so the image installs `just` from the Fedora repos
  (`packages/packages.txt`, the only package) and ships the smallest equivalent of Universal Blue's wrapper: `/usr/bin/ujust` runs
  `just --justfile /usr/share/octarine-server/justfile --working-directory /`. The justfile has thin recipes (`start stop restart status
  enable disable secrets list`, group `Stack`, one comment line each, `[positional-arguments]` with `*args`, `--help` prints the usage) that all
  call `/usr/libexec/octarine-server/stack.sh`, where the model lives: `units_of` (service -> units in start order, init units included),
  `services_of_group` (datastore, kafka, lakehouse, spark-hadoop, proxy), `secrets_of` (service -> secrets). With no name a verb acts on
  `SERVICES` (stack.defaults then stack.env); an empty `SERVICES` is an error for start/stop (`secrets` then covers every service).
  Root verbs re-exec through `sudo` once. A failed unit is reported with its retry command, the rest still run, the exit status is
  non-zero (SKILL ujust-recipes, section 4); no menus (every verb takes its names on the command line). `enable` writes one drop-in
  `/etc/systemd/system/multi-user.target.d/octarine-server.conf` with `Wants=` for the units (the Quadlet units have no `[Install]`;
  `disable` removes it), so nothing is enabled unless the owner asks. `secrets` creates only MISSING secrets with random values (24
  alphanumerics, the Fernet key url-safe base64 of 32 bytes, the S3 pair created together and `seaweedfs-s3-config` derived from it so
  they agree), values go through stdin of `podman secret create` and are never printed or on a command line; `--import NAME [--file F]
  [--replace]` takes a value from stdin or a file so one host's secret can be piped to another (an unknown name is refused);
  `--list` shows present/MISSING. `tests/stack.sh` runs the real script against a fake `systemctl` and `podman` (order, SERVICES,
  failure reporting, the drop-in, secrets once, no value in output or arguments, import). Smoke checks `ujust --list` on the image.
  The skill and this repo agree on conventions; the one deviation: the skill's octarine-os helper `menu.sh` is not shipped (no menus).
- Branding (Kevin, 2026-12-04): same logo as octarine-os for now (`assets/logo/octarine-logo-{dark,light,neutral}-512.png`, repo-only,
  not shipped in the image), same centered dark/light `<picture>` header in the README and the credit line (recolored Fedora
  Silverblue logo; Fedora trademarks of Red Hat, Inc.). Display name (Kevin, 2026-12-04): `octarineSvr` (README title, logo alt text, `PRETTY_NAME="octarineSvr (<version>)"`, gitleaks title). Identifiers stay `octarine-server`: the repository, the image and ghcr package names, `IMAGE_ID`, the `/etc|/usr/share|/usr/libexec/octarine-server` paths.
- dbt (Kevin, 2026-12-04): a batch job, not a service. `images/dbt/` (the author's dbt image, `python:3.11-slim` pinned by tag and digest,
  hash-locked requirements, no project inside; published as `octarine-server-dbt`, in the `build-images.yml` matrix and in
  `SERVICE_IMAGE_SUFFIXES`). `dbt.container` is `Type=oneshot` (no `[Install]`), image `:latest`, mounts the owner's project from
  `/var/lib/lakehouse/dbt` at `/dbt` read-write (`DBT_PROFILES_DIR=/dbt` from the image; the profile reads `DBT_HOST`/`DBT_PORT`, which the
  unit sets from `TRINO_HOST`/`TRINO_PORT`), runs `dbt-build.sh build` (waits up to three minutes for Trino to report `starting:false`,
  then `dbt build`, which also runs the tests), `After=trino.service` only, `TimeoutStartSec=1800`, `MEMORY_MAX_DBT`. `dbt.timer`
  (`usr/lib/systemd/system/`, no `[Install]`, default `OnCalendar=hourly`, `Persistent=true`, `RandomizedDelaySec=120`) is activated only
  by `ujust dbt schedule on`, which writes two drop-ins: `dbt.timer.d/schedule.conf` (resets and sets `OnCalendar` from `DBT_SCHEDULE`,
  because a timer cannot read an EnvironmentFile for it) and `timers.target.d/octarine-server-dbt.conf` (`Wants=dbt.timer`, so it
  returns after a reboot); `off` removes both and stops the timer. `ujust dbt run` starts the oneshot and prints `Result` and the exit
  status. dbt is the service `dbt` in its own group `batch` (not in `lakehouse`: starting that group must not run a transform on empty
  tables). dlt/ingest stay in the Airflow image. Tested in `tests/stack.sh`; smoke checks the unit, the timer file (no `[Install]`, not
  enabled) and the generated `dbt.service`.
- Spark and Hadoop (Kevin, 2026-12-04): Quadlets only, NO packages, tarballs or JDK in the image (a host that never runs them carries nothing;
  `smoke.sh` fails if `java`, `spark-submit` or `hdfs` or a java/spark/hadoop RPM is present). Images `docker.io/apache/spark:4.1.4` and
  `docker.io/apache/hadoop:3.4.3`, pinned by tag AND digest, never `Pull=` (smoke fails on any `Pull=` line): Podman's default
  `missing` policy downloads on the first start, nothing pulls at boot or at build time. Spark standalone as two containers
  (`spark-master` alias `spark`, 7077 and UI 8082; `spark-worker`, UI 8084; the worker takes `SPARK_MASTER_URL`), HDFS as `hadoop-namenode`
  (alias `namenode`, 8020, 9870) and `hadoop-datanode` (9864), replication 1, `HDFS_NAMENODE` for the datanode. YARN is skipped: Spark
  standalone does the computing, YARN would add two daemons for nothing the stack uses. Config through the image's `FILE.XML_key`
  environment variables (`CORE-SITE.XML_key=value`, `HDFS-SITE.XML_key=value`, read from the hub's check of the `apache/hadoop` docker
  branches: entrypoint `/opt/starter.sh`, user uid 1000 `hadoop`). Volumes `hdfs-namenode` (at `/data/nn`), `hdfs-datanode` (at
  `/data/dn`) and `spark-work` use `:U` (the container user is not root). The namenode formats only when `ENSURE_NAMENODE_DIR` is ABSENT,
  so it points at `/data/nn/name`, a path that does not exist yet inside the volume; `dfs.namenode.name.dir` is the same path and
  `dfs.datanode.data.dir` is `/data/dn/data`. The hadoop units do NOT set `NoNewPrivileges` because starter.sh runs `sudo chmod o+rwx
  /data`. The datanode finds the namenode through `HDFS_NAMENODE`. Verified from sources: the web UI port 9870 and the IPC port 8020
  (`dfs.namenode.rpc-address`). UNVERIFIED until a real start: the datanode ports 9864 (UI) and 9866/9867 (standard Hadoop 3 defaults,
  9866/9867 are not published), the format step, and the `/dev/tcp` health probes. Spark and the heavy services have an optional
  `MemoryMax=${MEMORY_MAX_<SERVICE>}` (default `infinity` in `stack.defaults`; kafka, trino, spark-master, spark-worker, superset, the
  three airflow units).
- Traefik and Gluetun Quadlets (Kevin, 2026-12-04): `traefik.container` and `gluetun.container` next to the datastore ones, same rules (OFF,
  no `[Install]`, pinned tag and digest, no `AutoUpdate=`, loopback `PublishPort`s, nothing secret shipped); units `traefik.service`,
  `gluetun.service`. Traefik: static flags in `Exec=` (entrypoints web/websecure, file provider on `/etc/traefik/dynamic`, ping), no
  dashboard or API, NO container-socket provider (opt-in, security caveat in the unit header), no ACME. Gluetun: `NET_ADMIN`, `/dev/net/tun`,
  `EnvironmentFile=/etc/gluetun/gluetun.env` (owner-created, root-only; a missing file makes the start fail plainly), control server on
  container loopback and not published. `usr/lib/tmpfiles.d/octarine-server.conf` creates the two empty host directories at boot.
- `Justfile`: `just build`, `just rechunk`, `just check` (Just format, `bash -n`, shellcheck, py_compile), `just test`, `just install-hooks`.
- `.github/workflows/`: `test.yml` (jobs `test`, `secrets`, `zizmor` on every push except main), `build.yml` (jobs `plan`, `build_push`,
  `sign`, `result` named `Build and push image`), `require-testing-branch.yml`. `.github/actions/`: `setup-tool` (pinned cosign or just, one
  retry), `sign-images`. `.github/scripts/`: bash and one stdlib-only Python script (`plan_skip.py`), run with the runner's `python3 -I`.
- `githooks/`: `pre-commit` refuses staged key files and scans staged changes with gitleaks, `pre-push` scans outgoing commits; both opt-in
  with `just install-hooks`, a missing gitleaks is reported and skipped. CI also scans the full history (`secrets`).
- `keys/ublue-os-cosign.pub`: uCore's public key (same key as ublue-os/main); `cosign.pub` is OUR public key.

## Signing

Images are signed with cosign (key pair, old signature format: `--new-bundle-format=false --use-signing-config=false`, so the signatures sit
as `.sig` tags that `use-sigstore-attachments` reads). The private key is the secret `SIGNING_SECRET` of the GitHub environment `signing`; only
the `sign` job of `build.yml` carries `environment: signing` and passes it to the `sign-images` action (steps only, key by environment
variable, never printed). `cosign.key` must never be read, copied or committed: it is in `.gitignore` and `.containerignore`, the gitleaks
config has a rule for the file and the key block, and `tests/repository.sh` checks it. The flow of a build: push the immutable tags
(`testing-<sha>`, `latest-<date>-<sha>`, ...) with one manifest digest, sign the digest, verify the tags, THEN move the moving tags
(`testing`, `latest`, per-day tags): an interrupted run leaves them on the previous signed image.

## Versions and tags

`IMAGE_VERSION` is `<YYYYMMDD>-<7 character sha>` (`image-version.sh`), channel-neutral, in `os-release` and the OCI version label. Tags:
testing channel `testing-<sha>`, `testing-<date>-<sha>` (immutable), `testing`, `testing-<date>` (moving); main `latest-<sha>`,
`latest-<date>-<sha>`, `<date>-<sha>` (immutable), `latest`, `latest-<date>`, `<date>` (moving). `build-tags.sh` is the one place.

## Base image

The base is resolved to a digest once per run and its cosign signature verified with uCore's key (`base-pin.sh`; fail closed: a base that is
not signed by that key is never built on). uCore signs the manifest list itself, so the verified digest is the one in the `FROM`. The build
logs the base os-release and sets `org.opencontainers.image.base.name` and our `...base-index-digest` label (the scheduled skip check compares
it with the base of the day). A broken base fails the build plainly: no workaround patches, the next scheduled run picks up the upstream
fix. Unpinned dnf and build drift are intended (the base is there for fresh packages).

## Differences from octarine-os (what was dropped and why)

- Variants (dx, gx, nvidia), octarine-bins pinning, the brew files image, ujust menus, theming, gaming, `keep-deployments`: not needed
  on a server; add on a real need.
- Promotion: octarine-os retags the tested testing digest as latest on a push to main. Here the push to main simply builds and publishes
  again (about 15 minutes), which keeps the pipeline small; add the retag later if the extra build annoys.
- `publish-latest.yml`, `rollback-latest.yml`, the failure-issue alert, the weekly pin bump and prune workflows: dropped. `latest` moves in the
  same run, after signing; roll back with a dated tag (`sudo bootc switch ghcr.io/redcodeworks/octarine-server:latest-<date>-<sha>`).
- Python CI scripts with uv, uv.lock and pytest: replaced by bash plus one stdlib-only script tested with `unittest`; no dependencies to lock.
- Secure Boot check of the kernel: dropped, the kernel is the base's own; revisit if kernel modules are added.
- Smoke test: `.github/scripts/smoke.sh` runs inside the built image (identity, signature policy, base packages, empty `/boot`).

## What the tests may assert

Behavior only: the scripts' outputs and effects (tags, version, policy edit, system_files guard, cleanup, the skip decision, retry) and facts
the pipeline relies on (names agree, the key is public, the private key is ignored). No test reads workflow or README text. CI runs the same
`just check` and `just test` as a local run (they are quick); the image build and the smoke test run only in `build.yml`.

## Not proven until the first real build

The `smoke.sh` expectations were checked against what ucore installs (install-ucore-minimal.sh, install-ucore-hci.sh): the base has no cockpit-ws RPM (the web service is a Quadlet container, `cockpit-ws.container`, with `cockpit.service`); it installs the modules cockpit-system, cockpit-podman, cockpit-files, cockpit-networkmanager, cockpit-selinux and, in HCI, cockpit-machines. Passed on the first testing build (2026-12-04): the image build, `bootc container lint`, `final-cleanup.sh` and the chunkah rechunk.
Still unproven: the whole smoke test on the real base (the first run failed only on the cockpit-ws expectation), the push to ghcr.io, and the
sign and move-tags path with `SIGNING_SECRET`.

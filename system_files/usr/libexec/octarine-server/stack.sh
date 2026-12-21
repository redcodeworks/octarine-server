#!/usr/bin/env bash
# Control of the lakehouse stack on THIS host, behind `ujust start|stop|restart|status|enable|disable|secrets|list`.
# One job per verb; the service list of the host is SERVICES in /etc/octarine-server/stack.env (shipped defaults first).
# Usage: stack.sh <verb> [--help] [service|group ...]      (no name = the SERVICES of this host)
# Needs root for start, stop, restart, enable, disable and secrets: it re-runs itself through sudo once (one touch).
set -uo pipefail

defaults=${STACK_DEFAULTS:-/usr/share/octarine-server/stack.defaults}
envfile=${STACK_ENV:-/etc/octarine-server/stack.env}
dropin=${STACK_BOOT_DROPIN:-/etc/systemd/system/multi-user.target.d/octarine-server.conf}
timer_dropin=${STACK_TIMER_DROPIN:-/etc/systemd/system/dbt.timer.d/schedule.conf}
timer_wants=${STACK_TIMER_WANTS:-/etc/systemd/system/timers.target.d/octarine-server-dbt.conf}
systemctl=${STACK_SYSTEMCTL:-systemctl}
podman=${STACK_PODMAN:-podman}

# --- the model: service -> units in start order (the init units come with the service they initialize), groups -> services -----------
units_of() {
	case $1 in
	postgresql) echo "postgresql" ;;
	valkey) echo "valkey" ;;
	seaweedfs) echo "seaweedfs init-s3-bucket" ;;
	kafka) echo "kafka" ;;
	pgadmin) echo "pgadmin" ;;
	lakekeeper) echo "lakekeeper init-lakekeeper" ;;
	trino) echo "init-trino-conf trino" ;;
	airflow) echo "airflow-apiserver airflow-scheduler airflow-dag-processor" ;;
	connect) echo "connect" ;;
	superset) echo "superset" ;;
	dbt) echo "dbt" ;;
	spark) echo "spark-master spark-worker" ;;
	hadoop) echo "hadoop-namenode hadoop-datanode" ;;
	traefik) echo "traefik" ;;
	gluetun) echo "gluetun" ;;
	*) return 1 ;;
	esac
}
services_of_group() {
	case $1 in
	datastore) echo "postgresql valkey seaweedfs pgadmin" ;;
	kafka) echo "kafka" ;;
	lakehouse) echo "lakekeeper trino airflow connect superset" ;;
	batch) echo "dbt" ;;
	spark-hadoop) echo "spark hadoop" ;;
	proxy) echo "traefik gluetun" ;;
	*) return 1 ;;
	esac
}
all_services="postgresql valkey seaweedfs pgadmin kafka lakekeeper trino airflow connect superset dbt spark hadoop traefik gluetun"
all_groups="datastore kafka lakehouse batch spark-hadoop proxy"

# secrets each service needs on the host that runs it (the init units run where the service runs and need these too)
secrets_of() {
	case $1 in
	postgresql) echo "postgresql-password" ;;
	valkey) echo "valkey-password" ;;
	seaweedfs) echo "seaweedfs-s3-config" ;;
	pgadmin) echo "pgadmin-password" ;;
	lakekeeper) echo "postgresql-password lakekeeper-db-password lakekeeper-encryption-key s3-access-key s3-secret-key" ;;
	trino) echo "postgresql-password s3-access-key s3-secret-key" ;;
	airflow) echo "postgresql-password airflow-db-password airflow-fernet-key airflow-secret-key airflow-jwt-secret airflow-admin-password s3-access-key s3-secret-key" ;;
	connect) echo "s3-access-key s3-secret-key" ;;
	superset) echo "postgresql-password superset-db-password superset-secret-key superset-admin-password valkey-password" ;;
	*) echo "" ;;
	esac
}
all_secrets="postgresql-password valkey-password pgadmin-password seaweedfs-s3-config s3-access-key s3-secret-key lakekeeper-db-password lakekeeper-encryption-key airflow-db-password airflow-fernet-key airflow-secret-key airflow-jwt-secret airflow-admin-password superset-db-password superset-secret-key superset-admin-password"

usage() {
	cat <<'EOF'
Usage: ujust <verb> [service|group ...]
  start     start the services, in dependency order (each waits until healthy)
  stop      stop them, in reverse order (data and secrets are never touched)
  restart   stop, then start
  status    show whether each unit is active (no root needed)
  enable    start these services at every boot (opt-in; nothing is enabled by default)
  disable   undo enable
  secrets   create the MISSING Podman secrets for these services with random values (never printed);
            --list shows which secrets each service needs and which exist;
            --import NAME [--file FILE] [--replace] reads one value from stdin or FILE (never from the command line)
  list      show the services, the groups and the SERVICES of this host
  desktop   on | off | status: the Xfce session at the console (installed, off by default; needs a reboot or isolate to start)
  dbt       run | schedule on|off|status: run dbt now, or on the DBT_SCHEDULE of stack.env (a timer, off by default)
Without a name, a verb acts on SERVICES from /etc/octarine-server/stack.env.
Services: postgresql valkey seaweedfs pgadmin kafka lakekeeper trino airflow connect superset dbt spark hadoop traefik gluetun
Groups:   datastore kafka lakehouse batch spark-hadoop proxy
EOF
}

# --- configuration -----------------------------------------------------------------------------------------------------------------
load_config() {
	set -a
	# shellcheck disable=SC1090
	[[ -r ${defaults} ]] && . "${defaults}"
	# shellcheck disable=SC1090
	[[ -r ${envfile} ]] && . "${envfile}"
	set +a
}

# names given (or SERVICES) -> services, groups expanded, in the order given, no duplicates
resolve() {
	local names=("$@") n s out=() seen=" "
	if ((${#names[@]} == 0)); then
		# shellcheck disable=SC2206 # SERVICES is a space separated list
		names=(${SERVICES:-})
	fi
	if ((${#names[@]} == 0)); then
		echo "No service named and SERVICES is empty: set SERVICES in /etc/octarine-server/stack.env (see /usr/share/octarine-server/stack.env.example) or name one: ujust list" >&2
		return 2
	fi
	for n in "${names[@]}"; do
		if units_of "$n" >/dev/null; then
			set -- "$n"
		elif s=$(services_of_group "$n"); then
			# shellcheck disable=SC2086
			set -- $s
		else
			echo "Unknown service or group: $n (ujust list)" >&2
			return 1
		fi
		for s in "$@"; do
			[[ $seen == *" $s "* ]] || {
				out+=("$s")
				seen+="$s "
			}
		done
	done
	echo "${out[@]}"
}

need_root() {
	[[ -n ${STACK_TEST:-} || $(id -u) -eq 0 ]] && return 0
	echo "This needs root: running it through sudo (one touch)." >&2
	exec sudo "$0" "${verb}" "$@"
}

# --- start, stop, status -----------------------------------------------------------------------------------------------------------
act() { # start|stop <service...>: report each failing unit, go on, fail at the end
	local action=$1 failed=0 svc u list
	shift
	for svc in "$@"; do
		# shellcheck disable=SC2046
		list=$(units_of "$svc")
		[[ $action == stop ]] && list=$(echo "$list" | tr ' ' '\n' | tac | tr '\n' ' ')
		for u in $list; do
			if "${systemctl}" "${action}" "${u}.service"; then
				echo "${action}: ${u} ok"
			else
				echo "FAILED ${action}: ${u}   (see: journalctl -u ${u}; retry: ujust ${action} ${svc})" >&2
				failed=1
			fi
		done
	done
	return "${failed}"
}

cmd_start() {
	local s
	s=$(resolve "$@") || return $?
	# shellcheck disable=SC2086
	act start $s && echo "Undo: ujust stop ${*}"
}
cmd_stop() {
	local s r=""
	s=$(resolve "$@") || return $?
	for x in $s; do r="$x $r"; done
	# shellcheck disable=SC2086
	act stop $r
}
cmd_restart() {
	cmd_stop "$@" && cmd_start "$@"
}
cmd_status() {
	local s svc u state
	s=$(resolve "$@") || return $?
	for svc in $s; do
		for u in $(units_of "$svc"); do
			state=$("${systemctl}" is-active "${u}.service" 2>/dev/null || true)
			printf '%-12s %-24s %s\n' "$svc" "$u" "${state:-unknown}"
		done
	done
}

# --- boot: one drop-in on multi-user.target lists the units (the Quadlet units themselves have no [Install] section) ---------------------
cmd_enable() {
	local s svc list=""
	s=$(resolve "$@") || return $?
	for svc in $s; do for u in $(units_of "$svc"); do list+="${u}.service "; done; done
	mkdir -p "$(dirname "${dropin}")"
	# shellcheck disable=SC2016 # the backticks are text
	printf '# Written by `ujust enable`; remove with `ujust disable`.\n[Unit]\nWants=%s\n' "${list% }" >"${dropin}"
	"${systemctl}" daemon-reload
	echo "Enabled at boot: ${s}   Undo: ujust disable"
}
cmd_disable() {
	if [[ -e ${dropin} ]]; then
		rm -f "${dropin}"
		"${systemctl}" daemon-reload
		echo "Boot start removed. The services keep running until stopped (ujust stop)."
	else
		echo "Nothing was enabled."
	fi
}

# --- secrets -----------------------------------------------------------------------------------------------------------------------
rand() { head -c 96 /dev/urandom | base64 -w0 | tr -d '/+=' | cut -c1-"${1:-24}"; }
have() { "${podman}" secret exists "$1" 2>/dev/null; }
put() { "${podman}" secret create "$1" - >/dev/null; } # the value arrives on stdin, never in an argument
reveal() { "${podman}" secret inspect --showsecret "$1" --format '{{.SecretData}}'; }

make_secret() { # name
	case $1 in
	airflow-fernet-key) head -c 32 /dev/urandom | base64 -w0 | tr '+/' '-_' ;;
	lakekeeper-encryption-key) rand 32 ;;
	*) rand 24 ;;
	esac
}

needed_for() { # service... -> unique secret acc
	local svc acc=" "
	for svc in "$@"; do for n in $(secrets_of "$svc"); do [[ $acc == *" $n "* ]] || acc+="$n "; done; done
	echo "$acc"
}

cmd_secrets() {
	local import="" file="" replace="" list="" args=() n s svcs needed ak sk
	while (($#)); do
		case $1 in
		--list) list=1 ;;
		--import)
			import=${2:-}
			shift
			;;
		--file)
			file=${2:-}
			shift
			;;
		--replace) replace=1 ;;
		-h | --help)
			usage
			return 0
			;;
		-*)
			echo "Unknown option: $1" >&2
			return 2
			;;
		*) args+=("$1") ;;
		esac
		shift
	done

	if [[ -n $import ]]; then
		[[ " ${all_secrets} " == *" ${import} "* ]] || {
			echo "Unknown secret: ${import}. Known: ${all_secrets}" >&2
			return 1
		}
		if have "${import}" && [[ -z $replace ]]; then
			echo "Secret ${import} already exists; --replace overwrites it."
			return 0
		fi
		have "${import}" && "${podman}" secret rm "${import}" >/dev/null
		if [[ -n $file ]]; then put "${import}" <"${file}"; else put "${import}"; fi || return 1
		echo "Imported ${import} (value not shown). Undo: podman secret rm ${import}"
		return 0
	fi

	# no name: this host's SERVICES, or every service when SERVICES is empty
	if ((${#args[@]} == 0)) && [[ -z ${SERVICES:-} ]]; then svcs=$all_services; else svcs=$(resolve "${args[@]}") || return $?; fi
	# shellcheck disable=SC2086
	needed=$(needed_for $svcs)

	if [[ -n $list ]]; then
		for s in $svcs; do
			[[ -n $(secrets_of "$s") ]] || continue
			printf '%s:\n' "$s"
			for n in $(secrets_of "$s"); do printf '  %-28s %s\n' "$n" "$(have "$n" && echo present || echo MISSING)"; done
		done
		return 0
	fi

	# the S3 key pair is one value pair used on several hosts: create it together, or derive nothing from half a pair
	if [[ $needed == *" s3-access-key "* || $needed == *" seaweedfs-s3-config "* ]]; then
		if have s3-access-key && have s3-secret-key; then
			echo "exists   s3-access-key, s3-secret-key"
		elif ! have s3-access-key && ! have s3-secret-key; then
			rand 20 | put s3-access-key && rand 40 | put s3-secret-key && echo "created  s3-access-key, s3-secret-key"
		else
			echo "Only one of s3-access-key and s3-secret-key exists: import the other with --import (or remove the stray one)." >&2
			return 1
		fi
	fi
	if [[ $needed == *" seaweedfs-s3-config "* ]]; then
		if have seaweedfs-s3-config; then
			echo "exists   seaweedfs-s3-config"
		else
			ak=$(reveal s3-access-key)
			sk=$(reveal s3-secret-key)
			printf '{"identities":[{"name":"lakehouse","credentials":[{"accessKey":"%s","secretKey":"%s"}],"actions":["Admin","Read","Write","List","Tagging"]}]}\n' "$ak" "$sk" | put seaweedfs-s3-config &&
				echo "created  seaweedfs-s3-config (from the S3 key pair)"
			ak="" sk=""
		fi
	fi
	for n in $needed; do
		case $n in s3-access-key | s3-secret-key | seaweedfs-s3-config) continue ;; esac
		if have "$n"; then echo "exists   $n"; else make_secret "$n" | put "$n" && echo "created  $n"; fi
	done
	echo "Values are never printed. Another host that needs the same secret: ujust secrets --import NAME (value on stdin)."
}

# --- dbt: a batch job, run now or on a schedule -----------------------------------------------------------------------------------------
# `schedule on` writes two drop-ins: OnCalendar from DBT_SCHEDULE for dbt.timer (a timer cannot read an EnvironmentFile for it), and a
# Wants= on timers.target so the timer comes back after a reboot (the shipped timer has no [Install] section). `off` removes both.
cmd_dbt() {
	local action=${1:-} sub=${2:-}
	case ${action} in
	run)
		"${systemctl}" start dbt.service
		local rc=$?
		"${systemctl}" show dbt.service -p Result -p ExecMainStatus
		return "${rc}"
		;;
	schedule)
		case ${sub} in
		on)
			[[ -n ${DBT_SCHEDULE:-} && ${DBT_SCHEDULE} != *$'\n'* ]] || {
				echo "DBT_SCHEDULE is empty or has more than one line" >&2
				return 1
			}
			mkdir -p "$(dirname "${timer_dropin}")" "$(dirname "${timer_wants}")"
			printf '[Timer]\nOnCalendar=\nOnCalendar=%s\n' "${DBT_SCHEDULE}" >"${timer_dropin}"
			printf '[Unit]\nWants=dbt.timer\n' >"${timer_wants}"
			"${systemctl}" daemon-reload
			"${systemctl}" start dbt.timer
			echo "dbt runs on: ${DBT_SCHEDULE}   Undo: ujust dbt schedule off"
			;;
		off)
			rm -f "${timer_dropin}" "${timer_wants}"
			"${systemctl}" stop dbt.timer
			"${systemctl}" daemon-reload
			echo "dbt is no longer scheduled."
			;;
		status)
			echo "timer: $("${systemctl}" is-active dbt.timer 2>/dev/null || true)   schedule: ${DBT_SCHEDULE:-hourly}"
			"${systemctl}" list-timers dbt.timer --no-pager 2>/dev/null || true
			"${systemctl}" show dbt.service -p Result -p ExecMainStartTimestamp 2>/dev/null || true
			;;
		*)
			echo "Usage: ujust dbt schedule on|off|status" >&2
			return 2
			;;
		esac
		;;
	*)
		echo "Usage: ujust dbt run | schedule on|off|status" >&2
		return 2
		;;
	esac
}

# --- desktop: Xfce is installed but off; on = graphical default target + lightdm enabled at boot, off = headless again -----------------
cmd_desktop() {
	case ${1:-status} in
	on)
		"${systemctl}" set-default graphical.target &&
			"${systemctl}" enable lightdm.service || return 1
		echo "Xfce is on for the next boot. Start it now: sudo systemctl isolate graphical.target   Undo: ujust desktop off"
		;;
	off)
		"${systemctl}" set-default multi-user.target &&
			"${systemctl}" disable lightdm.service || return 1
		echo "Xfce is off for the next boot (a running session is not stopped: sudo systemctl isolate multi-user.target)."
		;;
	status)
		echo "default target: $("${systemctl}" get-default 2>/dev/null || true)"
		echo "display manager (lightdm): enabled=$("${systemctl}" is-enabled lightdm.service 2>/dev/null || true) active=$("${systemctl}" is-active lightdm.service 2>/dev/null || true)"
		;;
	*)
		echo "Usage: ujust desktop on|off|status" >&2
		return 2
		;;
	esac
}

cmd_list() {
	echo "Services: ${all_services}"
	echo "Groups:"
	for g in ${all_groups}; do echo "  $g = $(services_of_group "$g")"; done
	echo "SERVICES of this host: ${SERVICES:-(none set)}"
}

verb=${1:-}
[[ $# -gt 0 ]] && shift
case ${verb} in
-h | --help | help | "")
	usage
	[[ -n ${verb} ]] || exit 1
	exit 0
	;;
esac
for a in "$@"; do [[ $a == -h || $a == --help ]] && {
	usage
	exit 0
}; done
load_config
case ${verb} in
start | stop | restart | enable | disable | secrets) need_root "$@" ;;
dbt) [[ ${1:-} == run || ${2:-} == on || ${2:-} == off ]] && need_root "$@" ;;
desktop) [[ ${1:-} == on || ${1:-} == off ]] && need_root "$@" ;;
esac
case ${verb} in
start | stop | restart | status | enable | disable | secrets | list | dbt | desktop) "cmd_${verb}" "$@" ;;
*)
	echo "Unknown command: ${verb}" >&2
	usage >&2
	exit 1
	;;
esac

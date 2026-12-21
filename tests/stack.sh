#!/usr/bin/env bash
# system_files/usr/libexec/octarine-server/stack.sh (behind `ujust start|stop|status|enable|secrets`) with a fake systemctl and a fake podman:
# the order of the units, SERVICES from stack.env, failures reported, the boot drop-in, and the secrets (created once, never printed).
source "$(dirname "$0")/lib.sh"
stack="${root}/system_files/usr/libexec/octarine-server/stack.sh"
mkdir -p "${tmp}/bin" "${tmp}/secrets"
cat >"${tmp}/bin/systemctl" <<E2
#!/usr/bin/env bash
echo "\$@" >>"${tmp}/systemctl.log"
[[ "\$*" == *"fail-me"* ]] && exit 1
[[ "\$1" == is-active ]] && echo active
exit 0
E2
cat >"${tmp}/bin/podman" <<E2
#!/usr/bin/env bash
echo "\$@" >>"${tmp}/podman.log"
s="${tmp}/secrets"
[[ "\$1" == secret ]] || exit 1
case "\$2" in
exists) [[ -e "\$s/\$3" ]] ;;
create) cat >"\$s/\$3" ;;
rm) rm -f "\$s/\$3" ;;
inspect) cat "\$s/\$4" ;;
esac
E2
chmod +x "${tmp}/bin/systemctl" "${tmp}/bin/podman"
run() { STACK_TEST=1 STACK_SYSTEMCTL="${tmp}/bin/systemctl" STACK_PODMAN="${tmp}/bin/podman" STACK_DEFAULTS="${root}/system_files/usr/share/octarine-server/stack.defaults" \
	STACK_ENV="${tmp}/stack.env" STACK_BOOT_DROPIN="${tmp}/boot/octarine-server.conf" STACK_TIMER_DROPIN="${tmp}/timer/schedule.conf" STACK_TIMER_WANTS="${tmp}/timers/dbt.conf" bash "${stack}" "$@"; }
reset() { rm -f "${tmp}/systemctl.log" "${tmp}/podman.log" "${tmp}/stack.env"; rm -rf "${tmp:?}/timer" "${tmp:?}/timers" "${tmp:?}/boot" "${tmp:?}/secrets"; mkdir -p "${tmp}/secrets"; }

# start in dependency order, groups expanded
reset
assert_ok "start a group" run start datastore
assert_eq "datastore starts PostgreSQL, Valkey, SeaweedFS (and its bucket init), pgAdmin in order" \
	"start postgresql.service|start valkey.service|start seaweedfs.service|start init-s3-bucket.service|start pgadmin.service" "$(paste -sd'|' "${tmp}/systemctl.log")"

# stop is the reverse
reset
assert_ok "stop two services" run stop postgresql seaweedfs
assert_eq "stop runs in reverse, a service's init unit first" "stop init-s3-bucket.service|stop seaweedfs.service|stop postgresql.service" "$(paste -sd'|' "${tmp}/systemctl.log")"

# no name: the SERVICES of this host
reset
echo 'SERVICES="postgresql superset"' >"${tmp}/stack.env"
assert_ok "start with no name uses SERVICES" run start
assert_eq "only this host's roles start" "start postgresql.service|start superset.service" "$(paste -sd'|' "${tmp}/systemctl.log")"
assert_ok "status needs no root and reads SERVICES" run status
reset
assert_fails "start with no name and no SERVICES fails" run start
assert_fails "nothing was started" test -s "${tmp}/systemctl.log"
assert_fails "an unknown service is refused" run start nonsense
assert_fails "an unknown service starts nothing" test -s "${tmp}/systemctl.log"
assert_ok "a duplicate is started once" run start postgresql datastore
assert_eq "postgresql once" "1" "$(grep -c 'start postgresql.service' "${tmp}/systemctl.log")"

# a failing unit is reported, the others still run, the exit status is non-zero
reset
cat >"${tmp}/bin/systemctl" <<E2
#!/usr/bin/env bash
echo "\$@" >>"${tmp}/systemctl.log"
[[ "\$*" == "start valkey.service" ]] && exit 1
exit 0
E2
assert_fails "a failed unit makes start fail" run start datastore
assert_eq "the units after the failure still started" "1" "$(grep -c 'start pgadmin.service' "${tmp}/systemctl.log")"
assert_ok "the failure names the unit" bash -c "$(declare -f run); tmp='${tmp}'; stack='${stack}'; root='${root}'; run start valkey 2>&1 | grep -q 'FAILED start: valkey'"
printf '#!/usr/bin/env bash\necho "$@" >>"%s/systemctl.log"\nexit 0\n' "${tmp}" >"${tmp}/bin/systemctl"

# boot: one drop-in lists the units; disable removes it
reset
assert_ok "enable" run enable postgresql
assert_ok "the drop-in wants the unit" grep -q '^Wants=postgresql.service$' "${tmp}/boot/octarine-server.conf"
assert_ok "disable" run disable
assert_fails "the drop-in is gone" test -e "${tmp}/boot/octarine-server.conf"

# secrets: created once, values never printed, the S3 pair and the SeaweedFS config agree
reset
out=$(run secrets seaweedfs postgresql 2>&1)
for n in s3-access-key s3-secret-key seaweedfs-s3-config postgresql-password; do assert_ok "${n} was created" test -s "${tmp}/secrets/${n}"; done
ak=$(<"${tmp}/secrets/s3-access-key")
sk=$(<"${tmp}/secrets/s3-secret-key")
assert_ok "the SeaweedFS config holds the same key pair" grep -q "\"accessKey\":\"${ak}\",\"secretKey\":\"${sk}\"" "${tmp}/secrets/seaweedfs-s3-config"
assert_fails "no value is printed" grep -qF -e "${ak}" -e "${sk}" -e "$(<"${tmp}/secrets/postgresql-password")" <<<"${out}"
assert_fails "no value is on a command line" grep -qF -e "${ak}" -e "${sk}" "${tmp}/podman.log"
before=$(cat "${tmp}"/secrets/* | sha256sum)
assert_ok "a second run" run secrets seaweedfs postgresql
assert_eq "existing secrets are not changed" "${before}" "$(cat "${tmp}"/secrets/* | sha256sum)"
reset
run secrets airflow >/dev/null 2>&1
assert_eq "the Fernet key is 32 bytes of url-safe base64" "44" "$(wc -c <"${tmp}/secrets/airflow-fernet-key" | tr -d ' ')"
assert_fails "a host that runs only airflow gets no SeaweedFS config" test -e "${tmp}/secrets/seaweedfs-s3-config"
assert_ok "but it gets the S3 pair" test -s "${tmp}/secrets/s3-access-key"

# importing a value from stdin (the other host's secret), never replacing without --replace
reset
assert_ok "import from stdin" bash -c "$(declare -f run); tmp='${tmp}'; stack='${stack}'; root='${root}'; printf 's3cret' | run secrets --import postgresql-password"
assert_eq "the imported value is stored exactly" "s3cret" "$(<"${tmp}/secrets/postgresql-password")"
assert_ok "a second import does not replace" bash -c "$(declare -f run); tmp='${tmp}'; stack='${stack}'; root='${root}'; printf 'other' | run secrets --import postgresql-password"
assert_eq "the value is unchanged" "s3cret" "$(<"${tmp}/secrets/postgresql-password")"
assert_ok "--replace replaces" bash -c "$(declare -f run); tmp='${tmp}'; stack='${stack}'; root='${root}'; printf 'other' | run secrets --import postgresql-password --replace"
assert_eq "the value is replaced" "other" "$(<"${tmp}/secrets/postgresql-password")"
assert_fails "an unknown secret name is refused" bash -c "$(declare -f run); tmp='${tmp}'; stack='${stack}'; root='${root}'; printf x | run secrets --import typo"
out=$(run secrets --list postgresql 2>&1)
assert_ok "--list shows what is there and what is missing" grep -q 'postgresql-password.*present' <<<"${out}"

# dbt: a batch job, run now or on the DBT_SCHEDULE of stack.env
reset
assert_ok "dbt run starts the oneshot" run dbt run
assert_ok "dbt run started dbt.service" grep -q '^start dbt.service$' "${tmp}/systemctl.log"
reset
assert_ok "dbt is a service" run start dbt
assert_eq "starting the service runs the oneshot" "start dbt.service" "$(paste -sd'|' "${tmp}/systemctl.log")"
reset
echo "DBT_SCHEDULE='*-*-* 03:00:00'" >"${tmp}/stack.env"
assert_ok "schedule on" run dbt schedule on
assert_ok "the timer drop-in resets and sets OnCalendar from stack.env" grep -qx 'OnCalendar=\*-\*-\* 03:00:00' "${tmp}/timer/schedule.conf"
assert_eq "the old OnCalendar is reset first" "OnCalendar=" "$(sed -n 2p "${tmp}/timer/schedule.conf")"
assert_ok "the timer comes back after a reboot" grep -q '^Wants=dbt.timer$' "${tmp}/timers/dbt.conf"
assert_ok "the timer was started" grep -q '^start dbt.timer$' "${tmp}/systemctl.log"
assert_ok "status works" run dbt schedule status
assert_ok "schedule off" run dbt schedule off
assert_fails "the drop-ins are gone" test -e "${tmp}/timer/schedule.conf" -o -e "${tmp}/timers/dbt.conf"
assert_ok "the timer was stopped" grep -q '^stop dbt.timer$' "${tmp}/systemctl.log"
reset
assert_ok "the default schedule is hourly" run dbt schedule on
assert_ok "default is hourly" grep -qx 'OnCalendar=hourly' "${tmp}/timer/schedule.conf"
assert_fails "an unknown dbt command is refused" run dbt nonsense
assert_fails "an unknown schedule action is refused" run dbt schedule maybe
# desktop: Xfce is installed but off; on and off change the default target and the display manager together
reset
assert_ok "desktop on" run desktop on
assert_eq "on: graphical target, display manager enabled, nothing started" "set-default graphical.target|enable lightdm.service" "$(paste -sd'|' "${tmp}/systemctl.log")"
reset
assert_ok "desktop off" run desktop off
assert_eq "off: headless target, display manager disabled" "set-default multi-user.target|disable lightdm.service" "$(paste -sd'|' "${tmp}/systemctl.log")"
reset
assert_ok "desktop status" run desktop status
assert_ok "status asks for target, enabled and active" grep -c . "${tmp}/systemctl.log"
assert_fails "an unknown desktop action is refused" run desktop maybe
assert_fails "an unknown action changes nothing" grep -q 'set-default' "${tmp}/systemctl.log"
finish

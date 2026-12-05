#!/usr/bin/env bash
# The per-host config model: every ${VARIABLE} a Quadlet uses has a shipped default, every such unit reads the defaults and the optional
# override file, and the files parse the way systemd and bash read them.
source "$(dirname "$0")/lib.sh"
q="${root}/system_files/usr/share/containers/systemd"
defaults="${root}/system_files/usr/share/octarine-server/stack.defaults"
example="${root}/system_files/usr/share/octarine-server/stack.env.example"

# the defaults file loads in a clean shell and gives the all-local values
assert_eq "BIND_ADDRESS defaults to loopback" "127.0.0.1" "$(env -i HOME="${tmp}" bash --noprofile --norc -c "set -a; . '${defaults}'; echo \"\${BIND_ADDRESS}\"")"
assert_eq "PostgreSQL defaults to the local alias" "pgsql" "$(env -i HOME="${tmp}" bash --noprofile --norc -c "set -a; . '${defaults}'; echo \"\${POSTGRES_HOST}\"")"
assert_eq "no service is selected by default" "" "$(env -i HOME="${tmp}" bash --noprofile --norc -c "set -a; . '${defaults}'; echo \"\${SERVICES}\"")"

# every variable used in a unit is defined in the defaults
used=$(grep -rhoP '(?<!\$)\$\{[A-Z_]+\}' "${q}" | sort -u | sed 's/[{}$]//g')
for v in ${used}; do assert_ok "${v} has a default" grep -q "^${v}=" "${defaults}"; done

# every unit that uses a variable reads the defaults first and the optional override second
while read -r f; do
	n=$(basename "${f}")
	assert_ok "${n} reads the shipped defaults" grep -q '^EnvironmentFile=/usr/share/octarine-server/stack.defaults$' "${f}"
	assert_ok "${n} reads the optional stack.env" grep -q '^EnvironmentFile=-/etc/octarine-server/stack.env$' "${f}"
done < <(grep -rlP '(?<!\$)\$\{[A-Z_]+\}' "${q}")

# the example only sets names that exist in the defaults, and the layouts are commented out (an unedited copy changes nothing)
for v in $(grep -oE '^# *[A-Z_]+=' "${example}" | tr -d '# ='); do assert_ok "example variable ${v} exists in the defaults" grep -q "^${v}=" "${defaults}"; done
assert_eq "an unedited example sets nothing" "0" "$(grep -cE '^[A-Z_]+=' "${example}")"
finish

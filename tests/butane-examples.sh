#!/usr/bin/env bash
# examples/*.bu parse as YAML and have the keys Butane needs (the real `butane --strict` check needs the butane binary and runs elsewhere).
source "$(dirname "$0")/lib.sh"
python3 -c 'import yaml' 2>/dev/null || {
	echo "  skipped: python3 has no yaml module" >&2
	finish
}
check() { python3 -I - "$1" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
assert d["variant"] == "fcos" and d["version"], "variant and version"
user = d["passwd"]["users"][0]
assert user["name"] == "core", "core user"
key = user["ssh_authorized_keys"][0]
assert key.startswith("ssh-ed25519 AAAA...") and "example" in key, "the key is a placeholder, never a real one"
PY
}
for f in install autorebase; do assert_ok "${f}.bu parses and has the core user with a placeholder key" check "${root}/examples/${f}.bu"; done

# the autorebase example: two oneshot units, ordered by marker files, each ending in a reboot, with the two rebase steps in order
python3 -I - "${root}/examples/autorebase.bu" >"${tmp}/units" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
assert d["storage"]["directories"][0]["path"] == "/etc/octarine-server-autorebase"
for u in d["systemd"]["units"]:
    c = u["contents"]
    assert "Type=oneshot" in c and "systemctl reboot" in c and u["enabled"] is True
    print(u["name"], "unverified" if "ostree-unverified-registry:ghcr.io/redcodeworks/octarine-server:latest" in c else "", "signed" if "ostree-image-signed:docker://ghcr.io/redcodeworks/octarine-server:latest" in c else "")
PY
assert_eq "step 1 is the unverified rebase, step 2 the signed one" "octarine-server-unsigned-autorebase.service unverified |octarine-server-signed-autorebase.service  signed" "$(paste -sd'|' "${tmp}/units")"
assert_fails "no private key material in the examples" grep -rqE 'BEGIN [A-Z ]*PRIVATE KEY|password_hash' "${root}/examples"
finish

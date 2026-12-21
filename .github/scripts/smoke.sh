#!/usr/bin/env bash
# Smoke test of the built image, run INSIDE the freshly built image (build.yml mounts this file and runs it with bash).
# Environment: IMAGE_NAME (as the build knows it), IMAGE_ORG, IMAGE_VERSION.
# `check "<description>" "<command>"`: the command runs under eval, so quote it as ONE string. Every failure is listed, exit 1 at the end.
fail=0
check() { if (eval "$2") >/dev/null 2>&1; then echo "PASS $1"; else
	echo "FAIL $1"
	fail=1
fi; }

echo "== os-release"
cat /etc/os-release
echo "== checks"

check "IMAGE_ID is octarine-server" ". /usr/lib/os-release && [[ \$IMAGE_ID == octarine-server ]]"
check "IMAGE_VERSION is the version of this build" ". /usr/lib/os-release && [[ \$IMAGE_VERSION == $IMAGE_VERSION ]]"
check "PRETTY_NAME shows the name and the version" ". /usr/lib/os-release && [[ \$PRETTY_NAME == \"octarineSvr ($IMAGE_VERSION)\" ]]"
check "the signature policy has a sigstore rule for this image" "jq -e '.transports.docker[\"ghcr.io/$IMAGE_ORG/$IMAGE_NAME\"] | any(.type == \"sigstoreSigned\")' /etc/containers/policy.json"
check "the signature policy keeps uCore's rule for ublue-os" "jq -e '.transports.docker[\"ghcr.io/ublue-os\"] | any(.type == \"sigstoreSigned\")' /etc/containers/policy.json"
check "the policy key file is installed" "test -s /etc/pki/containers/$IMAGE_ORG-$IMAGE_NAME.pub"
check "the registry config allows sigstore attachments for the owner" "grep -q 'use-sigstore-attachments: true' /etc/containers/registries.d/$IMAGE_ORG-$IMAGE_NAME.yaml"
# what the uCore HCI base ships and a server built on it relies on (read from ublue-os/ucore: install-ucore-minimal.sh and install-ucore-hci.sh).
# The Cockpit web service is NOT a package there: it runs as a container from a Quadlet; only the modules are RPMs.
for p in podman tailscale libvirt-daemon-kvm bootc rpm-ostree cockpit-system cockpit-podman cockpit-machines; do
	check "package $p (from the base)" "rpm -q $p"
done
check "the Cockpit web service Quadlet of the base is there" "test -f /usr/share/containers/systemd/cockpit-ws.container"
check "the Cockpit unit of the base is there" "test -f /usr/lib/systemd/system/cockpit.service"
# Our Quadlets (the lakehouse stack, shipped OFF). Everything in the Quadlet directory except the base's own cockpit-ws.container is ours.
q=/usr/share/containers/systemd
mine=$(mktemp -d)
find "$q" -maxdepth 1 -type f ! -name cockpit-ws.container -exec cp {} "$mine"/ \;
gen=/usr/lib/systemd/system-generators/podman-system-generator
check "our Quadlets are installed" "test -n \"\$(ls -A $mine)\""
check "no Quadlet of ours has an [Install] section (nothing starts on boot)" "! grep -l '^\\[Install\\]' $mine/*"
check "the Podman generator accepts our Quadlets" "QUADLET_UNIT_DIRS=$mine $gen --dryrun"
out=$(QUADLET_UNIT_DIRS=$mine $gen --dryrun 2>/dev/null)
# the units the Quadlets must generate (one list, extended with every service that ships)
units="postgresql valkey seaweedfs kafka traefik gluetun pgadmin lakekeeper trino init-postgres-lakekeeper init-s3-bucket init-lakekeeper-migrate init-lakekeeper init-trino-conf spark-master spark-worker hadoop-namenode hadoop-datanode airflow-apiserver airflow-scheduler airflow-dag-processor init-airflow init-postgres-airflow connect superset init-superset init-postgres-superset dbt"
for u in $units; do
	check "the generator makes $u.service" "grep -qx -e '---$u.service---' <<<\"\$out\""
done
check "no generated unit has an [Install] section" "! grep -q '^\\[Install\\]' <<<\"\$out\""
# enabled by a preset or a .wants symlink would start it on boot even without [Install]
all=$(grep -E '^---.*\.service---$' <<<"$out" | sed 's/^---//; s/---$//' | tr '\n' ' ')
check "none of our generated units is enabled by a preset or a .wants symlink" "for u in $all; do ! grep -rqE \"^enable +\$u\\\\b\" /usr/lib/systemd/system-preset /etc/systemd/system-preset 2>/dev/null && ! find /etc/systemd/system /usr/lib/systemd/system -name \"\$u\" -path '*.wants/*' 2>/dev/null | grep -q . || exit 1; done"
check "the shipped stack defaults and example are installed" "test -s /usr/share/octarine-server/stack.defaults && test -s /usr/share/octarine-server/stack.env.example"
check "no Quadlet pulls images ahead of its first start (no Pull= line)" "! grep -l '^Pull=' $mine/*"
check "Spark, Hadoop and Java are not in the image (they run as containers, pulled at first start)" "! command -v java && ! command -v spark-submit && ! command -v hdfs && ! rpm -qa | grep -iE '^(java-|spark|hadoop)'"
check "just and ujust are installed and ujust lists the stack recipes" "command -v just && ujust --list | grep -q 'start' && ujust --list | grep -q 'secrets'"
check "dbt.timer is installed, has no [Install] section and is not enabled" "test -s /usr/lib/systemd/system/dbt.timer && ! grep -q '^\\[Install\\]' /usr/lib/systemd/system/dbt.timer && ! find /etc/systemd/system /usr/lib/systemd/system -name dbt.timer -path '*.wants/*' | grep -q ."
check "the Xfce session is installed" "rpm -q xfce4-session xfwm4 xfce4-panel lightdm"
check "the default target is still multi-user (the image boots headless)" "[[ \$(systemctl get-default) == multi-user.target ]]"
check "the display manager is not enabled, by a preset or otherwise" "! systemctl is-enabled lightdm.service && ! test -e /etc/systemd/system/display-manager.service"
check "ujust lists the desktop recipe" "ujust --list | grep -q desktop"
check "the init scripts of the Quadlets are executable" "for f in /usr/libexec/octarine-server/*.sh; do test -x \$f || exit 1; done; test -n \"\$(ls /usr/libexec/octarine-server)\""
check "the tmpfiles.d file for the Quadlet host directories is installed" "test -s /usr/lib/tmpfiles.d/octarine-server.conf"
check "an image build leaves /boot empty" "test -z \"\$(ls -A /boot)\""
check "the update staging of the base is on" "grep -q '^AutomaticUpdatePolicy=stage' /etc/rpm-ostreed.conf"

exit "${fail}"

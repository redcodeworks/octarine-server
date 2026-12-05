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
check "PRETTY_NAME shows the name and the version" ". /usr/lib/os-release && [[ \$PRETTY_NAME == \"octarineServer ($IMAGE_VERSION)\" ]]"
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
# the datastore Quadlets (shipped off): all files are there, nothing is enabled, and Podman's generator accepts them and produces the pod units
q=/usr/share/containers/systemd
for f in datastore.pod kafka.pod postgresql.container valkey.container seaweedfs.container kafka.container traefik.container gluetun.container lakehouse.network \
	postgresql-data.volume valkey-data.volume seaweed-data.volume kafka-data.volume; do
	check "datastore Quadlet $f is installed" "test -s $q/$f"
done
check "no datastore Quadlet has an [Install] section" "! grep -l '^\\[Install\\]' $q/*.pod $q/*.container"
check "the Podman generator accepts the datastore Quadlets and makes the pod, traefik and gluetun units" "out=\$(QUADLET_UNIT_DIRS=$q /usr/lib/systemd/system-generators/podman-system-generator --dryrun) && grep -qx -e '---datastore-pod.service---' <<<\"\$out\" && grep -qx -e '---kafka-pod.service---' <<<\"\$out\" && grep -qx -e '---traefik.service---' <<<\"\$out\" && grep -qx -e '---gluetun.service---' <<<\"\$out\""
check "the tmpfiles.d file for the Quadlet host directories is installed" "test -s /usr/lib/tmpfiles.d/octarine-server.conf"
check "an image build leaves /boot empty" "test -z \"\$(ls -A /boot)\""
check "the update staging of the base is on" "grep -q '^AutomaticUpdatePolicy=stage' /etc/rpm-ostreed.conf"

exit "${fail}"

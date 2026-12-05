#!/bin/bash
# The orchestrator of the image build, in the shape of Bluefin's build_files/shared/build.sh (one script per concern, numbered, each with its
# own log group, called in order).
# Derived from ublue-os/bluefin build_files/shared/build.sh (Apache-2.0, https://github.com/ublue-os/bluefin) through octarine-os; modified for octarine-server.
#
# Deviations from Bluefin, in short:
#   - the scripts sit directly in build_files/ (the Containerfile mounts it at /ctx), not in base/ and shared/
#   - no kernel or akmods step, no initramfs step: the base image's kernel stays and nothing here changes what the initramfs holds
#   - the base is uCore (Fedora CoreOS), which cleans up after its own stages; final-cleanup.sh does the same for ours
#   - our own steps in the gaps of the numbering: 01 signature policy, 02 system_files, 21 image identity
#   - the error trap below closes an open ::group:: and prints an ::error:: line
set -ouex pipefail

# Log sections: every script prints its own "::group::" ... "::endgroup::" pair, which GitHub Actions folds in the build log (anywhere
# else it is just a line of text). Groups are never nested. When the build fails inside a group, this trap closes it and prints an
# "::error::" line outside it, so the failure is not folded away (the exit status is unchanged).
# shellcheck disable=SC2154 # rc is set inside the trap command
trap 'rc=$?; if (( rc != 0 )); then echo "::endgroup::"; echo "::error::build.sh failed (exit ${rc})"; fi' EXIT

# Log the base image
/ctx/00-image-info.sh

# Container signature policy
/ctx/01-signature-policy.sh

# Copy system_files/ onto /
/ctx/02-system-files.sh

# Install additional packages
/ctx/04-packages.sh

# Xfce is installed but off: headless default target, display manager not enabled
/ctx/05-desktop-off.sh

# Image identity
/ctx/21-image-identity.sh

# Last step: nothing in /boot, /run, /tmp or /var that `bootc container lint` objects to
/ctx/final-cleanup.sh

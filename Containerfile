# The base image comes from config/image.env (BASE_IMAGE and BASE_TAG; `just build` and CI pass them as build arguments).
# The ARGs sit before the first FROM (an ARG after a FROM belongs to that stage), so they have no default here: a bare
# `podman build` fails at the FROM line, build with `just build`.
ARG BASE_IMAGE
ARG BASE_TAG
# The digest of ${BASE_IMAGE}:${BASE_TAG} that the workflow resolved ONCE and verified (.github/scripts/base-pin.sh);
# empty for a local `just build`, which then builds on the floating tag.
ARG BASE_PIN=""

# Allow build scripts to be referenced without being copied into the final image
FROM scratch AS ctx
COPY build_files /
COPY packages /packages
COPY system_files /system_files
COPY cosign.pub /cosign.pub

FROM ${BASE_IMAGE}:${BASE_TAG}${BASE_PIN:+@}${BASE_PIN}

# Passed in by `just build` from config/image.env; used to scope the signature policy to this image
ARG IMAGE_ORG
ARG IMAGE_NAME
# The build's channel-neutral version, written to os-release IMAGE_VERSION by build_files/21-image-identity.sh
ARG IMAGE_VERSION

# All modifications happen in build_files/build.sh; the numbered scripts it calls are one concern each.
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=cache,dst=/var/cache \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh

# Verify the final image: bootc's own lint (uCore runs the same check after each of its stages)
RUN bootc container lint

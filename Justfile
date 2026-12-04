set dotenv-path := "config/image.env"
set dotenv-load

export image_name := env_var("IMAGE_NAME")
export repo_organization := env_var("REPO_ORGANIZATION")
export image_desc := env_var("IMAGE_DESC")
repo_name := env_var_or_default("REPO_NAME", image_name)
export image_keywords := env_var("IMAGE_KEYWORDS")
export default_tag := env_var("DEFAULT_TAG")

[private]
default:
    @just --list

# Format check of this file, syntax check and shellcheck of every script
[group('Check')]
check:
    just --unstable --fmt --check -f Justfile
    find . -path ./.git -prune -o \( -name '*.sh' -o -path './githooks/*' \) -type f -print0 | xargs -0 -r -n1 bash -n
    find . -path ./.git -prune -o \( -name '*.sh' -o -path './githooks/*' \) -type f -print0 | xargs -0 -r shellcheck
    python3 -I -m py_compile .github/scripts/plan_skip.py

[group('Check')]
test:
    tests/run.sh

# Build the image locally: BASE_IMAGE, BASE_TAG (and BASE_PIN) come from the environment or config/image.env
[group('Image')]
build $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash
    set -euox pipefail

    version=$(.github/scripts/image-version.sh)
    BUILD_ARGS=()
    BUILD_ARGS+=("--build-arg" "IMAGE_ORG={{ repo_organization }}")
    BUILD_ARGS+=("--build-arg" "IMAGE_NAME=${target_image##*/}") # strip a registry or localhost/ prefix
    BUILD_ARGS+=("--build-arg" "BASE_IMAGE=${BASE_IMAGE}")
    BUILD_ARGS+=("--build-arg" "BASE_TAG=${BASE_TAG}")
    BUILD_ARGS+=("--build-arg" "BASE_PIN=${BASE_PIN:-}")
    BUILD_ARGS+=("--build-arg" "IMAGE_VERSION=${version}")

    LABELS=()
    LABELS+=("--label" "org.opencontainers.image.base.name=${BASE_IMAGE}:${BASE_TAG}")
    # the digest the skip check of the scheduled build compares with the base of the day
    if [[ -n "${BASE_PIN:-}" ]]; then LABELS+=("--label" "io.github.redcodeworks.octarine-server.base-index-digest=${BASE_PIN}"); fi
    if [[ -z "$(git status -s)" ]]; then
        GIT_SHA=$(git rev-parse --short HEAD)
        LABELS+=("--label" "org.opencontainers.image.url=https://github.com/{{ repo_organization }}/{{ repo_name }}/tree/${GIT_SHA}")
        LABELS+=("--label" "org.opencontainers.image.version=${version}")
        LABELS+=("--label" "org.opencontainers.image.revision=$(git rev-parse HEAD)")
    fi
    LABELS+=("--label" "org.opencontainers.image.source=https://github.com/{{ repo_organization }}/{{ repo_name }}")
    LABELS+=("--label" "org.opencontainers.image.licenses=Apache-2.0")
    LABELS+=("--label" "org.opencontainers.image.created=$(date -u +%Y-%m-%dT%H:%M:%SZ)")
    LABELS+=("--label" "org.opencontainers.image.description={{ image_desc }}")
    LABELS+=("--label" "org.opencontainers.image.title=${target_image}")
    LABELS+=("--label" "org.opencontainers.image.vendor={{ repo_organization }}")
    LABELS+=("--label" "io.artifacthub.package.keywords={{ image_keywords }}")
    LABELS+=("--label" "io.artifacthub.package.license=Apache-2.0")

    podman build "${BUILD_ARGS[@]}" "${LABELS[@]}" --pull=newer --tag "${target_image}:${tag}" --file Containerfile .

# Split the built image into layers with chunkah (pinned and signature-checked in config/chunkah.env); CHUNKAH_EPOCH_BASE (a local image) makes the timestamps follow the base
[group('Image')]
rechunk $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash
    set -xeuo pipefail

    CHUNKAH_REF="$(.github/scripts/chunkah-ref.sh)"
    STARTED="$(date +%s)"
    CHUNKAH_CONFIG_FILE="$(mktemp)"
    CHUNKAH_OUTPUT_DIR="$(mktemp -d ./"${target_image}"_chunkah_XXXXXX)"
    trap 'rm -f "${CHUNKAH_CONFIG_FILE}"; rm -rf "${CHUNKAH_OUTPUT_DIR}"' EXIT
    podman inspect "${target_image}:${tag}" > "${CHUNKAH_CONFIG_FILE}"

    EPOCH_ARGS=()
    if [[ -n "${CHUNKAH_EPOCH_BASE:-}" ]]; then
      epoch="$(podman image inspect --format '{{ '{{.Created.Unix}}' }}' "${CHUNKAH_EPOCH_BASE}")"
      [[ "${epoch}" =~ ^[0-9]+$ && "${epoch}" -gt 0 ]] || { echo "::error::no usable Created time for ${CHUNKAH_EPOCH_BASE}: '${epoch}'"; exit 1; }
      EPOCH_ARGS=(-e "SOURCE_DATE_EPOCH=${epoch}")
    fi

    podman run --rm \
      "${EPOCH_ARGS[@]}" \
      --mount=type=image,src="${target_image}:${tag}",target=/chunkah \
      -v "${CHUNKAH_CONFIG_FILE}:/chunkah-config.json:ro,Z" \
      -v "${CHUNKAH_OUTPUT_DIR}:/run/out:Z" \
      "${CHUNKAH_REF}" \
      build \
      --verbose \
      --compressed \
      --max-layers 256 \
      --prune /sysroot/ \
      --label ostree.commit- --label ostree.final-diffid- \
      --config /chunkah-config.json \
      --output oci:/run/out/chunked

    CHUNKED_IMAGE="$(podman pull "oci:${CHUNKAH_OUTPUT_DIR}/chunked")"
    podman tag "${CHUNKED_IMAGE}" "${target_image}:${tag}"
    LAYERS="$(podman image inspect "${target_image}:${tag}" --format '{{ '{{len .RootFS.Layers}}' }}')"
    SIZE_MIB="$(( $(podman image inspect "${target_image}:${tag}" --format '{{ '{{.Size}}' }}') / 1048576 ))"
    MSG="Rechunk (chunkah): ${target_image}:${tag}, $(( $(date +%s) - STARTED )) s, ${LAYERS} layers, ${SIZE_MIB} MiB, ${CHUNKAH_REF}"
    echo "${MSG}"
    if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then echo "${MSG}" >> "${GITHUB_STEP_SUMMARY}"; fi

# Enable the git hooks of this repository (the pre-push secret scan needs gitleaks)
[group('Security')]
install-hooks:
    git config core.hooksPath githooks
    @echo "Git hooks enabled from githooks/. They need gitleaks (brew install gitleaks); a missing tool is reported and skipped"

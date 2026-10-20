#!/usr/bin/env bash
set -euo pipefail

# Moves every component pin in get-manifests.sh to the HEAD of the ODH branch
# named in the pin (<odh_branch>@<odh_commit>). Run get-manifests.sh afterwards
# to refresh the vendored copies (make update-manifest-shas does both).
#
# The RHDS commit follows only when it matched the ODH one, so a deliberately
# diverging RHDS pin is kept. When SUMMARY_FILE is set, a markdown table of the
# bumps with compare links is written there.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PINS_FILE="${SCRIPT_DIR}/get-manifests.sh"

# shellcheck source-path=SCRIPTDIR source=get-manifests.sh
source "${PINS_FILE}"

rows=()
mapfile -t component_names < <(printf '%s\n' "${!COMPONENTS[@]}" | sort)

for component_name in "${component_names[@]}"; do
    IFS='|' read -r repo_name src_path odh_ref rhds_commit <<< "${COMPONENTS[$component_name]}"

    if [[ "${odh_ref}" != *@* ]]; then
        echo "[ERROR] ${component_name} pin has no <odh_branch>@ prefix: ${odh_ref}" >&2
        exit 1
    fi
    branch="${odh_ref%@*}"
    odh_commit="${odh_ref##*@}"

    # A missing repo makes git prompt for credentials; fail instead.
    head_commit="$(GIT_TERMINAL_PROMPT=0 git ls-remote "https://github.com/opendatahub-io/${repo_name}" "refs/heads/${branch}" | cut -f1)"
    if [[ -z "${head_commit}" ]]; then
        echo "[ERROR] Could not resolve ${branch} of opendatahub-io/${repo_name}" >&2
        exit 1
    fi
    if [[ "${head_commit}" == "${odh_commit}" ]]; then
        echo "[${component_name}] Already at ${branch}@${odh_commit:0:7}"
        continue
    fi

    pin="${repo_name}|${src_path}|${branch}@${head_commit}"
    if [[ "${rhds_commit}" == "${odh_commit}" ]]; then
        pin+="|${head_commit}"
    elif [[ -n "${rhds_commit}" ]]; then
        pin+="|${rhds_commit}"
    fi

    # -i.bak works with both GNU and BSD sed and keeps the file mode.
    sed -i.bak "s#^\([[:space:]]*\[${component_name}\]=\).*#\1\"${pin}\"#" "${PINS_FILE}"
    rm -f "${PINS_FILE}.bak"
    if ! grep -qF "[${component_name}]=\"${pin}\"" "${PINS_FILE}"; then
        echo "[ERROR] Failed to rewrite the ${component_name} pin in ${PINS_FILE}" >&2
        exit 1
    fi

    echo "[${component_name}] ${branch}: ${odh_commit:0:7} -> ${head_commit:0:7}"
    rows+=("| ${component_name} | \`${branch}\` | [\`${odh_commit:0:7}...${head_commit:0:7}\`](https://github.com/opendatahub-io/${repo_name}/compare/${odh_commit}...${head_commit}) |")
done

if [[ -n "${SUMMARY_FILE:-}" && ${#rows[@]} -gt 0 ]]; then
    {
        echo "| Component | Branch | Changes |"
        echo "|---|---|---|"
        printf '%s\n' "${rows[@]}"
    } > "${SUMMARY_FILE}"
fi

#!/usr/bin/with-contenv bashio
# shellcheck shell=bash
set -euo pipefail

# Options are read straight from /data/options.json (written by the Supervisor) so startup
# does not depend on the Supervisor API being reachable.
OPTIONS=/data/options.json
option() {
    jq -r --arg key "$1" --arg default "${2:-}" \
        'if has($key) and .[$key] != null then (.[$key] | tostring) else $default end' "${OPTIONS}"
}
option_true() {
    [[ "$(option "$1" false)" == "true" ]]
}

bashio::log.level "$(option log_level info)"

TOKEN_HELP="Create an access token at https://ampcode.com/settings/security#access-token (it starts with sgamp_), paste it into the add-on's Configuration tab as 'Amp access token', save, and restart the add-on."

# A missing or wrong kind of token cannot fix itself, so say why once and stop cleanly
# (exit 0, so the watchdog does not restart the add-on into the same error).
stop_for_token() {
    bashio::log.fatal "$1"
    bashio::log.fatal "${TOKEN_HELP}"
    exit 0
}

AMP_API_KEY="$(option amp_api_key)"
case "${AMP_API_KEY}" in
    "")
        stop_for_token "No Amp access token is configured." ;;
    amp_pat_*)
        stop_for_token "The configured token is a scoped access token (amp_pat_...). Those only cover the HTTP API and Git; the runner needs a full access token." ;;
    sgamp_sa_*)
        bashio::log.warning "The configured token is a workspace service-account key: threads on this runner belong to the service account, not to you." ;;
    sgamp_*) ;;
    *)
        stop_for_token "The configured token does not start with sgamp_. Session tokens from 'amp login' expire within an hour and are rejected." ;;
esac

# Everything Amp writes (settings, account, logs, self-updated binary) lives under /data so it
# survives add-on restarts and updates.
export HOME=/data/home
export AMP_API_KEY
unset AMP_SKIP_UPDATE_CHECK

# One fixed runner ID, so restarts and add-on updates never leave a second runner behind.
RUNNER_ID=amp-ha
WORKSPACE=/data/workspace
TEMPLATE=/opt/workspace
AMP_BIN="${HOME}/.amp/bin/amp"
SETTINGS="${HOME}/.config/amp/settings.json"

mkdir -p "${HOME}/.amp/bin" "${HOME}/.config/amp" "${WORKSPACE}"
export PATH="${HOME}/.amp/bin:${WORKSPACE}/bin:${PATH}"

# ---------------------------------------------------------------------------
# Amp CLI binary. The copy in /data is the one that updates itself; the image's build is
# only a bootstrap for the first start (or a broken copy), so it never replaces a newer CLI.
# ---------------------------------------------------------------------------
if ! "${AMP_BIN}" --version >/dev/null 2>&1; then
    bashio::log.info "Installing the bundled Amp CLI $(cat /opt/amp/version) into ${AMP_BIN}"
    install -m 0755 /opt/amp/bin/amp "${AMP_BIN}"
fi
if result="$(timeout 300 amp update --porcelain 2>/dev/null | tail -n1)"; then
    bashio::log.info "Amp CLI update check: ${result}"
else
    bashio::log.warning "Could not update the Amp CLI now; the runner retries on its own every hour."
fi

# The runner's hourly self-update is on by default; make sure the settings never turn it off.
[[ -s "${SETTINGS}" ]] || echo '{}' > "${SETTINGS}"
if jq '.["amp.updates.mode"] = "auto" | .["amp.runner.autoUpdate.enabled"] = true' \
    "${SETTINGS}" > "${SETTINGS}.tmp" 2>/dev/null; then
    mv "${SETTINGS}.tmp" "${SETTINGS}"
else
    rm -f "${SETTINGS}.tmp"
    bashio::log.warning "${SETTINGS} is not plain JSON; check that it does not disable amp.updates.mode or amp.runner.autoUpdate.enabled."
fi

# ---------------------------------------------------------------------------
# Workspace: the directory the runner serves. bin/ is always restored from the add-on;
# AGENTS.md is refreshed unless you edited it; anything else you add is kept.
# ---------------------------------------------------------------------------
sync_template_file() {
    local rel="$1"
    local src="${TEMPLATE}/${rel}"
    local dst="${WORKSPACE}/${rel}"
    local stamp="${WORKSPACE}/.template-sha/${rel}.sha256"
    local new_sum
    new_sum="$(sha256sum "${src}" | cut -d' ' -f1)"

    if [[ "${rel}" != bin/* && -f "${dst}" && -f "${stamp}" ]]; then
        local old_sum current_sum
        old_sum="$(cat "${stamp}")"
        current_sum="$(sha256sum "${dst}" | cut -d' ' -f1)"
        if [[ "${current_sum}" != "${old_sum}" ]]; then
            bashio::log.notice "Keeping your edited ${rel} (add-on ships a newer version at ${TEMPLATE}/${rel})"
            return
        fi
    fi
    mkdir -p "$(dirname "${dst}")" "$(dirname "${stamp}")"
    cp "${src}" "${dst}"
    echo "${new_sum}" > "${stamp}"
}

while IFS= read -r -d '' file; do
    sync_template_file "${file#"${TEMPLATE}"/}"
done < <(find "${TEMPLATE}" -type f -print0)
chmod a+x "${WORKSPACE}"/bin/* 2>/dev/null || true

# A Git checkout makes the Changes pane work on ampcode.com and gives you history of what
# the agent wrote into the workspace.
if [[ ! -d "${WORKSPACE}/.git" ]]; then
    git -C "${WORKSPACE}" init -q -b main
    git -C "${WORKSPACE}" add -A
    git -C "${WORKSPACE}" -c user.name='Amp Runner' -c user.email='amp-runner@localhost' \
        commit -q -m 'Initial workspace' || true
fi
if [[ -z "$(git config --global --get user.name || true)" ]]; then
    git config --global user.name 'Amp Runner'
    git config --global user.email 'amp-runner@localhost'
fi
git config --global --add safe.directory '*'

# ---------------------------------------------------------------------------
# Runner flags
# ---------------------------------------------------------------------------
args=(--no-tui --runner-id "${RUNNER_ID}")
if [[ -d /homeassistant ]]; then
    args+=(--dir /homeassistant)
fi
if option_true remote_terminal; then
    args+=(--remote-control-terminal)
fi
if option_true amp_env; then
    args+=(--amp-env)
fi
if option_true share_runner; then
    bashio::log.warning "share_runner is on: every member of your Amp workspace can run threads on this machine."
    args+=(--share)
fi

cd "${WORKSPACE}"
bashio::log.info "Amp CLI $(amp --version 2>/dev/null | awk 'NR==1 {print $1}'), runner '${RUNNER_ID}'"
bashio::log.info "Workspace: ${WORKSPACE}; flags: ${args[*]}"

# Keep exactly one runner alive for as long as the add-on runs. Its hourly self-update
# installs into ${AMP_BIN} and restarts into the new version; if that leaves the new process
# running after the old one exits, wait for it instead of starting a second runner.
# A rejected token is retried hourly and quietly; other quick failures (no network at boot)
# back off up to 5 minutes.
RUN_LOG=/tmp/amp-runner.log
delay=5
token_rejected=false
while true; do
    while pgrep -f -- "--no-tui --runner-id ${RUNNER_ID}" >/dev/null; do
        sleep 30
    done
    bashio::log.info "Starting Amp runner '${RUNNER_ID}'"
    started=${SECONDS}
    status=0
    amp "${args[@]}" 2>&1 | tee "${RUN_LOG}" || status=$?

    if (( SECONDS - started < 120 )) \
        && grep -qiE 'permission-denied|Invalid or missing API key|not authorized|Access token expired|Session expired' "${RUN_LOG}"; then
        if [[ "${token_rejected}" == false ]]; then
            bashio::log.error "Amp rejected the configured access token (see the error above)."
            bashio::log.error "${TOKEN_HELP}"
            bashio::log.error "Retrying once an hour until then."
            token_rejected=true
        fi
        sleep 3600
        continue
    fi
    token_rejected=false

    if (( SECONDS - started > 120 )); then
        delay=5
    fi
    bashio::log.warning "Amp runner exited (status ${status}); restarting in ${delay}s"
    sleep "${delay}"
    if (( delay < 300 )); then
        delay=$(( delay * 2 ))
    fi
done

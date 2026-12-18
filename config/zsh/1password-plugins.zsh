# 1Password shell plugins for interactive local workstation sessions.
#
# Desktop approval prompts only appear on the local machine, so SSH sessions
# skip automatic wrapping rather than hanging on a remote prompt.
#
# Tailscale has no built-in `op` shell plugin (its CLI talks to tailscaled
# locally); store Tailscale API keys in fnox or inject them via `op run`.

if [[ -z "${SSH_CONNECTION:-}" ]] && command -v op >/dev/null 2>&1; then
    export OP_PLUGIN_ALIASES_SOURCED=1

    # Load any per-host plugins initialized via `op plugin init`.
    for _nomos_op_plugins in \
        "${XDG_CONFIG_HOME:-$HOME/.config}/op/plugins.sh" \
        "$HOME/.op/plugins.sh"; do
        if [[ -r "$_nomos_op_plugins" ]]; then
            source "$_nomos_op_plugins"
            break
        fi
    done
    unset _nomos_op_plugins

    # Pre-wire built-in 1Password shell plugins for cloud and API CLIs.
    # Avoid wrapping offline/OAuth-heavy CLIs (gh, cargo, npm, claude, codex)
    # by default; opt those in per host with `op plugin init <cli>`.
    for _nomos_op_cmd in \
        wrangler \
        vercel \
        aws \
        fly \
        flyctl \
        stripe \
        netlify \
        hcloud \
        doctl \
        sentry-cli \
        pulumi \
        tofu \
        upstash; do
        if ! alias "$_nomos_op_cmd" >/dev/null 2>&1; then
            alias "$_nomos_op_cmd"="op plugin run -- $_nomos_op_cmd"
        fi
    done
    unset _nomos_op_cmd
fi

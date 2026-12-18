#!/usr/bin/env zsh
# Behavioral tests for config/zsh/1password-plugins.zsh.
emulate -L zsh
setopt errexit nounset pipefail

local script_dir=${0:A:h}
local tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/xdg/op" "$tmp/home"
cat >"$tmp/bin/op" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$tmp/bin/op"

local -i pass=0 fail=0
assert_eq() {
    local name=$1 got=$2 want=$3
    if [[ $got == "$want" ]]; then
        ((++pass))
    else
        print -u2 -r -- "FAIL [$name]: got '$got', want '$want'"
        ((++fail))
    fi
}

# 1. Local shell with op present registers cloud CLI aliases and sources plugins.sh.
cat >"$tmp/xdg/op/plugins.sh" <<'EOF'
alias wrangler="op plugin run -- wrangler --custom"
alias gh="op plugin run -- gh"
EOF
local out
out=$(
    env -i HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/xdg" PATH="$tmp/bin:/usr/bin:/bin" \
        zsh -f -c "
            source ${(q)script_dir}/1password-plugins.zsh
            print -r -- \"SOURCED=\${OP_PLUGIN_ALIASES_SOURCED:-}\"
            print -r -- \"WRANGLER=\${aliases[wrangler]:-}\"
            print -r -- \"VERCEL=\${aliases[vercel]:-}\"
            print -r -- \"GH=\${aliases[gh]:-}\"
            print -r -- \"TAILSCALE=\${aliases[tailscale]:-}\"
        "
)
assert_eq "local op sets flag and aliases" "$out" $'SOURCED=1\nWRANGLER=op plugin run -- wrangler --custom\nVERCEL=op plugin run -- vercel\nGH=op plugin run -- gh\nTAILSCALE='

# 2. SSH session skips wrapping so remote shells never block on local GUI approval.
out=$(
    env -i HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/xdg" PATH="$tmp/bin:/usr/bin:/bin" \
        SSH_CONNECTION="10.0.0.1 12345 10.0.0.2 22" \
        zsh -f -c "
            source ${(q)script_dir}/1password-plugins.zsh
            print -r -- \"SOURCED=\${OP_PLUGIN_ALIASES_SOURCED:-}\"
            print -r -- \"VERCEL=\${aliases[vercel]:-}\"
        "
)
assert_eq "ssh session skips aliases" "$out" $'SOURCED=\nVERCEL='

# 3. Missing op skips cleanly.
out=$(
    env -i HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/xdg" PATH="/usr/bin:/bin" \
        zsh -f -c "
            unfunction op 2>/dev/null || true
            PATH=\"$tmp/empty\"
            source ${(q)script_dir}/1password-plugins.zsh
            print -r -- \"SOURCED=\${OP_PLUGIN_ALIASES_SOURCED:-}\"
            print -r -- \"VERCEL=\${aliases[vercel]:-}\"
        "
)
assert_eq "missing op skips aliases" "$out" $'SOURCED=\nVERCEL='

print -r -- "1password-plugins.test.zsh: $pass passed, $fail failed"
((fail == 0))

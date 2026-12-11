#!/usr/bin/env zsh
# Behavioral tests for config/zsh/lookup.zsh.
emulate -L zsh
setopt errexit nounset pipefail

local script_dir=${0:A:h}
source "$script_dir/lookup.zsh"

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

extract_str() {
    local -a reply
    _nomos_lookup_extract "$1"
    print -r -- "${(j: :)reply}"
}

# --- 1. Command and subcommand extraction ---
assert_eq "empty buffer" "$(extract_str '')" ""
assert_eq "whitespace only" "$(extract_str '   ')" ""
assert_eq "simple command" "$(extract_str 'rsync')" "rsync"
assert_eq "command with flags skips subcommand" "$(extract_str 'rsync -avz src/ dst/')" "rsync"
assert_eq "command with subcommand" "$(extract_str 'git rebase -i main')" "git rebase"
assert_eq "hyphenated subcommand" "$(extract_str 'git cherry-pick abc123')" "git cherry-pick"
assert_eq "dotted filename not treated as subcommand" "$(extract_str 'cat README.md')" "cat"
assert_eq "path normalized and lowercased" "$(extract_str '/Applications/Tailscale.app/Contents/MacOS/Tailscale serve status')" "tailscale serve"
assert_eq "env assignment and sudo option stripped" "$(extract_str 'FOO=1 sudo -u root launchctl kickstart -k')" "launchctl kickstart"
assert_eq "pipeline picks last command" "$(extract_str 'fd -e md | xargs rg -l foo')" "xargs rg"
assert_eq "compound list picks last command" "$(extract_str 'mise run check && git sp')" "git sp"
assert_eq "redirection before command skipped" "$(extract_str '< input.txt jq .keys')" "jq"

# --- 2. Lookup fallback chain (tldr subcommand -> tldr base -> man -> error) ---
local tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
cat >"$tmp/bin/tldr" <<'EOF'
#!/bin/sh
# Strip flags up to `--`
while [ $# -gt 0 ]; do
    case "$1" in
        --) shift; break ;;
        *) shift ;;
    esac
done
case "$*" in
    "emergency") echo "TLDR:emergency" ;;
    "git rebase") echo "TLDR:git-rebase" ;;
    "git") echo "TLDR:git" ;;
    *) exit 1 ;;
esac
EOF
cat >"$tmp/bin/man" <<'EOF'
#!/bin/sh
if [ "$1" = "-w" ]; then
    [ "$2" = "onlyman" ] && exit 0 || exit 1
fi
echo "MAN:$1"
EOF
chmod +x "$tmp/bin/tldr" "$tmp/bin/man"

local old_path=$PATH
PATH="$tmp/bin:/usr/bin:/bin"
rehash

assert_eq "empty opens emergency" "$(_nomos_lookup_show)" "TLDR:emergency"
assert_eq "subcommand match wins" "$(_nomos_lookup_show git rebase)" "TLDR:git-rebase"
assert_eq "missing subcommand falls back to base" "$(_nomos_lookup_show git unknown-sub)" "TLDR:git"
assert_eq "missing tldr falls back to man" "$(_nomos_lookup_show onlyman)" "MAN:onlyman"

local rc=0
_nomos_lookup_show nonexistent-cmd >/dev/null 2>&1 || rc=$?
assert_eq "missing both returns nonzero" "$rc" "1"

# hlp requires at least one argument
rc=0
hlp >/dev/null 2>&1 || rc=$?
assert_eq "hlp with no args returns 2" "$rc" "2"

PATH=$old_path

print -r -- "lookup.test.zsh: $pass passed, $fail failed"
(( fail == 0 ))

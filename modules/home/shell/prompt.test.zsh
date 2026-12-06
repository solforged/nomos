#!/usr/bin/env zsh
# High-signal behavioral tests for modules/home/shell/prompt.zsh.
emulate -L zsh
setopt errexit nounset pipefail

local script_dir=${0:A:h}
local prompt_file=$script_dir/prompt.zsh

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

assert_match() {
    local name=$1 got=$2 pat=$3
    if [[ $got == ${~pat} ]]; then
        ((++pass))
    else
        print -u2 -r -- "FAIL [$name]: '$got' did not match '$pat'"
        ((++fail))
    fi
}

local tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Hermetic Git and JJ identity inside temp directories.
export HOME=$tmp/home
mkdir -p "$HOME/src"
export XDG_CONFIG_HOME=$tmp/xdg
mkdir -p "$XDG_CONFIG_HOME/jj"
cat > "$XDG_CONFIG_HOME/jj/config.toml" <<'EOF'
[user]
name = "Test User"
email = "test@example.com"
EOF
export GIT_AUTHOR_NAME="Test User" GIT_AUTHOR_EMAIL="test@example.com"
export GIT_COMMITTER_NAME="Test User" GIT_COMMITTER_EMAIL="test@example.com"
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null

# Wait up to 2s in non-ZLE tests so workers finish deterministically.
export NOMOS_PROMPT_WAIT_CS=200
unset IN_NIX_SHELL DIRENV_DIR VIRTUAL_ENV VIRTUAL_ENV_PROMPT container SSH_CONNECTION SSH_TTY

source "$prompt_file"
# Zsh invokes preexec_functions before top-level script commands; clear it so
# our synthetic _nomos_prompt_started duration test is not overwritten.
preexec_functions=()

run_precmd() {
    setopt localoptions no_errexit
    local -i rc=${1:-0}
    () { return $rc; }
    _nomos_prompt_precmd
}

# --- 1. Non-repo basics, exit codes, signals, duration, env badges ---
cd "$HOME/src"
run_precmd 0
assert_eq "non-repo root empty" "${psvar[8]-}" ""
assert_eq "non-repo branch empty" "${psvar[1]-}" ""
assert_eq "exit 0 clears psvar[6]" "${psvar[6]-}" ""

run_precmd 42
assert_eq "exit 42" "${psvar[6]-}" "42"

run_precmd 130
assert_eq "signal INT" "${psvar[6]-}" "INT"

_nomos_prompt_started=$((EPOCHREALTIME - 1.2))
run_precmd 0
assert_eq "duration <2s hidden" "${psvar[2]-}" ""

_nomos_prompt_started=$((EPOCHREALTIME - 65.4))
run_precmd 0
assert_eq "duration 1m5s" "${psvar[2]-}" "1m5s"

IN_NIX_SHELL=impure VIRTUAL_ENV=/tmp/myvenv VIRTUAL_ENV_PROMPT="(custom) " run_precmd 0
assert_eq "nix impure" "${psvar[18]-}" "nix"
assert_eq "venv legacy strip" "${psvar[4]-}" "custom"
assert_eq "rprompt nix+venv" "${(%%)RPROMPT}" $'\e[34mnix\e[39m \e[34m(custom)\e[39m'

IN_NIX_SHELL=pure run_precmd 0
assert_eq "nix pure" "${psvar[18]-}" "nix:pure"

DIRENV_DIR="-$HOME/src" run_precmd 0
assert_eq "direnv non-nix" "${psvar[18]-}" "env"

# Read-only directory flag
mkdir -p "$tmp/ro_dir"
chmod 555 "$tmp/ro_dir"
cd "$tmp/ro_dir"
run_precmd 0
assert_eq "read-only flag" "${psvar[5]-}" "ro"
chmod 755 "$tmp/ro_dir"

# Container badge evaluated at source time
local container_prompt
container_prompt=$(container=podman zsh -f -c "source '$prompt_file'; print -r -- \"\$PROMPT\"")
assert_match "container badge" "$container_prompt" "*⬢*"

# --- 2. Git repo: path, dirty counts, ahead/behind, stash, worktree, safety ---
local remote=$tmp/remote.git
git init -q --bare "$remote"
local grepo=$HOME/src/demo
mkdir -p "$grepo/a/b/c"
cd "$grepo"
git init -q -b main
git remote add origin "$remote"
echo "v1" > f.txt
git add f.txt
git commit -q -m "init"
git push -q -u origin main

run_precmd 0
assert_eq "git root prefix" "${psvar[7]-}" "~/src/"
assert_eq "git root name" "${psvar[8]-}" "demo"
assert_eq "git root suffix" "${psvar[9]-}" ""
assert_eq "git branch" "${psvar[1]-}" "main"
assert_eq "git clean staged" "${psvar[13]-}" ""
assert_eq "git clean dirty" "${psvar[14]-}" ""
assert_eq "git clean untracked" "${psvar[15]-}" ""
assert_eq "git clean ab" "${psvar[17]-}" ""

# Deep subdir preserves repo root
cd "$grepo/a/b/c"
run_precmd 0
assert_eq "git deep root" "${psvar[8]-}" "demo"
assert_eq "git deep suffix" "${psvar[9]-}" "/…/b/c"

# Inside .git/ does not error and clears dirty counts
cd "$grepo/.git"
run_precmd 0
assert_eq "inside .git branch" "${psvar[1]-}" "main"
assert_eq "inside .git no dirty" "${psvar[14]-}" ""

# Staged + modified (MM on same file counts both) + untracked
cd "$grepo"
echo "v2" >> f.txt
git add f.txt
echo "v3" >> f.txt
echo "new" > u.txt
run_precmd 0
assert_eq "git staged +1" "${psvar[13]-}" "+1"
assert_eq "git dirty !1" "${psvar[14]-}" "!1"
assert_eq "git untracked ?1" "${psvar[15]-}" "?1"

# Stash indicator (zero-subprocess stat) and cleanup after pop
rm -f u.txt
git stash -q
run_precmd 0
assert_eq "git stash present" "${psvar[16]-}" "≡"
assert_eq "git clean after stash" "${psvar[14]-}" ""
git stash pop -q
run_precmd 0
assert_eq "git stash cleared" "${psvar[16]-}" ""

# Ahead / behind against bare remote
git commit -q -am "ahead1"
run_precmd 0
assert_eq "git ahead ⇡1" "${psvar[17]-}" "⇡1"

# Linked worktree shares commondir stash and resolves branch
local wt=$tmp/wt
git worktree add -q -b topic "$wt"
echo "s" >> f.txt
git stash -q
cd "$wt"
run_precmd 0
assert_eq "worktree branch" "${psvar[1]-}" "topic"
assert_eq "worktree shared stash" "${psvar[16]-}" "≡"
cd "$grepo"
git stash drop -q

# Merge conflict + MERGING state
git checkout -q -b side HEAD~1
echo "side" > f.txt
git commit -q -am "side"
git merge --no-edit main >/dev/null 2>&1 || true
run_precmd 0
assert_eq "git merging state" "${psvar[3]-}" "MERGING"
assert_eq "git conflict =1" "${psvar[12]-}" "=1"
git merge --abort

# Untrusted branch name must stay literal (no command substitution)
git checkout -q -b '$(touch${IFS}'"$tmp"'/pwned)'
run_precmd 0
local expanded=${(%%)PROMPT}
assert_eq "branch literal no exec" "$([[ -e $tmp/pwned ]] && echo bad || echo ok)" "ok"
assert_eq "branch text preserved" "$([[ $expanded == *'$(touch'* ]] && echo yes || echo no)" "yes"

# Closing async fds must never redirect the shell's own stderr to /dev/null
local err_check
err_check=$( { print -u2 -r -- "stderr-ok"; } 2>&1 )
assert_eq "stderr intact after precmd" "$err_check" "stderr-ok"

# --- 3. Colocated JJ repo: change ID, bookmark, live read-only git, cache, conflict ---
local jjcolo=$HOME/src/jjcolo
mkdir -p "$jjcolo"
cd "$jjcolo"
git init -q -b main
echo "base" > file.txt
git add file.txt
git commit -q -m "base"
jj git init --colocate --quiet .

local op_before=$(ls .jj/repo/op_heads/heads)
echo "unsnapshotted" >> file.txt
echo "brandnew" > fresh.txt
run_precmd 0
local op_after=$(ls .jj/repo/op_heads/heads)
assert_eq "colocated jj read-only op_head unchanged" "$op_after" "$op_before"
assert_match "colocated jj prefix non-empty" "${psvar[1]-}" "?*"
assert_match "colocated jj tail non-empty" "${psvar[10]-}" "?*"
assert_eq "colocated jj ancestor bookmark" "${psvar[11]-}" "main~"
assert_eq "colocated jj live modified !1" "${psvar[14]-}" "!1"
assert_eq "colocated jj live untracked ?1" "${psvar[15]-}" "?1"

# Cache hit avoids calling jj (verify with a failing jj shim on unchanged op_head)
local saved_path=$PATH
local fakebin=$tmp/fakejj
mkdir -p "$fakebin"
cat > "$fakebin/jj" <<EOF
#!/bin/sh
touch "$tmp/jj_called"
exit 1
EOF
chmod +x "$fakebin/jj"
local cached_prefix=${psvar[1]}
local cached_op=$_nomos_prompt_jj_op
PATH="$fakebin:$saved_path"
rehash
run_precmd 0
PATH="$saved_path"
rehash
assert_eq "colocated jj cache hit skips jj exec" "$([[ -e $tmp/jj_called ]] && echo called || echo skipped)" "skipped"
assert_eq "colocated jj cache op stable" "$_nomos_prompt_jj_op" "$cached_op"
assert_eq "colocated jj cached prefix kept" "${psvar[1]-}" "$cached_prefix"

# Direct bookmark on @ drops trailing ~
rm -f fresh.txt
jj bookmark set main -r @ --quiet >/dev/null 2>&1 || jj bookmark set main -r @ >/dev/null 2>&1
run_precmd 0
assert_eq "colocated jj direct bookmark" "${psvar[11]-}" "main"

# Secondary JJ workspace gets its own cache key and @ change ID
local jjws2=$tmp/jjws2
jj workspace add "$jjws2" >/dev/null 2>&1
cd "$jjws2"
run_precmd 0
assert_eq "jj ws2 root name" "${psvar[8]-}" "jjws2"
assert_match "jj ws2 own change id" "${psvar[1]-}${psvar[10]-}" "?*"
assert_match "jj ws2 distinct cache op" "$_nomos_prompt_jj_op" "*jjws2:*"

# JJ conflict sets CONFLICT and resolving clears it cleanly
cd "$jjcolo"
jj new main -m "b1" >/dev/null 2>&1
echo "one" > file.txt
local rev_b1=$(jj log --no-graph -r @ -T 'change_id.short(8)')
jj new main -m "b2" >/dev/null 2>&1
echo "two" > file.txt
jj rebase -r @ -d "$rev_b1" >/dev/null 2>&1 || true
run_precmd 0
assert_eq "jj conflict badge" "${psvar[3]-}" "CONFLICT"
echo "resolved" > file.txt
jj status >/dev/null 2>&1
run_precmd 0
assert_eq "jj conflict cleared" "${psvar[3]-}" ""

# --- 4. Non-colocated JJ repo ---
local jjpure=$HOME/src/jjpure
mkdir -p "$jjpure"
cd "$jjpure"
jj git init --no-colocate --quiet .
echo "alpha" > a.txt
jj status >/dev/null 2>&1
local pure_op_before=$(ls .jj/repo/op_heads/heads)
echo "beta" > b.txt
run_precmd 0
local pure_op_after=$(ls .jj/repo/op_heads/heads)
assert_eq "non-colocated jj read-only by default" "$pure_op_after" "$pure_op_before"
assert_eq "non-colocated jj snapshotted count ~1" "${psvar[14]-}" "~1"

# --- 5. Stale request rejection & async callback pipe read ---
local cur_req=$_nomos_prompt_req
local us=$'\x1f'
if _nomos_prompt_apply_async "$((cur_req - 1))${us}=9${us}+9${us}!9${us}?9${us}⇡9${us}${us}${us}${us}${us}."; then
    print -u2 -r -- "FAIL [stale req]: accepted outdated request id"
    ((++fail))
else
    ((++pass))
fi
assert_eq "stale req did not overwrite psvar[12]" "${psvar[12]-}" ""

# Verify _nomos_prompt_async_cb reads data even when signaled with 'hup' (macOS POLLIN|POLLHUP)
((++_nomos_prompt_req))
psvar[19]=1
local -i test_fd=0
exec {test_fd}< <(print -r -- "${_nomos_prompt_req}${us}${us}+3${us}!2${us}${us}⇡1${us}${us}${us}${us}${us}.")
_nomos_prompt_fd=$test_fd
_nomos_prompt_async_cb "$test_fd" hup
assert_eq "async cb hup staged" "${psvar[13]-}" "+3"
assert_eq "async cb hup dirty" "${psvar[14]-}" "!2"
assert_eq "async cb hup ahead" "${psvar[17]-}" "⇡1"
assert_eq "async cb clears stale flag" "${psvar[19]-}" ""
assert_eq "async cb clears fd tracker" "$_nomos_prompt_fd" "0"

print -r -- "prompt.test.zsh: $pass passed, $fail failed"
((fail == 0))

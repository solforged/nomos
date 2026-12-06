# A Starship-inspired prompt with no subprocesses in the common case.
# psvar inserts literal text after prompt expansion, even with PROMPT_SUBST on:
# 1 branch, 2 duration, 3 Git operation, 4 virtualenv, 5 read-only, 6 signal.
zmodload zsh/system 2>/dev/null || return 0

_nomos_prompt_read_git_file() {
    local -i bytes
    # Bound the read even if a repository supplies a malformed metadata file.
    [[ -f $1 ]] && sysread -s 4097 -c bytes REPLY 2>/dev/null <"$1" && ((bytes < 4097)) || return 1
    REPLY=${${REPLY%%$'\n'*}%$'\r'}
}

_nomos_prompt_git_cli() {
    local head
    if head=$(command git symbolic-ref --quiet HEAD 2>/dev/null); then
        psvar[1]=${(V)${head#refs/heads/}}
    elif (($? == 1)) && head=$(command git rev-parse --short=7 HEAD 2>/dev/null); then
        psvar[1]=@$head
    fi
}

# $1 is the worktree's own Git directory, where Git keeps the files of an
# operation in progress. Checked in the order `git status` uses; a rebase also
# names the branch being rebased instead of the detached commit.
_nomos_prompt_git_state() {
    local g=$1 state dir step total REPLY
    if [[ -d $g/rebase-apply ]]; then
        dir=$g/rebase-apply step=next total=last
        if [[ -f $dir/rebasing ]]; then
            state=REBASING
        elif [[ -f $dir/applying ]]; then
            state=AM
        else
            state=AM/REBASE
        fi
    elif [[ -d $g/rebase-merge ]]; then
        dir=$g/rebase-merge step=msgnum total=end state=REBASING
    elif [[ -f $g/CHERRY_PICK_HEAD ]]; then
        state=CHERRY-PICKING
    elif [[ -f $g/MERGE_HEAD ]]; then
        state=MERGING
    elif [[ -f $g/BISECT_LOG ]]; then
        state=BISECTING
    elif [[ -f $g/REVERT_HEAD ]]; then
        state=REVERTING
    elif [[ -f $g/sequencer/todo ]] && IFS= read -r REPLY <"$g/sequencer/todo" 2>/dev/null &&
        [[ $REPLY == (p|pick|revert)' '* ]]; then
        # A series of picks or reverts stays in progress between its commits.
        [[ $REPLY == revert* ]] && state=REVERTING || state=CHERRY-PICKING
    else
        return 0
    fi
    if [[ -n $dir ]]; then
        if _nomos_prompt_read_git_file "$dir/$step" && [[ $REPLY == <-> ]]; then
            step=$REPLY
            if _nomos_prompt_read_git_file "$dir/$total" && [[ $REPLY == <-> ]]; then
                state+=" $step/$REPLY"
            fi
        fi
        if [[ $state == REBASING* ]] && _nomos_prompt_read_git_file "$dir/head-name" && [[ $REPLY == refs/heads/?* ]]; then
            psvar[1]=${(V)REPLY#refs/heads/}
        fi
    fi
    psvar[3]=$state
}

_nomos_prompt_git() {
    # Defer to Git when its discovery settings override the usual layout.
    if [[ -n ${GIT_DIR-}${GIT_COMMON_DIR-}${GIT_WORK_TREE-}${GIT_OBJECT_DIRECTORY-}${GIT_CEILING_DIRECTORIES-}${GIT_DISCOVERY_ACROSS_FILESYSTEM-} ]]; then
        _nomos_prompt_git_cli
        local g
        if g=$(command git rev-parse --absolute-git-dir 2>/dev/null); then
            _nomos_prompt_git_state "$g"
        fi
        return 0
    fi

    local dir=${PWD:A} gitdir REPLY
    while true; do
        gitdir=${dir%/}/.git
        if [[ -d $gitdir ]]; then
            [[ -d $gitdir/objects || -f $gitdir/commondir ]] && break
        elif [[ -f $gitdir ]]; then
            # Linked worktrees, submodules and --separate-git-dir use a pointer.
            _nomos_prompt_read_git_file "$gitdir" || return 0
            [[ $REPLY == 'gitdir: '?* ]] || return 0
            gitdir=${REPLY#gitdir: }
            [[ $gitdir == /* ]] || gitdir=$dir/$gitdir
            [[ -d $gitdir/objects || -f $gitdir/commondir ]] || return 0
            break
        fi
        [[ $dir != / ]] || return 0
        dir=${dir:h}
    done

    if [[ -L $gitdir/HEAD ]]; then
        _nomos_prompt_git_cli
    elif _nomos_prompt_read_git_file "$gitdir/HEAD"; then
        if [[ $REPLY == 'ref: refs/heads/.invalid' ]]; then
            # Reftable stores the real HEAD outside this placeholder file.
            _nomos_prompt_git_cli
        elif [[ $REPLY == 'ref: refs/heads/'?* ]]; then
            psvar[1]=${(V)${REPLY#ref: refs/heads/}}
        elif ((${#REPLY} == 40 || ${#REPLY} == 64)) && [[ $REPLY != *[^[:xdigit:]]* ]]; then
            psvar[1]=@${REPLY[1,7]}
        fi
    fi
    _nomos_prompt_git_state "$gitdir"
    return 0
}

typeset -F _nomos_prompt_started=0

_nomos_prompt_preexec() {
    _nomos_prompt_started=$EPOCHREALTIME
}

_nomos_prompt_precmd() {
    # Every precmd hook sees the command's status, whatever ran before it.
    local -i code=$?
    emulate -L zsh
    local -i elapsed=0
    local venv
    psvar=()
    if ((_nomos_prompt_started > 0)); then
        elapsed=$((EPOCHREALTIME - _nomos_prompt_started))
        _nomos_prompt_started=0
    fi
    if ((elapsed >= 60)); then
        psvar[2]="$((elapsed / 60))m$((elapsed % 60))s"
    elif ((elapsed >= 2)); then
        psvar[2]="${elapsed}s"
    fi
    if ((code > 128)) && [[ ${signals[code - 127]-} == [A-Z]* && ${signals[code - 127]} != (ZERR|DEBUG) ]]; then
        psvar[6]=${signals[code - 127]}
    fi
    [[ -w $PWD ]] || psvar[5]=ro
    if [[ -n ${VIRTUAL_ENV-} ]]; then
        # Python 3.12 and later set the bare name, older versions `(name) `.
        venv=${VIRTUAL_ENV_PROMPT:-${VIRTUAL_ENV:t}}
        [[ $venv == \(*\)\  ]] && venv=${venv[2,-3]}
        psvar[4]=${(V)venv}
    fi
    _nomos_prompt_git
}

autoload -Uz add-zsh-hook
if zmodload zsh/datetime 2>/dev/null; then
    add-zsh-hook preexec _nomos_prompt_preexec
fi
add-zsh-hook precmd _nomos_prompt_precmd

# The prompt shows the virtualenv; keep `activate` from prefixing PROMPT too.
export VIRTUAL_ENV_DISABLE_PROMPT=1

# Let zsh render directory names, background jobs and the last command's status
# itself.
if [[ -n ${SSH_CONNECTION-}${SSH_TTY-} ]]; then
    PROMPT='%F{yellow}%n@%m%f '
else
    PROMPT='%(!.%F{yellow}%n@%m%f .)'
fi
PROMPT+='%F{cyan}%3~%f%5(V. %F{red}%5v%f.)'
PROMPT+='%1(V. %F{magenta}%40>…>%1v%>>%f.)%3(V. %F{red}%3v%f.)'
PROMPT+='%4(V. %F{blue}(%20>…>%4v%>>%)%f.)%2(V. %F{yellow}%2v%f.)%(1j. %F{blue}✦%j%f.)'
# A signal's name replaces its exit code: INT rather than 130.
PROMPT+=' %(?.%F{green}.%F{red}%6(V.%6v.%?) )%(!.#.❯)%f '

# A Starship-inspired Zsh prompt: zero subprocesses outside repos, bounded
# async Git/JJ status inside repos so ZLE never stalls and never mutates repos.
#
# psvar inserts literal text after prompt expansion, even with PROMPT_SUBST on:
#  1 Git branch/@sha or JJ change prefix  11 JJ bookmark(s)
#  2 command duration (>= 2s)             12 VCS conflicts (=N)
#  3 VCS op/alert (REBASING, CONFLICT)    13 VCS staged (+N)
#  4 Python virtualenv                    14 VCS modified (!N or ~N)
#  5 read-only flag (ro)                  15 VCS untracked (?N)
#  6 exit code or signal name             16 Git stash (≡)
#  7 repo parent path prefix              17 Git ahead/behind (⇡N⇣M)
#  8 bold repo root name                  18 Nix devShell / direnv badge
#  9 repo-relative path suffix            19 stale flag (1 while refreshing)
# 10 JJ change_id dimmed tail
zmodload zsh/system 2>/dev/null || return 0

typeset -gi _nomos_prompt_has_datetime=0 _nomos_prompt_has_zselect=0
typeset -gi _nomos_prompt_osc133=0 _nomos_prompt_cmd_ran=0 _nomos_prompt_shown=0
typeset -gi _nomos_prompt_req=0 _nomos_prompt_fd=0 _nomos_prompt_pid=0
typeset -gF _nomos_prompt_started=0
typeset -g  _nomos_prompt_last_root= _nomos_prompt_jj_op= _nomos_prompt_jj_pending= _nomos_prompt_git_op=
typeset -ga _nomos_prompt_last_vcs=() _nomos_prompt_jj_val=()

zmodload zsh/datetime 2>/dev/null && _nomos_prompt_has_datetime=1
zmodload zsh/zselect 2>/dev/null && _nomos_prompt_has_zselect=1
[[ -o interactive && -t 1 && -z ${GHOSTTY_SHELL_FEATURES-} && ${TERM:-dumb} != dumb ]] && _nomos_prompt_osc133=1

_nomos_prompt_read_file() {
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

# $1 is the worktree's own Git directory, where Git keeps operation-in-progress
# files. Checked in the order `git status` uses; a rebase also names the branch
# being rebased instead of the detached commit.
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
        [[ $REPLY == revert* ]] && state=REVERTING || state=CHERRY-PICKING
    else
        return 0
    fi
    if [[ -n $dir ]]; then
        if _nomos_prompt_read_file "$dir/$step" && [[ $REPLY == <-> ]]; then
            step=$REPLY
            if _nomos_prompt_read_file "$dir/$total" && [[ $REPLY == <-> ]]; then
                state+=" $step/$REPLY"
            fi
        fi
        if [[ $state == REBASING* ]] && _nomos_prompt_read_file "$dir/head-name" && [[ $REPLY == refs/heads/?* ]]; then
            psvar[1]=${(V)REPLY#refs/heads/}
        fi
    fi
    psvar[3]=$state
}

# Populate synchronous Git operation state and stash marker (handling worktree
# commondir). Returns 0 if $2 (PWD:A) is outside $1 so `git status` is valid.
_nomos_prompt_git_meta() {
    local g=$1 pwd_real=$2 commondir=$1 g_real=${1:A} REPLY
    _nomos_prompt_git_state "$g"
    _nomos_prompt_git_op=${psvar[3]-}
    if _nomos_prompt_read_file "$g/commondir" && [[ -n $REPLY ]]; then
        [[ $REPLY == /* ]] && commondir=$REPLY || commondir=$g/$REPLY
    fi
    [[ -s $commondir/logs/refs/stash ]] && psvar[16]='≡'
    [[ $pwd_real != $g_real && $pwd_real != $g_real/* ]]
}

_nomos_prompt_git_head() {
    local gitdir=$1 REPLY
    if [[ -L $gitdir/HEAD ]]; then
        _nomos_prompt_git_cli
    elif _nomos_prompt_read_file "$gitdir/HEAD"; then
        if [[ $REPLY == 'ref: refs/heads/.invalid' ]]; then
            _nomos_prompt_git_cli
        elif [[ $REPLY == 'ref: refs/heads/'?* ]]; then
            psvar[1]=${(V)${REPLY#ref: refs/heads/}}
        elif ((${#REPLY} == 40 || ${#REPLY} == 64)) && [[ $REPLY != *[^[:xdigit:]]* ]]; then
            psvar[1]=@${REPLY[1,7]}
        fi
    fi
}

_nomos_prompt_set_dir() {
    local root=$1 pwd_real=$2 home_real=${HOME:A} parent rel
    [[ -n $root && $root != / ]] || return 0
    if [[ $pwd_real == $root ]]; then
        psvar[8]=${(V)root:t}
        parent=${root:h}
        if [[ -n $home_real && $home_real != / ]]; then
            [[ $parent == $home_real ]] && parent='~'
            [[ $parent == $home_real/* ]] && parent="~/${parent#$home_real/}"
        fi
        if [[ $parent == / ]]; then
            psvar[7]=/
        elif [[ $parent == '~' || ${parent#'~/'} != */* || ${parent#/} != */* ]]; then
            psvar[7]="${(V)parent}/"
        else
            psvar[7]="…/${(V)parent:t}/"
        fi
    elif [[ $pwd_real == $root/* ]]; then
        psvar[8]=${(V)root:t}
        rel=${pwd_real#$root/}
        [[ $rel != */*/* ]] && psvar[9]="/${(V)rel}" || psvar[9]="/…/${(V)${rel:h:t}}/${(V)rel:t}"
    fi
}

_nomos_prompt_resolve_gitdir() {
    local g=${1%/}/.git
    if [[ -d $g ]]; then
        [[ -d $g/objects || -f $g/commondir ]] || return 1
    elif [[ -f $g ]] && _nomos_prompt_read_file "$g" && [[ $REPLY == 'gitdir: '?* ]]; then
        g=${REPLY#gitdir: }
        [[ $g == /* ]] || g=$1/$g
        [[ -d $g/objects || -f $g/commondir ]] || return 1
    else
        return 1
    fi
    REPLY=$g
}

_nomos_prompt_resolve_jj() {
    local j=${1%/}/.jj/repo
    if [[ -f $j ]] && _nomos_prompt_read_file "$j" && [[ -n $REPLY ]]; then
        [[ $REPLY == /* ]] && j=$REPLY || j=${1%/}/.jj/$REPLY
    fi
    [[ -d $j ]] || return 1
    REPLY=$j
}

_nomos_prompt_set_jj() {
    psvar[1]=${(V)1} psvar[10]=${(V)2} psvar[11]=${(V)3} psvar[3]=${(V)${4:-$_nomos_prompt_git_op}}
}

_nomos_prompt_async_cancel() {
    local -i fd=$_nomos_prompt_fd pid=$_nomos_prompt_pid
    _nomos_prompt_fd=0 _nomos_prompt_pid=0 _nomos_prompt_jj_pending=
    if ((fd > 0)); then
        [[ -o zle ]] && zle -F "$fd" 2>/dev/null
        { exec {fd}<&-; } 2>/dev/null
    fi
    if ((pid > 0)); then
        kill -TERM "$pid" 2>/dev/null
    fi
    return 0
}

# Read-only async worker (job: git | jj-git | jj+git | jj).
# Emits its PID on line 1, then one atomic \x1f-delimited summary line:
#   req conflict staged dirty untracked ab jj_prefix jj_tail jj_bm jj_state .
_nomos_prompt_vcs_worker() {
    emulate -L zsh
    setopt no_monitor no_notify
    local req=$1 job=$2 us=$'\x1f'
    print -r -- "$sysparams[pid]"

    local -i gfd=0 jfd=0 gpid=0 jpid=0
    if [[ $job == *git* ]]; then
        local -a git_args=(--no-optional-locks status --porcelain=v2)
        [[ $job == git ]] && git_args+=(--branch)
        exec {gfd}< <(print -r -- "$sysparams[pid]"; exec command git "${git_args[@]}" 2>/dev/null)
        IFS= read -r -u "$gfd" gpid 2>/dev/null
    fi
    if [[ $job == (jj|jj+git) ]]; then
        local jj_tmpl='if(current_working_copy,"@","B") ++ "\x1f" ++ change_id.shortest() ++ "\x1f" ++ change_id.short(8) ++ "\x1f" ++ bookmarks.join(",") ++ "\x1f" ++ separate(" ",if(conflict,"CONFLICT"),if(divergent,"DIVERGENT"),if(hidden,"HIDDEN")) ++ "\x1f" ++ if(current_working_copy,if(empty,"0",diff.files().len()),"") ++ "\n"'
        exec {jfd}< <(print -r -- "$sysparams[pid]"; exec command jj --ignore-working-copy --no-pager --color=never log --no-graph -r '@ | heads(::@ & bookmarks())' -T "$jj_tmpl" 2>/dev/null)
        IFS= read -r -u "$jfd" jpid 2>/dev/null
    fi
    trap '((gpid > 0)) && kill -TERM $gpid 2>/dev/null; ((jpid > 0)) && kill -TERM $jpid 2>/dev/null; exit 0' TERM INT

    local -i conflict=0 staged=0 dirty=0 untracked=0 ahead=0 behind=0
    local line ab= ab_raw
    if ((gfd > 0)); then
        while IFS= read -r -u "$gfd" line; do
            case $line in
                '# branch.ab '*)
                    ab_raw=${line#'# branch.ab '}
                    ahead=${${ab_raw%% *}#+} behind=${${ab_raw##* }#-}
                    ;;
                [12]' '*)
                    [[ ${line[3]} != . ]] && ((staged++))
                    [[ ${line[4]} != . ]] && ((dirty++))
                    ;;
                'u '*) ((conflict++)) ;;
                '? '*) ((untracked++)) ;;
            esac
        done
        { exec {gfd}<&-; } 2>/dev/null
        ((ahead > 0)) && ab+="⇡$ahead"
        ((behind > 0)) && ab+="⇣$behind"
    fi

    local jj_prefix= jj_tail= jj_bm= jj_anc_bm= jj_state= jj_files=
    local kind short s8 bm state files
    if ((jfd > 0)); then
        while IFS=$us read -r -u "$jfd" kind short s8 bm state files; do
            if [[ $kind == @ ]]; then
                jj_prefix=$short jj_bm=$bm jj_state=$state jj_files=$files
                [[ $s8 == ${short}* ]] && jj_tail=${s8#$short}
            elif [[ $kind == B && -n $bm && ,$jj_anc_bm, != *,$bm,* ]]; then
                jj_anc_bm+=${jj_anc_bm:+,}$bm
            fi
        done
        { exec {jfd}<&-; } 2>/dev/null
        [[ -z $jj_bm && -n $jj_anc_bm ]] && jj_bm="${jj_anc_bm}~"
    fi

    local c_s= s_s= d_s= u_s=
    ((conflict > 0)) && c_s="=$conflict"
    ((staged > 0)) && s_s="+$staged"
    ((dirty > 0)) && d_s="!$dirty"
    ((untracked > 0)) && u_s="?$untracked"
    [[ $job == jj && -n $jj_prefix && $jj_files == <1-> ]] && d_s="~$jj_files"
    jj_bm=${jj_bm//$us/}
    print -r -- "$req$us$c_s$us$s_s$us$d_s$us$u_s$us$ab$us$jj_prefix$us$jj_tail$us$jj_bm$us$jj_state$us."
}

_nomos_prompt_apply_async() {
    local us=$'\x1f' req c_s s_s d_s u_s ab jj_prefix jj_tail jj_bm jj_state _end
    IFS=$us read -r req c_s s_s d_s u_s ab jj_prefix jj_tail jj_bm jj_state _end <<< "$1"
    [[ $req == $_nomos_prompt_req ]] || return 1

    psvar[12]=$c_s psvar[13]=$s_s psvar[14]=$d_s psvar[15]=$u_s psvar[17]=$ab psvar[19]=
    _nomos_prompt_last_vcs=("$c_s" "$s_s" "$d_s" "$u_s" "$ab")
    if [[ -n $jj_prefix ]]; then
        if [[ -n $_nomos_prompt_jj_pending ]]; then
            _nomos_prompt_jj_op=$_nomos_prompt_jj_pending
            _nomos_prompt_jj_val=("$jj_prefix" "$jj_tail" "$jj_bm" "$jj_state" "$d_s")
        fi
        _nomos_prompt_set_jj "$jj_prefix" "$jj_tail" "$jj_bm" "$jj_state"
    fi
    _nomos_prompt_jj_pending=
    return 0
}

_nomos_prompt_finish_async() {
    local -i fd=$1
    local ev=${2-} line=
    # Always read unless invalid: macOS delivers POLLIN and POLLHUP together.
    [[ $ev != nval ]] && IFS= read -r -u "$fd" line 2>/dev/null
    [[ -o zle ]] && zle -F "$fd" 2>/dev/null
    { exec {fd}<&-; } 2>/dev/null
    if ((fd == _nomos_prompt_fd)); then
        _nomos_prompt_fd=0 _nomos_prompt_pid=0
    fi
    if [[ -n $line ]]; then
        _nomos_prompt_apply_async "$line"
        return $?
    elif [[ -n ${psvar[19]-} ]]; then
        psvar[19]=
        return 0
    fi
    return 1
}

_nomos_prompt_async_cb() {
    emulate -L zsh
    if _nomos_prompt_finish_async "$1" "$2" && zle; then
        zle reset-prompt
    fi
    return 0
}

_nomos_prompt_launch_async() {
    local job=$1 jj_op=$2 repo_root=$3
    setopt localoptions no_monitor no_notify
    ((++_nomos_prompt_req))

    if [[ -n $repo_root && $repo_root == $_nomos_prompt_last_root && ${#_nomos_prompt_last_vcs} -ge 5 ]]; then
        psvar[12]=${_nomos_prompt_last_vcs[1]} psvar[13]=${_nomos_prompt_last_vcs[2]}
        psvar[14]=${_nomos_prompt_last_vcs[3]} psvar[15]=${_nomos_prompt_last_vcs[4]}
        psvar[17]=${_nomos_prompt_last_vcs[5]} psvar[19]=1
    fi
    _nomos_prompt_last_root=$repo_root _nomos_prompt_jj_pending=$jj_op

    local -i fd=0 pid=0 wait_cs=${NOMOS_PROMPT_WAIT_CS:-1}
    exec {fd}< <(_nomos_prompt_vcs_worker "$_nomos_prompt_req" "$job")
    if ! IFS= read -r -u "$fd" pid 2>/dev/null; then
        { exec {fd}<&-; } 2>/dev/null
        psvar[19]= _nomos_prompt_jj_pending=
        return 0
    fi
    _nomos_prompt_fd=$fd _nomos_prompt_pid=$pid

    # Bounded grace wait (default 10 ms): small repos paint on frame 1; large
    # repos fall through immediately to zle -F async.
    if ((_nomos_prompt_has_zselect && wait_cs > 0)) && zselect -t "$wait_cs" -r "$fd" 2>/dev/null; then
        _nomos_prompt_finish_async "$fd" || true
    elif [[ -o zle ]]; then
        zle -F "$fd" _nomos_prompt_async_cb
    else
        _nomos_prompt_async_cancel
        psvar[19]=
    fi
    return 0
}

_nomos_prompt_vcs() {
    local pwd_real=${PWD:A} REPLY
    _nomos_prompt_git_op=

    if [[ -n ${GIT_DIR-}${GIT_COMMON_DIR-}${GIT_WORK_TREE-}${GIT_OBJECT_DIRECTORY-}${GIT_CEILING_DIRECTORIES-}${GIT_DISCOVERY_ACROSS_FILESYSTEM-} ]]; then
        _nomos_prompt_git_cli
        local g
        if g=$(command git rev-parse --absolute-git-dir 2>/dev/null); then
            _nomos_prompt_git_meta "$g" "$pwd_real" && _nomos_prompt_launch_async git "" "$g"
        else
            _nomos_prompt_last_root= _nomos_prompt_last_vcs=()
        fi
        return 0
    fi

    # Single upward walk locating the closest JJ or Git repository root.
    local dir=$pwd_real vcs= repo_root= jj_repo= gitdir=
    while true; do
        if (( $+commands[jj] )) && _nomos_prompt_resolve_jj "$dir"; then
            vcs=jj repo_root=$dir jj_repo=$REPLY
            _nomos_prompt_resolve_gitdir "$dir" && gitdir=$REPLY
            break
        elif _nomos_prompt_resolve_gitdir "$dir"; then
            vcs=git repo_root=$dir gitdir=$REPLY
            break
        fi
        [[ $dir != / ]] || break
        dir=${dir:h}
    done

    if [[ -z $vcs ]]; then
        _nomos_prompt_last_root= _nomos_prompt_last_vcs=()
        return 0
    fi

    _nomos_prompt_set_dir "$repo_root" "$pwd_real"

    if [[ $vcs == git ]]; then
        _nomos_prompt_git_head "$gitdir"
        if _nomos_prompt_git_meta "$gitdir" "$pwd_real"; then
            _nomos_prompt_launch_async git "" "$repo_root"
        fi
        return 0
    fi

    # Jujutsu repository: cache read-only metadata by workspace root + op head.
    local -a ops=($jj_repo/op_heads/heads/*(N:t))
    local op_id="$repo_root:${(j:,:)ops}"
    local -i can_git=0 jj_hit=0
    [[ -n $gitdir ]] && _nomos_prompt_git_meta "$gitdir" "$pwd_real" && can_git=1

    if [[ -n $op_id && $op_id == $_nomos_prompt_jj_op ]]; then
        jj_hit=1
        _nomos_prompt_set_jj "${_nomos_prompt_jj_val[1]}" "${_nomos_prompt_jj_val[2]}" "${_nomos_prompt_jj_val[3]}" "${_nomos_prompt_jj_val[4]}"
        if [[ -z $gitdir ]]; then
            psvar[14]=${_nomos_prompt_jj_val[5]}
            _nomos_prompt_last_vcs=("" "" "${psvar[14]-}" "" "")
        fi
    elif [[ $_nomos_prompt_jj_op == $repo_root:* ]]; then
        _nomos_prompt_set_jj "${_nomos_prompt_jj_val[1]}" "${_nomos_prompt_jj_val[2]}" "${_nomos_prompt_jj_val[3]}" "${_nomos_prompt_jj_val[4]}"
    fi

    if ((can_git && jj_hit)); then
        _nomos_prompt_launch_async jj-git "" "$repo_root"
    elif ((can_git)); then
        _nomos_prompt_launch_async jj+git "$op_id" "$repo_root"
    elif ((! jj_hit)); then
        _nomos_prompt_launch_async jj "$op_id" "$repo_root"
    else
        _nomos_prompt_last_root=$repo_root
    fi
    return 0
}

_nomos_prompt_preexec() {
    _nomos_prompt_async_cancel
    ((_nomos_prompt_has_datetime)) && _nomos_prompt_started=$EPOCHREALTIME
    _nomos_prompt_cmd_ran=1
    if ((_nomos_prompt_osc133)); then
        print -rn -- $'\e]133;C\a'
    fi
    return 0
}

_nomos_prompt_precmd() {
    # Every precmd hook sees the command's status, whatever ran before it.
    local -i code=$?
    emulate -L zsh
    _nomos_prompt_async_cancel

    if ((_nomos_prompt_osc133)); then
        if ((_nomos_prompt_cmd_ran)); then
            _nomos_prompt_cmd_ran=0
            print -rn -- $'\e]133;D;'${code}$'\a'
        elif ((_nomos_prompt_shown)); then
            print -rn -- $'\e]133;D\a'
        fi
        _nomos_prompt_shown=1
    fi

    local -i elapsed=0
    local venv
    psvar=()
    if ((_nomos_prompt_has_datetime && _nomos_prompt_started > 0)); then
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
    elif ((code != 0)); then
        psvar[6]=$code
    fi
    [[ -w $PWD ]] || psvar[5]=ro
    if [[ -n ${VIRTUAL_ENV-} ]]; then
        venv=${VIRTUAL_ENV_PROMPT:-${VIRTUAL_ENV:t}}
        [[ $venv == \(*\)\  ]] && venv=${venv[2,-3]}
        psvar[4]=${(V)venv}
    fi
    if [[ -n ${IN_NIX_SHELL-} ]]; then
        [[ $IN_NIX_SHELL == pure ]] && psvar[18]=nix:pure || psvar[18]=nix
    elif [[ -n ${DIRENV_DIR-} ]]; then
        psvar[18]=env
    fi
    _nomos_prompt_vcs
}

_nomos_prompt_zshexit() { _nomos_prompt_async_cancel; }

autoload -Uz add-zsh-hook
add-zsh-hook preexec _nomos_prompt_preexec
add-zsh-hook precmd _nomos_prompt_precmd
add-zsh-hook zshexit _nomos_prompt_zshexit

export VIRTUAL_ENV_DISABLE_PROMPT=1
setopt TRANSIENT_RPROMPT

PROMPT=
((_nomos_prompt_osc133)) && PROMPT+=$'%{\e]133;A\a%}'
[[ -f /.dockerenv || -f /run/.containerenv || -n ${container-} ]] && PROMPT+='%F{yellow}⬢%f '
if [[ -n ${SSH_CONNECTION-}${SSH_TTY-} ]]; then
    PROMPT+='%F{yellow}%n@%m%f '
else
    PROMPT+='%(!.%F{yellow}%n@%m%f .)'
fi
PROMPT+='%8(V.%7(V.%F{cyan}%7v%f.)%B%F{cyan}%8v%f%b%9(V.%F{cyan}%9v%f.).%F{cyan}%3~%f)'
PROMPT+='%5(V. %F{red}%5v%f.)'
PROMPT+='%10(V. %B%F{magenta}%1v%f%b%F{8}%10v%f.%1(V. %F{magenta}%40>…>%1v%>>%f.))'
PROMPT+='%11(V. %F{magenta}%30>…>%11v%>>%f.)'
PROMPT+='%3(V. %F{red}%3v%f.)'
PROMPT+='%12(V. %19(V.%F{8}.%B%F{red})%12v%f%b.)'
PROMPT+='%13(V. %19(V.%F{8}.%F{green})%13v%f.)'
PROMPT+='%14(V. %19(V.%F{8}.%F{yellow})%14v%f.)'
PROMPT+='%15(V. %19(V.%F{8}.%F{blue})%15v%f.)'
PROMPT+='%16(V. %F{blue}%16v%f.)'
PROMPT+='%17(V. %19(V.%F{8}.%F{cyan})%17v%f.)'
PROMPT+='%(1j. %F{blue}✦%j%f.)'
PROMPT+=' %6(V.%F{red}%6v .%F{green})%(!.#.❯)%f '
((_nomos_prompt_osc133)) && PROMPT+=$'%{\e]133;B\a%}'

RPROMPT='%18(V.%F{blue}%18v%f.)'
RPROMPT+='%4(V.%18(V. .)%F{blue}(%20>…>%4v%>>%)%f.)'
RPROMPT+='%2(V.%18(V. .%4(V. .))%F{yellow}%2v%f.)'

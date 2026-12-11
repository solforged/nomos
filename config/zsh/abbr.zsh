# Fish-style abbreviations: a word expands to its definition when Space, Enter
# or one of ; | & < > ) follows it. Ctrl-Space inserts a space without
# expanding. Emacs and viins keymaps.
#
#   abbr gst='git status -sb'            first word of a command
#   abbr -g L='| less'                   any word (--position anywhere)
#   abbr -c git co=checkout              argument of git (--command git)
#   abbr --set-cursor gcm='git commit -m "%"'
#                                        cursor goes to %, Space isn't typed
#   abbr -f _abbr_last -- '!!'           _abbr_last '!!' sets REPLY; failure
#                                        leaves the word alone
#   abbr -r '\.\.+' -f _abbr_up -- dotdot
#                                        regex names the words, not NAME
#
# The options are fish's (`abbr -h`); NAME=EXPANSION is zsh-abbr's form, and
# `abbr` alone prints every definition as an abbr command. Regexes are POSIX
# extended and must match the whole word. Command position is the first word
# of a command, after any assignments, redirections and ABBR_PREFIXES words.
# ABBR_PREFIXES maps each prefix command (sudo and zsh's precommands) to the
# option letters that take a separate argument, so `sudo -u root gst` finds
# gst; set it before sourcing to change it.
#
# Cost: a Space whose word names no abbreviation is one hash lookup (plus one
# match per regex abbreviation). Only a word that names one is checked against
# the lexed line, so typing and long lines stay cheap. Definitions live in
# memory; .zshrc is the only place they persist.

(( ${+ABBR_PREFIXES} )) || typeset -gA ABBR_PREFIXES=(
    sudo CDghpRrTtUu doas Cu env CPSu exec a nohup ''
    time '' builtin '' command '' noglob '' nocorrect '' - ''
)

# Definitions are keyed by "COMMAND NAME", where COMMAND is empty unless the
# abbreviation belongs to arguments of one command. Expansion text or function
# name in _abbr_exp; optional flags in the other maps. _abbr_hot counts the
# literal (non-regex) definitions of each NAME for the fast path; _abbr_res
# lists regex definitions oldest first.
typeset -gA _abbr_exp _abbr_any _abbr_fn _abbr_mark _abbr_re _abbr_hot
typeset -ga _abbr_res

_abbr_usage() {
    print -r -- 'usage: abbr [-a] [options] NAME EXPANSION...
       abbr [-a] [options] NAME=EXPANSION...
       abbr [-a] [options] -f FUNCTION NAME
       abbr -e|--erase [-c COMMAND]... NAME...
       abbr --rename [-c COMMAND] OLD NEW
       abbr [-s|--show] | -l|--list | -q|--query NAME...
options:
  -p, --position command|anywhere   where the word must be (default command)
  -g                                same as --position anywhere
  -c, --command COMMAND             only as an argument of COMMAND; repeatable
  -r, --regex REGEX                 words matching REGEX expand, not NAME
  -f, --function FUNCTION           FUNCTION WORD sets REPLY to the expansion
      --set-cursor[=MARKER]         leave the cursor at MARKER (default %)'
}

# Removes the definition with key $1.
_abbr_del() {
    (( ${+_abbr_exp[$1]} )) || return 1
    if (( ${+_abbr_re[$1]} )); then
        _abbr_res=(${_abbr_res:#${(b)1}})
    else
        local name=${1#* }
        if (( _abbr_hot[$name] > 1 )); then
            _abbr_hot[$name]=$(( _abbr_hot[$name] - 1 ))
        else
            unset "_abbr_hot[$name]"
        fi
    fi
    unset "_abbr_exp[$1]" "_abbr_any[$1]" "_abbr_fn[$1]" "_abbr_mark[$1]" "_abbr_re[$1]"
}

# Defines key $1 as expansion $2. $3 any position, $4 function, $5 cursor
# marker and $6 regex are empty when unset. A regex definition becomes the
# newest, so it is tried first.
_abbr_put() {
    _abbr_del $1
    _abbr_exp[$1]=$2
    [[ -n $3 ]] && _abbr_any[$1]=1
    [[ -n $4 ]] && _abbr_fn[$1]=1
    [[ -n $5 ]] && _abbr_mark[$1]=$5
    if [[ -n $6 ]]; then
        _abbr_re[$1]=$6
        _abbr_res+=($1)
    else
        _abbr_hot[${1#* }]=$(( ${_abbr_hot[${1#* }]-0} + 1 ))
    fi
}

# Fails for a name that can't be typed as one word: empty, or containing
# whitespace, a separator the fast path splits on, or the = that ends NAME in
# NAME=EXPANSION.
_abbr_good_name() {
    [[ -n $1 && $1 != *[[:space:]\;\|\&\<\>\(\)\`=]* ]]
}

# Prints the definition with key $1 as the abbr command that recreates it.
_abbr_show() {
    local -a cmd=(abbr)
    local scope=${1%% *}
    if [[ -n $scope ]]; then
        cmd+=(-c ${(q-)scope})
    elif (( ${+_abbr_any[$1]} )); then
        cmd+=(-g)
    fi
    (( ${+_abbr_mark[$1]} )) && cmd+=(--set-cursor=${(q-)_abbr_mark[$1]})
    (( ${+_abbr_re[$1]} )) && cmd+=(-r ${(q-)_abbr_re[$1]})
    if (( ${+_abbr_fn[$1]} )); then
        cmd+=(-f ${(q-)_abbr_exp[$1]} -- ${(q-)1#* })
    else
        cmd+=(-- ${(q-)1#* } ${(q-)_abbr_exp[$1]})
    fi
    print -r -- "$cmd"
}

abbr() {
    emulate -L zsh -o extended_glob
    local -a o_add o_pos o_g o_cmd o_re o_fn o_cur o_mark o_erase o_rename o_show o_list o_query o_help
    zparseopts -D -F -- \
        a=o_add -add=o_add p:=o_pos -position:=o_pos g=o_g \
        c+:=o_cmd -command+:=o_cmd r:=o_re -regex:=o_re f:=o_fn -function:=o_fn \
        -set-cursor=o_cur -set-cursor\\=:-=o_mark \
        e=o_erase -erase=o_erase -rename=o_rename s=o_show -show=o_show \
        l=o_list -list=o_list q=o_query -query=o_query h=o_help -help=o_help ||
        return 2

    if (( $#o_help )); then
        _abbr_usage
        return 0
    fi

    local -a cmds keys
    local k v
    for k v in $o_cmd; do
        v=${v#=}
        if [[ -z $v || $v == *[[:space:]]* ]]; then
            print -ru2 -- "abbr: invalid command: ${(q-)v}"
            return 2
        fi
        cmds+=($v)
    done

    if (( $#o_list )); then
        keys=(${(k)_abbr_exp#* })
        (( $#keys )) && print -rl -- ${(ou)keys}
        return 0
    fi
    if (( $#o_query )); then
        for k; do
            (( ${#${(k)_abbr_exp[(I)[^ ]# ${(b)k}]}} )) && return 0
        done
        return 1
    fi
    if (( $#o_erase )); then
        (( $# )) || { print -ru2 -- 'abbr: --erase needs a NAME'; return 2 }
        local ret=0
        for v; do
            if (( $#cmds )); then
                keys=(${^cmds}" $v")
            else
                keys=(${(k)_abbr_exp[(I)[^ ]# ${(b)v}]})
            fi
            integer found=0
            for k in $keys; do
                _abbr_del $k && found=1
            done
            if (( ! found )); then
                print -ru2 -- "abbr: no abbreviation named ${(q-)v}"
                ret=1
            fi
        done
        return ret
    fi
    local -a scopes=("${cmds[@]}")
    (( $#scopes )) || scopes=('')
    local scope key
    if (( $#o_rename )); then
        if (( $# != 2 )) || ! _abbr_good_name $2; then
            print -ru2 -- 'abbr: --rename needs OLD and a valid NEW'
            return 2
        fi
        for scope in "${scopes[@]}"; do
            if (( ! ${+_abbr_exp[$scope $1]} )); then
                print -ru2 -- "abbr: no abbreviation named ${(q-)1}${scope:+ for $scope}"
                return 1
            fi
            if (( ${+_abbr_exp[$scope $2]} )); then
                print -ru2 -- "abbr: ${(q-)2}${scope:+ for $scope} already exists"
                return 1
            fi
        done
        integer slot
        for scope in "${scopes[@]}"; do
            key="$scope $1"
            slot=${_abbr_res[(ie)$key]}
            _abbr_put "$scope $2" "$_abbr_exp[$key]" "${_abbr_any[$key]-}" \
                "${_abbr_fn[$key]-}" "${_abbr_mark[$key]-}" "${_abbr_re[$key]-}"
            _abbr_del $key
            # A renamed regex keeps its place in the order regexes are tried.
            if (( slot <= $#_abbr_res )); then
                _abbr_res[-1]=()
                _abbr_res[slot,slot-1]=("$scope $2")
            fi
        done
        return 0
    fi
    if (( $#o_show || ! $# )); then
        # Regexes last and oldest first, so that sourcing the output keeps
        # the order they are tried in.
        keys=(${(k)_abbr_exp})
        for key in ${(o)keys}; do
            (( ${+_abbr_re[$key]} )) || _abbr_show $key
        done
        for key in $_abbr_res; do
            _abbr_show $key
        done
        return 0
    fi

    # Add.
    local any= fn= re= mark=
    if (( $#o_pos )); then
        case ${o_pos[-1]#=} in
            (command) ;;
            (anywhere) any=1 ;;
            (*)
                print -ru2 -- 'abbr: --position must be command or anywhere'
                return 2 ;;
        esac
        if (( $#cmds )) && [[ -z $any ]]; then
            print -ru2 -- 'abbr: --command abbreviations expand in argument position'
            return 2
        fi
    fi
    (( $#o_g )) && any=1
    (( $#o_cur )) && mark=%
    (( $#o_mark )) && mark=${o_mark[-1]#--set-cursor=}
    if (( $#o_cur + $#o_mark )) && [[ -z $mark ]]; then
        print -ru2 -- 'abbr: --set-cursor marker is empty'
        return 2
    fi
    if (( $#o_fn )); then
        fn=${o_fn[-1]#=}
        [[ -n $fn ]] || { print -ru2 -- 'abbr: --function needs a FUNCTION'; return 2 }
    fi
    if (( $#o_re )); then
        re=${o_re[-1]#=}
        if [[ -z $re || -n $(builtin eval '[[ "" =~ $re ]]' 2>&1) ]]; then
            print -ru2 -- "abbr: invalid regex: ${(q-)re}"
            return 2
        fi
    fi

    local -a names exps
    if [[ -n $fn ]]; then
        (( $# == 1 )) || { print -ru2 -- 'abbr: --function takes only a NAME'; return 2 }
        names=($1) exps=($fn)
    elif [[ $1 == *=* ]]; then
        for v; do
            if [[ $v != ?*=?* ]]; then
                print -ru2 -- "abbr: expected NAME=EXPANSION: ${(q-)v}"
                return 2
            fi
            names+=("${v%%=*}") exps+=("${v#*=}")
        done
    else
        if (( $# < 2 )); then
            print -ru2 -- "abbr: ${(q-)1-} needs an expansion"
            return 2
        fi
        names=($1) exps=("${(j: :)@[2,-1]}")
    fi
    for v in "${names[@]}"; do
        if ! _abbr_good_name $v; then
            print -ru2 -- "abbr: invalid name: ${(q-)v}"
            return 2
        fi
    done

    integer i
    for i in {1..$#names}; do
        for scope in "${scopes[@]}"; do
            _abbr_put "$scope $names[i]" "$exps[i]" "${any:-$scope}" "$fn" "$mark" "$re"
        done
    done
}

# Where word $2 ends text $1: REPLY is empty in command position, else the
# command whose argument it is. Fails when $2 is not an expandable word there:
# inside quotes or a comment, an array element, a redirection target such as
# a heredoc delimiter, an option argument, a for or select list, or a case
# pattern.
_abbr_where() {
    local -a t=(${(Z+c+)1})
    local tok=${t[-1]-}
    if [[ $tok != "$2" ]]; then
        # Inside an unterminated $( ), ` `, <( ), >( ) or =( ): look there. In
        # double quotes only $( ) and ` ` are substitutions.
        [[ $tok == (\"|)\$\(\(* ]] && return 1
        local inner=${tok#(\"|)(\$\(|\`)}
        [[ $inner == "$tok" ]] && inner=${tok#[<>=]\(}
        [[ $inner != "$tok" ]] || return 1
        _abbr_where $inner $2
        return
    fi
    # state: cmd before a command word, arg after it, head in a for, select or
    # foreach list, word before a case's in, pat in case patterns, count
    # before repeat's count. cases holds one c per open case.
    local state=cmd cmd= opts= cases=
    local redir='[0-9]#(\&|)(\<\<(-|\<|)|\<\>|\<\&|\<|\>\>|\>\&|\>)(\||!|)'
    integer i=0 n=$#t skip=0 prefixed=0
    while (( ++i < n )); do
        tok=$t[i]
        if (( skip )); then
            skip=0
            continue
        fi
        if [[ $tok == ${~redir} ]]; then
            skip=1
            continue
        fi
        [[ $tok == \{[[:IDENT:]]##\} && $t[i+1] == ${~redir} ]] && continue
        case $state in
            (head)
                [[ $tok == (do|\{|\)) ]] && state=cmd
                continue ;;
            (word)
                if [[ $tok == in ]]; then
                    cases=c$cases state=pat
                fi
                continue ;;
            (pat)
                if [[ $tok == esac ]]; then
                    cases=${cases#c} state=arg cmd=$tok
                elif [[ $tok == *\) ]]; then
                    state=cmd
                fi
                continue ;;
            (count)
                state=cmd
                continue ;;
        esac
        case $tok in
            (\;\;|\;\&|\;\|)
                [[ -n $cases ]] && state=pat || state=cmd
                prefixed=0
                continue ;;
            (\;|\&|\&\&|\|\||\||\|\&|\&\||\&!)
                state=cmd prefixed=0
                continue ;;
            (esac)
                cases=${cases#c} ;;
        esac
        if [[ $state == arg ]]; then
            [[ $tok == \{ ]] && state=cmd prefixed=0
            continue
        fi
        case $tok in
            (\!|\{|\(|then|else|do|if|elif|while|until|coproc|\#*) ;;
            (for|select|foreach) state=head ;;
            (case) state=word ;;
            (repeat) state=count ;;
            ([[:IDENT:]]##(\[*\])#(|+)=\()
                # An array literal; the word is an element unless it was closed.
                while (( ++i < n )) && [[ $t[i] != \) ]]; do :; done
                (( i < n )) || return 1 ;;
            ([[:IDENT:]]##(\[*\])#(|+)=*) ;;
            (*)
                if (( prefixed )) && [[ $tok == -[^-]* ]]; then
                    # An option; one whose letter takes an argument and ends
                    # the word is followed by that argument.
                    [[ -n $opts && $tok == *[$opts] && ${tok#-*[$opts]} == '' ]] && skip=1
                elif (( ${+ABBR_PREFIXES[$tok]} )); then
                    prefixed=1 opts=$ABBR_PREFIXES[$tok]
                elif (( ! prefixed )) || [[ $tok != --* ]]; then
                    state=arg cmd=$tok
                fi ;;
        esac
    done
    (( ! skip )) || return 1
    case $state in
        (cmd) REPLY= ;;
        (arg) REPLY=$cmd ;;
        (*) return 1 ;;
    esac
}

# Expands the word before the cursor. Returns 0 when it expanded, 2 when the
# expansion also placed the cursor, 1 when nothing changed.
_abbr_expand() {
    emulate -L zsh -o extended_glob
    local word=${LBUFFER##*[[:space:]\;\|\&\<\>\(\)\`]}
    [[ -n $word && $RBUFFER == (|[[:space:]\;\|\&\<\>\)]*) ]] || return 1
    local key MATCH MBEGIN MEND
    local -a hits match mbegin mend
    for key in ${(Oa)_abbr_res}; do
        [[ $word =~ "^(${_abbr_re[$key]})\$" ]] && hits+=($key)
    done
    (( ${+_abbr_hot[$word]} || $#hits )) || return 1

    local REPLY
    _abbr_where "$PREBUFFER$LBUFFER" "$word" || return 1
    local cmd=$REPLY
    key=
    if [[ -n $cmd ]] && (( ${+_abbr_exp[$cmd $word]} && ! ${+_abbr_re[$cmd $word]} )); then
        key="$cmd $word"
    elif (( ${+_abbr_exp[ $word]} && ! ${+_abbr_re[ $word]} )) &&
        [[ -z $cmd || -n ${_abbr_any[ $word]-} ]]; then
        key=" $word"
    else
        for key in $hits ''; do
            [[ -n $key && ( ${key%% *} == "$cmd" || ( -z ${key%% *} && -n ${_abbr_any[$key]-} ) ) ]] &&
                break
        done
    fi
    [[ -n $key ]] || return 1

    local exp=$_abbr_exp[$key]
    if (( ${+_abbr_fn[$key]} )); then
        REPLY=
        $exp $word || return 1
        exp=$REPLY
    fi
    local mark=${_abbr_mark[$key]-}
    if [[ -n $mark && $exp == *"$mark"* ]]; then
        LBUFFER[-$#word,-1]=${exp%%"$mark"*}
        RBUFFER=${exp#*"$mark"}$RBUFFER
        return 2
    fi
    LBUFFER[-$#word,-1]=$exp
}

# For highlighting.zsh: whether word $1 expands in command position. Regex
# abbreviations are left out; matching them costs more than a keystroke should.
_abbr_command_word() {
    (( ${+_abbr_exp[ $1]} && ! ${+_abbr_re[ $1]} ))
}

# -w keeps WIDGET naming the called widget, for wrappers that dispatch on it.
abbr-expand-and-insert() {
    _abbr_expand
    (( $? == 2 )) || zle self-insert -w
}

abbr-expand-and-accept() {
    _abbr_expand
    zle accept-line -w
}

abbr-insert-space() {
    LBUFFER+=' '
}

zle -N abbr-expand-and-insert
zle -N abbr-expand-and-accept
zle -N abbr-insert-space

() {
    local km key
    local -a triggers=(' ' ';' '|' '&' '<' '>' ')')
    for km in emacs viins; do
        for key in $triggers; do
            bindkey -M $km $key abbr-expand-and-insert
        done
        bindkey -M $km '^M' abbr-expand-and-accept '^J' abbr-expand-and-accept \
            '^@' abbr-insert-space
    done
    # Keys missing from the isearch keymap run their main-keymap widget, which
    # ends a ^R search. These keys belong in the search string or, for Enter,
    # run the match unexpanded as stock zsh does.
    for key in $triggers; do
        bindkey -M isearch $key self-insert
    done
    bindkey -M isearch '^M' accept-line '^J' accept-line
}

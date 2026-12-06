# highlighting.zsh — fish-like command-line syntax highlighting for zsh.
#
# Same categories and token semantics as zsh-syntax-highlighting's "main"
# highlighter, rebuilt for per-keystroke speed:
#   - paints from the zle-line-pre-redraw hook only (no widget wrapping), and
#     only when PREBUFFER/BUFFER changed and no typeahead is pending;
#   - incremental: typing re-walks only the text after the last unchanged
#     top-level command separator; one ${(z)} lex of that tail, integer
#     offsets (no buffer re-slicing);
#   - no forks: commands are classified via zsh/parameter hashes;
#   - command types and filesystem checks (including path-prefix globs)
#     are memoized for the whole line;
#   - region_highlight is rebuilt once per paint, touching only memo=fhl
#     entries, so other plugins' highlights (autosuggestions) survive.
#
# Requires zsh >= 5.9 (region_highlight memo=); silently does nothing on
# older versions.
#
# Configuration (set before or after sourcing):
#   FHL_STYLES[<category>]=<spec>  region_highlight spec, e.g. 'fg=blue'.
#                                  '' or 'none' disables a category.  Changes
#                                  apply from the next prompt.
#   FHL_MAXLENGTH=2000             skip buffers longer than this.
#   FHL_DIRS_BLACKLIST=(dir ...)   never stat paths under these directories.
#   FHL_DEBUG_CATEGORIES=1         emit category names instead of styles
#                                  (for testing).

autoload -Uz is-at-least
is-at-least 5.9 || return 0
zmodload zsh/parameter zsh/datetime 2>/dev/null || return 0

typeset -gA FHL_STYLES
typeset -ga FHL_DIRS_BLACKLIST
: ${FHL_MAXLENGTH:=2000}

# Fish 3.x default theme, mapped onto z-sy-h categories.  Only keys the user
# has not set are filled in.
() {
    emulate -L zsh
    local k v
    for k v in \
        default                       fg=cyan \
        unknown-token                 fg=red,bold \
        reserved-word                 fg=blue \
        alias                         fg=blue \
        suffix-alias                  fg=blue \
        global-alias                  fg=cyan \
        builtin                       fg=blue \
        function                      fg=blue \
        command                       fg=blue \
        precommand                    fg=blue \
        arg0                          fg=blue \
        autodirectory                 fg=blue,underline \
        commandseparator              fg=green \
        path                          underline \
        path_prefix                   underline \
        path_pathseparator            '' \
        path_prefix_pathseparator     '' \
        globbing                      fg=14 \
        history-expansion             fg=14 \
        command-substitution          none \
        command-substitution-delimiter fg=14 \
        process-substitution          none \
        process-substitution-delimiter fg=14 \
        arithmetic-expansion          fg=cyan \
        single-hyphen-option          fg=cyan \
        double-hyphen-option          fg=cyan \
        back-quoted-argument          none \
        back-quoted-argument-delimiter fg=14 \
        single-quoted-argument        fg=yellow \
        double-quoted-argument        fg=yellow \
        dollar-quoted-argument        fg=yellow \
        rc-quote                      fg=14 \
        dollar-double-quoted-argument fg=14 \
        back-double-quoted-argument   fg=14 \
        back-dollar-quoted-argument   fg=14 \
        assign                        none \
        redirection                   fg=cyan,bold \
        comment                       fg=red \
        named-fd                      none \
        numeric-fd                    none
    do
        (( $+FHL_STYLES[$k] )) || FHL_STYLES[$k]=$v
    done
}

# Specific category -> more general one, consulted when FHL_STYLES lacks a key.
typeset -gA _fhl_fallback=(
    alias arg0  suffix-alias arg0  builtin arg0  function arg0  command arg0
    precommand arg0  autodirectory arg0
    global-alias dollar-double-quoted-argument
    path_prefix path  path_pathseparator path
    path_prefix_pathseparator path_prefix
    single-quoted-argument-unclosed single-quoted-argument
    double-quoted-argument-unclosed double-quoted-argument
    dollar-quoted-argument-unclosed dollar-quoted-argument
    back-quoted-argument-unclosed back-quoted-argument
    command-substitution-quoted command-substitution
    command-substitution-unquoted command-substitution
    command-substitution-delimiter-quoted command-substitution-delimiter
    command-substitution-delimiter-unquoted command-substitution-delimiter
    command-substitution-delimiter command-substitution
    process-substitution-delimiter process-substitution
    back-quoted-argument-delimiter back-quoted-argument
)

# Precommand -> "flags-with-arg:flags-without-arg:solo-flags" (getopt-like).
typeset -gA _fhl_precmd=(
    - ''  builtin ''  command :pvV  exec a:cl  noglob ''
    doas aCu:Lns  nice n:  pkexec ''  sudo Cgprtu:AEHPSbilns:eKkVv
    run0 ugD:h  stdbuf ioe:  eatmydata ''  catchsegv ''  nohup ''
    setsid :wc  env u:i  ionice cn:t:pPu
    strace IbeaosXPpEuOS:ACdfhikqrtTvVxyDc  proxychains f:q
    torsocks idq:upaP  torify idq:upaP  ssh-agent aEPt:csDd:k
    tabbed gnprtTuU:cdfhs:v  chronic :ev  ifne :n  grc :se
    cpulimit elp:ivz  ktrace fgpt:aBCcdiT  caffeinate tw:dimsu
)

# Redirection operators as ${(z)} emits them (an fd digit is stripped first).
typeset -ga _fhl_redirs=('<' '<>' '>' '>|' '>>' '>>|' '<<' '<<-' '<<<' '<&' '&<'
    '>&' '>&|' '>>&' '>>&|' '&>' '&>>' '&>|' '&>>|' '&>!' '&>>!')
typeset -ga _fhl_separators=('|' '||' ';' '&' '&&' $'\n' '|&' '&!' '&|')
# Command-position words after which another command position follows.
typeset -ga _fhl_flow=('{' '(' '()' while until if then elif else do time coproc '!')
typeset -g _fhl_param_pat='([A-Za-z_][A-Za-z0-9_]#|[0-9]##)'

# Per-line memo tables, cleared at line start and when $PWD changes.
typeset -gA _fhl_type_cache _fhl_path_cache _fhl_prefix_seen _fhl_resolved
typeset -g _fhl_cache_pwd= _fhl_last= _fhl_last_first= _fhl_sig=
typeset -gi _fhl_finishing=0 _fhl_hash_stale=0 _fhl_hash_time=0
typeset -g _fhl_hash_path=
# Incremental repaint: the last painted text, its raw highlights (_fhl_ck_out)
# and formatted entries (_fhl_fmt), plus walker checkpoints taken after
# top-level separators (position, prefix length to compare, highlight count,
# serialized walker state).
typeset -g _fhl_ck_text=
typeset -ga _fhl_ck_out _fhl_fmt _fhl_ck_pos _fhl_ck_len _fhl_ck_nout _fhl_ck_state

# REPLY = type of $1 (alias, global alias, suffix alias, reserved, function,
# builtin, command, none).  $2=0 ignores aliases.  Plain aliases are never
# cached so the answer stays right for either value of $2.
_fhl_type() {
    REPLY=${_fhl_type_cache[$1]-}
    [[ -n $REPLY ]] && return
    if (( ${+aliases[$1]} )); then
        if (( ${2-1} )); then
            (( ${+galiases[$1]} )) && REPLY='global alias' || REPLY=alias
            return
        fi
    elif (( ${+galiases[$1]} )); then
        # Like z-sy-h: the first lookup caches 'global alias' for both modes.
        if (( ${2-1} )); then
            REPLY='global alias'
            _fhl_type_cache[$1]=$REPLY
        else
            REPLY=alias
        fi
        return
    fi
    if [[ $1 == *.* && -n ${1%.*} ]] && (( ${+saliases[${1##*.}]} )); then
        REPLY='suffix alias'
    elif (( $reswords[(Ie)$1] )); then
        REPLY=reserved
    elif (( ${+functions[$1]} )); then
        REPLY=function
    elif (( ${+builtins[$1]} )); then
        REPLY=builtin
    elif (( ${+commands[$1]} )); then
        REPLY=command
    elif [[ $1 == */* && -f $1 && -x $1 ]]; then
        # What `type -w` reports for an executable given by path.
        REPLY=command
    elif (( o_pathdirs )) && [[ $1 == [^/]#/* && $1 != (.|..)/* ]] &&
        () { local -a hit=(${^path}/$1(N-*[1])); (( $#hit )) } $1; then
        REPLY=command
    else
        REPLY=none
        # Installed since zsh filled its command hash table: zsh still runs
        # it, so search $path like `type -w` does (see _fhl_line_init).
        (( _fhl_hash_stale )) && [[ $1 != */* ]] && whence -p -- $1 >/dev/null && REPLY=command
    fi
    (( ${+aliases[$1]} )) || _fhl_type_cache[$1]=$REPLY
}

# Record a highlight; tokens produced by alias or parameter expansion collapse
# into a single style for the word that produced them.
_fhl_add() {
    if (( $#in_alias )); then
        [[ $3 == unknown-token ]] && alias_style=unknown-token
        return
    fi
    if (( in_param )); then
        [[ $3 == unknown-token ]] && param_style=unknown-token
        [[ -z $param_style ]] && param_style=$3
        return
    fi
    out+=($(( $1 + buf_offset )) $(( $2 + buf_offset )) $3)
}

# Pop $1 off the brace stack (style=$2 if given) or flag an error.
_fhl_pop() {
    if [[ $braces_stack[1] == $1 ]]; then
        braces_stack=${braces_stack:1}
        (( $# > 1 )) && style=$2
        return 0
    fi
    style=unknown-token
    return 1
}

# REPLY = $1 after tilde/equals expansion and quote removal, without globbing.
_fhl_expand_path() {
    # A failed =cmd expansion is a hard error; resolve it ourselves.
    if (( o_equals )) && [[ $1 == '='[^\(]* ]]; then
        REPLY=${commands[${(Q)1:1}]-}
        return
    fi
    setopt localoptions nonomatch
    unset REPLY
    : ${REPLY:=${(Q)${~1}}}
}

# Parameter elision support: reply = words of $1 if it is a plain $name or
# ${name}.  Runs as its own function so "$1" in the buffer means the word
# itself, as in z-sy-h.
_fhl_try_param() {
    local name
    if [[ ${1[2]} == '{' && ${1[-1]} == '}' ]]; then
        name=${${1:2}%?}
    else
        name=${1:1}
    fi
    [[ $name == ${~_fhl_param_pat} && ${(tP)name} != *special* ]] || return 1
    case ${(tP)name} in
        (*array*|*assoc*) reply=(${(P)name}) ;;
        ('') reply=() ;;
        (*) if (( o_shwordsplit )); then reply=(${(P)=name}); else reply=(${(P)name}); fi ;;
    esac
}

# Is $1 a path (or, at buffer end, a path prefix)?  $2=1 in command position.
# REPLY = style on success.  Memoized per line.
_fhl_check_path() {
    integer prefix=$(( has_end && len == end_pos && ! $#in_alias && ! _fhl_finishing ))
    [[ $WIDGET == zle-line-finish ]] && prefix=0
    integer cmdpos=$2
    local key=$cmdpos$prefix$1 hit=${_fhl_path_cache[$cmdpos$prefix$1]-}
    if [[ -n $hit ]]; then
        REPLY=${hit#?}
        return $hit[1]
    fi
    _fhl_check_path_uncached $1
    integer rc=$?
    # A word still being typed changes on the next keystroke; caching each
    # prefix of it would only grow the table.
    (( prefix )) || _fhl_path_cache[$key]=$rc$REPLY
    return rc
}

_fhl_check_path_uncached() {
    local p
    _fhl_expand_path $1
    p=$REPLY
    (( cmdpos )) && REPLY=arg0 || REPLY=path
    if [[ ${1[1]} == '=' && $1 == ??* && ${1[2]} != '(' ]] && (( o_equals )) && [[ $p[1] != / ]]; then
        REPLY=unknown-token
        return 0
    fi
    [[ -z $p ]] && return 1
    if (( $#FHL_DIRS_BLACKLIST )); then
        local t=${${${p:#/*}:+$PWD/$p}:-$p}
        t=$t:a
        while :; do
            (( $FHL_DIRS_BLACKLIST[(Ie)$t] )) && return 1
            [[ $t == / || $t:h == $t ]] && break
            t=$t:h
        done
    fi
    if (( cmdpos )); then
        if [[ -x $p ]]; then
            if (( o_autocd )); then
                [[ -d $p ]] && REPLY=autodirectory
                return 0
            elif [[ ! -d $p ]]; then
                return 0
            fi
        fi
    elif [[ -L $p || -e $p ]]; then
        return 0
    fi
    if [[ $p != /* ]] && (( o_autocd || ! cmdpos )); then
        local d
        for d in $cdpath; do
            if [[ -d $d/$p && -x $d/$p ]]; then
                (( cmdpos && o_autocd )) && REPLY=autodirectory
                return 0
            fi
        done
    fi
    [[ -d $p:h ]] || return 1
    if (( prefix )); then
        # Typing extends the word: a longer prefix can only match what the
        # shorter one matched, and nothing if it matched nothing.  This
        # avoids re-reading big directories on every keystroke.
        local hit=${_fhl_prefix_seen[h$cmdpos]-} miss=${_fhl_prefix_seen[m$cmdpos]-}
        if [[ -n $hit && ${hit[1,$#p]} == "$p" ]]; then
            REPLY=path_prefix
            return 0
        fi
        [[ -n $miss && ${p[1,$#miss]} == "$miss" ]] && return 1
        local -a m
        if (( cmdpos )); then
            # Directories count: /bi may be on its way to /bin/sh.
            m=($p*(N-*,-/oN[1]))
        else
            m=($p*(NoN[1]))
        fi
        if (( $#m )); then
            _fhl_prefix_seen[h$cmdpos]=$m[1]
            REPLY=path_prefix
            return 0
        fi
        _fhl_prefix_seen[m$cmdpos]=$p
    fi
    return 1
}

# Highlight a non-command word starting at index $1 of $arg.  $2=0 makes it
# ineligible to be an option.
_fhl_argument() {
    local base=default style
    integer i=$1 first=$1 opt_ok=${2:-1} path_ok=1 ret start
    local -a hl match mbegin mend
    local MATCH; integer MBEGIN MEND

    case $arg[i] in
        ('%') [[ $arg[i+1] == '?' ]] && (( i += 2 )) ;;
        ('-')
            if (( opt_ok )); then
                [[ $arg[i+1] == - ]] && base=double-hyphen-option || base=single-hyphen-option
                path_ok=0
            fi ;;
        ('=')
            if [[ $arg[i+1] == '(' ]]; then
                (( i += 2 ))
                _fhl_list $(( start_pos + i - 1 )) S $has_end $arg[i,-1]
                ret=$?
                (( i += REPLY ))
                hl+=($(( start_pos + first - 1 )) $(( start_pos + i )) process-substitution
                     $(( start_pos + first - 1 )) $(( start_pos + first + 1 )) process-substitution-delimiter
                     $reply)
                (( ret == 0 )) && hl+=($(( start_pos + i - 1 )) $(( start_pos + i )) process-substitution-delimiter)
            fi ;;
    esac

    (( --i ))
    while (( ++i <= $#arg )); do
        # Jump straight to the next character that can start something special.
        i=${arg[(ib.i.)[\\\'\"\`\$\<\>\*\?]]}
        case $arg[i] in
            ('') break ;;
            ('\') (( i += 1 )); continue ;;
            ("'") _fhl_single_quote $i; i=REPLY; hl+=($reply) ;;
            ('"') _fhl_double_quote $i; i=REPLY; hl+=($reply) ;;
            ('`') _fhl_backtick $i; i=REPLY; hl+=($reply) ;;
            ('$')
                if [[ $arg[i+1] == "'" ]]; then
                    _fhl_dollar_quote $i; i=REPLY; hl+=($reply)
                    continue
                fi
                path_ok=0
                if [[ $arg[i+1] == '(' ]]; then
                    if [[ $arg[i+2] == '(' ]] && _fhl_arith $i; then
                        i=REPLY; hl+=($reply)
                        continue
                    fi
                    start=i
                    (( i += 2 ))
                    _fhl_list $(( start_pos + i - 1 )) S $has_end $arg[i,-1]
                    ret=$?
                    (( i += REPLY ))
                    hl+=($(( start_pos + start - 1 )) $(( start_pos + i )) command-substitution-unquoted
                         $(( start_pos + start - 1 )) $(( start_pos + start + 1 )) command-substitution-delimiter-unquoted
                         $reply)
                    (( ret == 0 )) && hl+=($(( start_pos + i - 1 )) $(( start_pos + i )) command-substitution-delimiter-unquoted)
                    continue
                fi
                while [[ $arg[i+1] == [=~#+^] ]]; do (( i++ )); done
                [[ $arg[i+1] == [*@#?\$!-] ]] && (( i++ ))
                ;;
            ([\<\>])
                if [[ $arg[i+1] == '(' ]]; then
                    start=i
                    (( i += 2 ))
                    _fhl_list $(( start_pos + i - 1 )) S $has_end $arg[i,-1]
                    ret=$?
                    (( i += REPLY ))
                    hl+=($(( start_pos + start - 1 )) $(( start_pos + i )) process-substitution
                         $(( start_pos + start - 1 )) $(( start_pos + start + 1 )) process-substitution-delimiter
                         $reply)
                    (( ret == 0 )) && hl+=($(( start_pos + i - 1 )) $(( start_pos + i )) process-substitution-delimiter)
                    continue
                fi
                ;|
            (*)
                if (( highlight_glob )) && (( o_multios || ! in_redirection )) &&
                   [[ $arg[i] == [*?] || ${arg:$i-1} == (#b)(\<[0-9]#-[0-9]#\>)* ]]; then
                    if [[ $arg[i] == [*?] ]]; then
                        hl+=($(( start_pos + i - 1 )) $(( start_pos + i )) globbing)
                    else
                        hl+=($(( start_pos + i - 1 )) $(( start_pos + i + $#match[1] - 1 )) globbing)
                        (( i += $#match[1] - 1 ))
                    fi
                    path_ok=0
                fi ;;
        esac
    done

    if (( path_ok )); then
        if (( in_redirection )) && [[ $last_arg == *[\<\>]'&' && $arg[first,-1] == (<0->|p|-) ]]; then
            [[ $arg[first,-1] == (p|-) ]] && base=redirection || base=numeric-fd
        elif _fhl_check_path $arg[first,-1] 0; then
            base=$REPLY
            _fhl_separators $base
            hl+=($reply)
        fi
    fi

    hl=($(( start_pos + first - 1 )) $end_pos $base $hl)
    local a b c
    for a b c in $hl; do _fhl_add $a $b $c; done
}

# reply = one highlight per '/' in the current word, when the separator style
# is set and differs from the path style.
_fhl_separators() {
    reply=()
    local sep=${1}_pathseparator
    [[ -z ${FHL_STYLES[$sep]-} || ${FHL_STYLES[$1]-} == $FHL_STYLES[$sep] ]] && return
    integer p
    for (( p = start_pos + 1; p <= end_pos; p++ )); do
        [[ $buf[p] == / ]] && reply+=($(( p - 1 )) $p $sep)
    done
}

# Quote helpers: $1 = index in $arg of the opening quote.  REPLY = index of
# the closing quote (or last char); reply = highlights.
_fhl_single_quote() {
    integer first=$1 i
    local style q="'"
    i=${arg[(ib:first+1:)$q]}
    reply=()
    if (( o_rcquotes )); then
        while [[ $arg[i+1] == "'" ]]; do
            reply+=($(( start_pos + i - 1 )) $(( start_pos + i + 1 )) rc-quote)
            (( i++ ))
            i=${arg[(ib:i+1:)$q]}
        done
    fi
    if [[ $arg[i] == "'" ]]; then
        style=single-quoted-argument
    else
        (( i-- ))
        style=single-quoted-argument-unclosed
    fi
    reply=($(( start_pos + first - 1 )) $(( start_pos + i )) $style $reply)
    REPLY=$i
}

_fhl_double_quote() {
    local -a breaks inner saved match mbegin mend
    local MATCH style; integer MBEGIN MEND
    integer i j k ret last_break=$(( start_pos + $1 - 1 ))
    for (( i = $1 + 1; i <= $#arg; i++ )); do
        (( j = i + start_pos - 1, k = j + 1 ))
        case $arg[i] in
            ('"') break ;;
            ('`')
                _fhl_backtick $i; i=REPLY; inner+=($reply)
                continue ;;
            ('$')
                style=dollar-double-quoted-argument
                if [[ ${arg:$i} == (#b)([A-Za-z_][A-Za-z0-9_]#|[0-9]##)* ]]; then
                    (( k += $#match[1], i += $#match[1] ))
                elif [[ ${arg:$i} == (#b)(\{([A-Za-z_][A-Za-z0-9_]#|[0-9]##)\})* ]]; then
                    (( k += $#match[1], i += $#match[1] ))
                elif [[ $arg[i+1] == [-\$#*@?] ]]; then
                    (( k++, i++ ))
                elif [[ $arg[i+1] == '(' ]]; then
                    if [[ $arg[i+2] == '(' ]]; then
                        saved=($inner)
                        if _fhl_arith $i; then
                            i=REPLY; inner=($saved $reply)
                            continue
                        fi
                        inner=($saved)
                    fi
                    breaks+=($last_break $(( start_pos + i - 1 )))
                    (( i += 2 ))
                    _fhl_list $(( start_pos + i - 1 )) S $has_end $arg[i,-1]
                    ret=$?
                    (( i += REPLY ))
                    last_break=$(( start_pos + i ))
                    inner+=($j $(( start_pos + i )) command-substitution-quoted
                            $j $(( j + 2 )) command-substitution-delimiter-quoted
                            $reply)
                    (( ret == 0 )) && inner+=($(( start_pos + i - 1 )) $(( start_pos + i )) command-substitution-delimiter-quoted)
                    continue
                else
                    continue
                fi ;;
            ('\')
                style=back-double-quoted-argument
                if [[ -n $arg[i+1] && "\\\`\"\$${histchars[1]}" == *$arg[i+1]* ]]; then
                    (( k++, i++ ))
                else
                    continue
                fi ;;
            ($histchars[1])
                [[ $arg[i+1] == ('='|'('|'{'|[[:blank:]]) ]] && continue
                style=history-expansion ;;
            (*) continue ;;
        esac
        inner+=($j $k $style)
    done
    if [[ $arg[i] == '"' ]]; then
        style=double-quoted-argument
    else
        (( i-- ))
        style=double-quoted-argument-unclosed
    fi
    (( last_break != start_pos + i )) && breaks+=($last_break $(( start_pos + i )))
    reply=()
    local a b
    for a b in $breaks; do
        (( a != b )) && reply+=($a $b $style)
    done
    reply+=($inner)
    REPLY=$i
}

_fhl_dollar_quote() {
    local -a match mbegin mend
    local MATCH style esc; integer MBEGIN MEND
    integer i j k c
    reply=()
    for (( i = $1 + 2; i <= $#arg; i++ )); do
        (( j = i + start_pos - 1, k = j + 1 ))
        case $arg[i] in
            ("'") break ;;
            ('\')
                style=back-dollar-quoted-argument
                for (( c = i + 1; c <= $#arg; c++ )); do
                    [[ $arg[c] == [0-9xXuUa-fA-F] ]] || break
                done
                esc=$arg[i+1,c-1]
                if [[ $esc == (#b)(([xX][0-9a-fA-F](#c1,2))|([0-7](#c1,3))|(u[0-9a-fA-F](#c1,4))|(U[0-9a-fA-F](#c1,8)))* ]]; then
                    (( k += $#match[1], i += $#match[1] ))
                else
                    (( $#arg > i + 1 )) && [[ $arg[i+1] == [xXuU] ]] && style=unknown-token
                    (( k++, i++ ))
                fi ;;
            (*) continue ;;
        esac
        reply+=($j $k $style)
    done
    if [[ $arg[i] == "'" ]]; then
        style=dollar-quoted-argument
    else
        (( i-- ))
        style=dollar-quoted-argument-unclosed
    fi
    reply=($(( start_pos + $1 - 1 )) $(( start_pos + i )) $style $reply)
    REPLY=$i
}

# `...`: strip one level of backslashes, highlight the inside as a command
# list, then map offsets back through the removed backslashes.
_fhl_backtick() {
    local inner style=back-quoted-argument-unclosed style_end hs
    integer first=$1 i=$1 last=$(( $1 + 1 )) removed=0 sub_end=0 s e
    local -a shift_at hl
    reply=()
    while i=${arg[(ib:i+1:)[\\\`]]}; do
        if (( i > $#arg )); then
            inner+=$arg[last,i]
            shift_at[i-first-removed]=''
            (( i-- ))
            sub_end=$(( has_end && (start_pos + i == len) ))
            break
        fi
        if [[ $arg[i] == '\' ]]; then
            (( i++ ))
            if [[ $arg[i] == ('$'|'`'|'\') ]]; then
                inner+=$arg[last,i-2]
                (( removed++ ))
                shift_at[i-first-removed]=$removed
            else
                inner+=$arg[last,i-1]
            fi
        else
            style=back-quoted-argument
            style_end=back-quoted-argument-delimiter
            inner+=$arg[last,i-1]
            shift_at[i-first-removed]=''
            break
        fi
        last=i
    done

    _fhl_list 0 '' $sub_end $inner

    for s e hs in $reply; do
        hl+=($(( start_pos + first + s + shift_at[(Rb:s:)?*] ))
             $(( start_pos + first + e + shift_at[(Rb:e:)?*] )) $hs)
        [[ $hs == back-quoted-argument-unclosed && $style == back-quoted-argument ]] && style_end=unknown-token
    done
    reply=($(( start_pos + first - 1 )) $(( start_pos + i )) $style
           $(( start_pos + first - 1 )) $(( start_pos + first )) back-quoted-argument-delimiter
           $hl)
    [[ -n $style_end ]] && reply+=($(( start_pos + i - 1 )) $(( start_pos + i )) $style_end)
    REPLY=$i
}

# $(( ... )) starting at index $1 of $arg.  Returns 1 if it turns out to be
# a command substitution of a subshell instead.
_fhl_arith() {
    local -a saved
    local style
    integer i j k depth ret
    reply=()
    for (( i = $1 + 3; i <= end_pos - start_pos; i++ )); do
        (( j = i + start_pos - 1, k = j + 1 ))
        case $arg[i] in
            ([\'\"\\@{}]) style=unknown-token ;;
            ('(') (( depth++ )); continue ;;
            (')')
                if (( depth )); then (( depth-- )); continue; fi
                [[ $arg[i+1] == ')' ]] && { (( i++ )); break; }
                # A lone ) at the very end: still being typed, don't flash.
                (( has_end && len == k )) && break
                return 1 ;;
            ('`')
                saved=($reply)
                _fhl_backtick $i; i=REPLY
                reply=($saved $reply)
                continue ;;
            ('$')
                [[ $arg[i+1] == '(' ]] || continue
                saved=($reply)
                if [[ $arg[i+2] == '(' ]] && _fhl_arith $i; then
                    i=REPLY; reply=($saved $reply)
                    continue
                fi
                (( i += 2 ))
                _fhl_list $(( start_pos + i - 1 )) S $has_end $arg[i,end_pos]
                ret=$?
                (( i += REPLY ))
                reply=($saved
                       $j $(( start_pos + i )) command-substitution-quoted
                       $j $(( j + 2 )) command-substitution-delimiter-quoted
                       $reply)
                (( ret == 0 )) && reply+=($(( start_pos + i - 1 )) $(( start_pos + i )) command-substitution-delimiter)
                continue ;;
            ($histchars[1])
                [[ $arg[i+1] == ('='|'('|'{'|[[:blank:]]) ]] && continue
                style=history-expansion ;;
            (*) continue ;;
        esac
        reply+=($j $k $style)
    done
    [[ $arg[i] == ')' ]] || (( i-- ))
    reply=($(( start_pos + $1 - 1 )) $(( start_pos + i )) arithmetic-expansion $reply)
    REPLY=$i
}

# Highlight the command list $4, which starts at offset $1 of the parent
# buffer.  $2 = initial brace stack ('S' inside $(...)), $3 = 1 if $4 runs to
# the end of the edit buffer, $5 = 1 for the top-level call, which records
# checkpoints and may resume from checkpoint $_fhl_resume.
# Returns REPLY = index of the last character consumed, reply = highlights,
# status 0 iff all braces were closed.
_fhl_list() {
    integer buf_offset=$1 has_end=$3 len=$#4 start_pos=0 end_pos=0
    integer in_param=0 in_redirection=0 highlight_glob=1 saw_assignment=0 in_array=0 n
    # nock: a here-document was seen (or the caller forbids checkpoints);
    # nest: depth of case...esac and for ((...)) — no checkpoints there, the
    # lexer state is not fresh.
    integer top=${5:-0} nock=$_fhl_nock nest=0
    local buf=$4 braces_stack=$2 this_word next_word=':start::start_of_pipeline:'
    local arg= last_arg alias_style param_style style res c
    local flags_arg flags_noarg flags_solo
    local -a args in_alias out alias_args
    local -A seen_alias

    if (( top )); then
        if (( _fhl_resume )); then
            # Restore the walker exactly as it was right after that separator.
            local -a st=("${(@Q)${(z)_fhl_ck_state[_fhl_resume]}}")
            braces_stack=$st[1] next_word=$st[2] highlight_glob=$st[3]
            saw_assignment=$st[4] in_array=$st[5] flags_arg=$st[6]
            flags_noarg=$st[7] flags_solo=$st[8] arg=$st[9] res=$st[10]
            (( start_pos = end_pos = _fhl_ck_pos[_fhl_resume] ))
            out=("${(@)_fhl_ck_out[1,_fhl_ck_nout[_fhl_resume]]}")
            _fhl_ck_pos[_fhl_resume+1,-1]=()
            _fhl_ck_len[_fhl_resume+1,-1]=()
            _fhl_ck_nout[_fhl_resume+1,-1]=()
            _fhl_ck_state[_fhl_resume+1,-1]=()
        else
            _fhl_ck_pos=() _fhl_ck_len=() _fhl_ck_nout=() _fhl_ck_state=()
        fi
    fi

    # After a top-level separator the lexer is in its initial state, so
    # lexing only the tail yields the same tokens.
    if (( o_interactivecomments )); then
        args=(${(zZ+c+)buf:$end_pos})
    else
        args=(${(z)buf:$end_pos})
    fi

    # $(<file) reads a file; its operand is not a glob.
    if [[ $braces_stack == S ]] && (( $+args[3] && ! $+args[4] )) && [[ $args[3] == ')' ]] &&
       [[ $args[1] == *'<'* ]] && (( ${_fhl_redirs[(Ie)${args[1]#[0-9]}]} )); then
        highlight_glob=0
    fi

    while (( $#args )); do
        last_arg=$arg
        arg=$args[1]
        shift args
        case $arg in
            (case|'((') (( nest++ )) ;;
            (esac|'))') (( nest && nest-- )) ;;
        esac

        if (( $#in_alias )); then
            (( in_alias[1]-- ))
            in_alias=($in_alias[$in_alias[(i)<1->],-1])
            if (( ! $#in_alias )); then
                seen_alias=()
                _fhl_add $start_pos $end_pos $alias_style
            else
                _fhl_forget_aliases
            fi
        fi
        if (( in_param )); then
            if (( --in_param == 0 )); then
                _fhl_add $start_pos $end_pos $param_style
                param_style=
            fi
        fi

        if (( ! in_redirection )); then
            this_word=$next_word
            next_word=':regular:'
        elif (( ! in_param )); then
            (( --in_redirection ))
        fi

        style=unknown-token
        if [[ $this_word == *:start:* ]]; then
            in_array=0
            [[ $arg == noglob ]] && highlight_glob=0
        fi

        if (( ! $#in_alias && ! in_param )); then
            # Skip blanks and line continuations up to this token.
            n=end_pos
            while :; do
                c=$buf[n+1]
                if [[ $c == [$' \t'] ]]; then
                    (( n++ ))
                elif [[ $c == '\' && $buf[n+2] == $'\n' ]]; then
                    (( n += 2 ))
                else
                    break
                fi
            done
            (( start_pos = n, end_pos = n + $#arg ))
            # ${(z)} turns newlines into ';'; restore them.
            [[ $arg == ';' && $c == $'\n' ]] && arg=$'\n'
        fi

        if (( o_interactivecomments )) && [[ $arg[1] == $histchars[3] ]]; then
            [[ $this_word == *(:regular:|:start:)* ]] && style=comment || style=unknown-token
            _fhl_add $start_pos $end_pos $style
            in_redirection=1
            continue
        fi

        if [[ $this_word == *:start:* ]] && (( ! in_redirection )); then
            # An alias can't expand inside its own expansion.
            _fhl_type $arg $(( ! ${+seen_alias[$arg]} ))
            res=$REPLY
            if [[ $res == alias ]]; then
                if [[ $arg == ?*=* ]]; then
                    _fhl_add $start_pos $end_pos unknown-token
                    continue
                fi
                seen_alias[$arg]=$#in_alias
                if (( o_interactivecomments )); then
                    alias_args=(${(zZ+c+)aliases[$arg]})
                else
                    alias_args=(${(z)aliases[$arg]})
                fi
                args=($alias_args $args)
                if (( $#in_alias )); then
                    (( in_alias[1]-- ))
                else
                    alias_style=alias
                fi
                in_alias=($(( $#alias_args + 1 )) $in_alias)
                (( in_redirection++ ))
                continue
            fi
            _fhl_expand_path $arg
            _fhl_type $REPLY 0
            res=$REPLY
        fi

        if (( ${_fhl_redirs[(Ie)${arg#[0-9]}]} )); then
            # Here-document bodies follow the line: no checkpoints past this.
            [[ $arg == *'<<'(|-) ]] && nock=1
            if (( in_redirection == 1 )); then
                _fhl_add $start_pos $end_pos unknown-token
            else
                in_redirection=2
                _fhl_add $start_pos $end_pos redirection
            fi
            continue
        elif [[ $arg == '{'${~_fhl_param_pat}'}' ]] && (( ${_fhl_redirs[(Ie)${args[1]#[0-9]}]} )); then
            in_redirection=3
            _fhl_add $start_pos $end_pos named-fd
            continue
        fi

        if (( ! in_param )) && [[ $arg[1] == '$' && $res == none ]] && _fhl_try_param $arg; then
            if (( ! $#reply && ! in_redirection )); then
                # Expands to nothing: the next word takes command position.
                (( ++in_redirection ))
                _fhl_add $start_pos $end_pos comment
                continue
            fi
            (( in_param = 1 + $#reply ))
            args=($reply $args)
            arg=$args[1]
            _fhl_type $arg 0
            res=$REPLY
        fi

        # Options and option arguments of precommands like sudo.
        if (( ! in_redirection )); then
            if [[ $this_word == *:sudo_opt:* ]]; then
                if [[ -n $flags_arg ]] && [[ $arg == -[$flags_noarg]#[$flags_arg] ]]; then
                    this_word=${this_word//:start:/}
                    next_word=':sudo_arg:'
                elif [[ -n $flags_arg ]] && [[ $arg == -[$flags_noarg]#[$flags_arg]* ]]; then
                    this_word=${this_word//:start:/}
                    next_word+=':start::sudo_opt:'
                elif [[ -n $flags_noarg ]] && [[ $arg == -[$flags_noarg]# ]]; then
                    this_word=':sudo_opt:'
                    next_word+=':start::sudo_opt:'
                elif [[ -n $flags_solo ]] && [[ $arg == -[$flags_noarg]#[$flags_solo]* ]]; then
                    # Solo flags: no command follows.
                    this_word=':sudo_opt:'
                    next_word=':regular:'
                elif [[ $arg == -* ]]; then
                    # Unknown flag: assume it takes no argument.
                    this_word=':sudo_opt:'
                    next_word+=':start::sudo_opt:'
                else
                    this_word=${this_word//:sudo_opt:/}
                fi
            elif [[ $this_word == *:sudo_arg:* ]]; then
                next_word+=':sudo_opt::start:'
            fi
        fi

        if (( ${_fhl_separators[(Ie)$arg]} )) && [[ $braces_stack != *T* || $arg != ('||'|'&&') ]]; then
            if _fhl_pop T || _fhl_pop Q; then
                style=unknown-token
            elif (( in_array )); then
                [[ $arg == $'\n' ]] && style=commandseparator || style=unknown-token
            elif [[ $this_word == *:regular:* ]]; then
                style=commandseparator
            elif [[ $this_word == *:start:* ]] && [[ $arg == $'\n' ]]; then
                style=commandseparator
            elif [[ $this_word == *:start:* && $arg == ';' ]] && (( $#in_alias )); then
                style=commandseparator
            else
                # Empty command: legal, but almost always a typo interactively.
                style=unknown-token
            fi
            if (( in_array )) && [[ $arg == ($'\n'|';') ]]; then
                next_word=':regular:'
            else
                next_word=':start:'
                highlight_glob=1
                saw_assignment=0
                _fhl_forget_aliases
                [[ $arg != ('|'|'|&') ]] && next_word+=':start_of_pipeline:'
            fi
        elif (( ! in_redirection )) && [[ $this_word == *:always:* && $arg == always ]]; then
            style=reserved-word
            highlight_glob=1
            saw_assignment=0
            next_word=':start::start_of_pipeline:'
        elif (( ! in_redirection )) && [[ $this_word == *:start:* ]]; then
            if (( ${+_fhl_precmd[$arg]} )) && _fhl_type $arg && [[ $REPLY != none ]]; then
                style=precommand
                local -a spec=("${(@s.:.)_fhl_precmd[$arg]}")
                flags_arg=$spec[1] flags_noarg=$spec[2] flags_solo=$spec[3]
                next_word=${next_word//:regular:/}
                next_word+=':sudo_opt::start:'
                # "exec 2>&1" and "env | grep" have no command word.
                [[ $arg == (exec|env) ]] && next_word+=':regular:'
            else
                case $res in
                    (reserved)
                        style=reserved-word
                        case $arg in
                            (time|nocorrect)
                                next_word=${next_word//:regular:/}
                                next_word+=':start:' ;;
                            ('{') braces_stack=Y$braces_stack ;;
                            ('}') _fhl_pop Y reserved-word && next_word+=':always:' ;;
                            ('[[') braces_stack=T$braces_stack ;;
                            (do) braces_stack=D$braces_stack ;;
                            (done) _fhl_pop D reserved-word ;;
                            (if) braces_stack=":?$braces_stack" ;;
                            (then) _fhl_pop : reserved-word ;;
                            (elif) [[ $braces_stack[1] == '?' ]] && braces_stack=":$braces_stack" || style=unknown-token ;;
                            (else) [[ $braces_stack[1] == '?' ]] || style=unknown-token ;;
                            (fi) _fhl_pop '?' ;;
                            (foreach) braces_stack="\$$braces_stack" ;;
                            (end) _fhl_pop '$' reserved-word ;;
                            (repeat)
                                # Treat the count like a redirection target.
                                in_redirection=2
                                this_word=':start::regular:' ;;
                            ('!') [[ $this_word == *:start_of_pipeline:* ]] || style=unknown-token ;;
                        esac
                        (( saw_assignment )) && style=unknown-token ;;
                    ('suffix alias') style=suffix-alias ;;
                    ('global alias') style=global-alias ;;
                    (alias) ;;
                    (builtin)
                        style=builtin
                        [[ $arg == '[' ]] && braces_stack=Q$braces_stack ;;
                    (function) style=function ;;
                    (command) style=command ;;
                    (none)
                        if (( ! in_param )) && [[ $arg == ([[:alpha:]_][[:alnum:]_]#(|\[*\])|[0-9]##)(|+)=* ]]; then
                            _fhl_add $start_pos $end_pos assign
                            integer eq=$(( $arg[(i)=] + 1 ))
                            saw_assignment=1
                            if [[ $arg[eq] == '(' ]]; then
                                in_array=1
                                _fhl_add $(( start_pos + eq - 1 )) $(( start_pos + eq )) reserved-word
                            else
                                next_word+=':start:'
                                if (( eq <= $#arg )); then
                                    integer highlight_glob=$o_globassign
                                    _fhl_argument $eq
                                    highlight_glob=1
                                fi
                            fi
                            continue
                        elif (( ! in_param )) && [[ $arg[1] == $histchars[1] ]] && (( $#arg >= 2 )); then
                            style=history-expansion
                        elif (( ! in_param )) && [[ $arg[1] == $histchars[2] ]]; then
                            style=history-expansion
                        elif (( ! in_param && ! saw_assignment )) && [[ $arg[1,2] == '((' ]]; then
                            # Only the parentheses, like [[ ]].
                            _fhl_add $start_pos $(( start_pos + 2 )) reserved-word
                            [[ $arg[-2,-1] == '))' ]] && _fhl_add $(( end_pos - 2 )) $end_pos reserved-word
                            continue
                        elif (( ! in_param )) && [[ $arg == '()' ]]; then
                            style=reserved-word
                        elif (( ! in_param && ! saw_assignment )) && [[ $arg == '(' ]]; then
                            style=reserved-word
                            braces_stack=R$braces_stack
                        elif (( ! in_param )) && [[ $arg == ')' ]]; then
                            if _fhl_pop S; then
                                REPLY=$start_pos
                                reply=($out)
                                return 0
                            fi
                            _fhl_pop R reserved-word
                        elif (( ${+functions[_abbr_command_word]} )) && _abbr_command_word $arg; then
                            # abbr.zsh expands it on Space or Enter.
                            style=alias
                        elif _fhl_check_path $arg 1; then
                            style=$REPLY
                        else
                            style=unknown-token
                        fi ;;
                    (*)
                        _fhl_add $start_pos $end_pos arg0_$res
                        continue ;;
                esac
            fi
            (( ${_fhl_flow[(Ie)$arg]} )) && next_word=':start::start_of_pipeline:'
        elif (( ${+galiases[$arg]} )); then
            style=global-alias
        else
            case $arg in
                (')')
                    if (( in_array )); then
                        _fhl_add $start_pos $end_pos assign
                        _fhl_add $start_pos $end_pos reserved-word
                        in_array=0
                        next_word+=':start:'
                        continue
                    elif (( in_redirection )); then
                        style=unknown-token
                    else
                        if _fhl_pop S; then
                            REPLY=$start_pos
                            reply=($out)
                            return 0
                        fi
                        _fhl_pop R reserved-word
                    fi ;;
                ('()')
                    if (( in_redirection || in_array )); then
                        style=unknown-token
                    else
                        (( o_multifuncdef )) && next_word+=':start::start_of_pipeline:'
                        style=reserved-word
                    fi ;;
                (*)
                    if [[ $arg == '}' ]] && (( ! o_ignorebraces )); then
                        # '}' closes a block anywhere unless IGNORE_(CLOSE_)BRACES.
                        if (( in_redirection || in_array )); then
                            style=unknown-token
                        else
                            _fhl_pop Y reserved-word && next_word+=':always:'
                        fi
                    elif [[ $arg[1] == $histchars[1] ]] && (( $#arg >= 2 )); then
                        style=history-expansion
                    elif [[ $arg == ']]' ]] && _fhl_pop T reserved-word; then
                        :
                    elif [[ $arg == ']' ]] && _fhl_pop Q builtin; then
                        :
                    else
                        _fhl_argument 1 $(( in_redirection != 1 ))
                        continue
                    fi ;;
            esac
        fi
        _fhl_add $start_pos $end_pos $style
        if (( top && ! nock && ! nest && ! in_redirection && ! $#in_alias && ! in_param )) &&
           (( ${_fhl_separators[(Ie)$arg]} )) && [[ $braces_stack != *[TQ]* ]] &&
           [[ $arg == $'\n' || $end_pos -lt $len ]]; then
            # Resuming here needs the prefix through the next character to
            # match: that character decides where the separator token ended.
            _fhl_ck_pos+=($end_pos)
            [[ $arg == $'\n' ]] && _fhl_ck_len+=($end_pos) || _fhl_ck_len+=($(( end_pos + 1 )))
            _fhl_ck_nout+=($#out)
            local -a sv=("$braces_stack" "$next_word" $highlight_glob $saw_assignment $in_array
                         "$flags_arg" "$flags_noarg" "$flags_solo" "$arg" "$res")
            _fhl_ck_state+=("${(j: :)${(@qq)sv}}")
        fi
    done

    if (( $#in_alias )); then
        local -a pending_alias=($in_alias)
        in_alias=()
        _fhl_add $start_pos $end_pos $alias_style
        in_alias=($pending_alias)
    fi
    if (( in_param == 1 )); then
        in_param=0
        _fhl_add $start_pos $end_pos $param_style
    fi
    # Consume trailing blanks so the caller resumes after them.
    n=end_pos
    while :; do
        c=$buf[n+1]
        if [[ $c == [[:space:]] ]]; then
            (( n++ ))
        elif [[ $c == '\' && $buf[n+2] == $'\n' ]]; then
            (( n += 2 ))
        else
            break
        fi
    done
    REPLY=$(( n - 1 ))
    reply=($out)
    (( top )) && _fhl_ck_out=($out)
    (( ! $#braces_stack ))
}

# Drop seen_alias entries from alias levels that have been fully consumed.
_fhl_forget_aliases() {
    (( $#seen_alias )) || return
    local -A keep
    local k v
    for k v in "${(@kv)seen_alias}"; do
        (( v < $#in_alias )) && keep[$k]=$v
    done
    seen_alias=("${(@kv)keep}")
}

# Repaint our region_highlight entries for PREBUFFER$BUFFER.
_fhl_highlight() {
    # A paint runs thousands of commands; never trace them.
    setopt localoptions noxtrace
    # Snapshot the user's options before switching to a known environment.
    # ([[ -o ]] is far cheaper than $options[...], which builds the whole map.)
    integer o_interactivecomments=0 o_ignorebraces=0 o_pathdirs=0 o_autocd=0 \
        o_equals=0 o_multios=0 o_globassign=0 o_rcquotes=0 o_shwordsplit=0 o_multifuncdef=0
    [[ -o interactivecomments ]] && o_interactivecomments=1
    [[ -o ignorebraces || -o ignoreclosebraces ]] && o_ignorebraces=1
    [[ -o pathdirs ]] && o_pathdirs=1
    [[ -o autocd ]] && o_autocd=1
    [[ -o equals ]] && o_equals=1
    [[ -o multios ]] && o_multios=1
    [[ -o globassign ]] && o_globassign=1
    [[ -o rcquotes ]] && o_rcquotes=1
    [[ -o shwordsplit ]] && o_shwordsplit=1
    [[ -o multifuncdef ]] && o_multifuncdef=1
    local debug=${FHL_DEBUG_CATEGORIES:-0}
    local sig=$debug$o_interactivecomments$o_ignorebraces$o_pathdirs$o_autocd$o_equals$o_multios$o_globassign$o_rcquotes$o_shwordsplit$o_multifuncdef

    # Nothing changed since our last paint and it is still in place: done.
    # This is the cursor-movement case.
    local state=$PREBUFFER$'\0'$BUFFER$'\0'$_fhl_finishing$'\0'$sig$'\0'$PWD
    if [[ $state == "$_fhl_last" ]] &&
       [[ -z $_fhl_last_first || ${region_highlight[(Ie)$_fhl_last_first]} != 0 ]]; then
        return
    fi

    emulate -L zsh
    setopt extendedglob nokshzerosubscript

    local -a keep=("${(@)region_highlight:#*memo=fhl*}")
    if [[ $CONTEXT == (select|vared) ]] || (( $#BUFFER > FHL_MAXLENGTH )); then
        _fhl_last= _fhl_ck_pos=()
        region_highlight=("${(@)keep}")
        return
    fi
    if [[ $PWD != $_fhl_cache_pwd ]]; then
        _fhl_path_cache=() _fhl_prefix_seen=() _fhl_ck_pos=()
        _fhl_cache_pwd=$PWD
    fi
    # Debug mode or options changed: nothing from the last paint is reusable.
    # (FHL_STYLES edits are picked up at the next prompt, see _fhl_line_init.)
    if [[ $sig != $_fhl_sig ]]; then
        _fhl_sig=$sig _fhl_ck_pos=()
    fi

    local text=$PREBUFFER$BUFFER
    # Walker offsets skip a backslash-newline inside a word while checkpoints
    # compare raw text, so such lines are always painted from the start.
    integer _fhl_nock=0
    [[ $text == *$'\\\n'* ]] && _fhl_nock=1 _fhl_ck_pos=()

    # Resume from the last checkpoint whose prefix is unchanged.  Checkpoints
    # are ordered, and a matching prefix implies all earlier ones match, so
    # binary search.
    integer lo=0 hi=$#_fhl_ck_pos mid n
    while (( lo < hi )); do
        (( mid = (lo + hi + 1) / 2, n = _fhl_ck_len[mid] ))
        if (( n <= $#text )) && [[ ${text[1,n]} == "${_fhl_ck_text[1,n]}" ]]; then
            lo=mid
        else
            (( hi = mid - 1 ))
        fi
    done
    integer _fhl_resume=lo keep_fmt=0
    (( lo )) && (( keep_fmt = _fhl_ck_nout[lo] / 3 ))

    local REPLY
    local -a reply
    _fhl_list -$#PREBUFFER '' 1 "$text" 1
    _fhl_ck_text=$text

    # One formatted entry (or '' when not shown) per highlight triple; the
    # part before the resume point is reused as is.
    local -a fmt=("${(@)_fhl_fmt[1,keep_fmt]}")
    local s e cat st
    for s e cat in "${(@)reply[keep_fmt*3+1,-1]}"; do
        st=
        if (( e > 0 && s < e )); then
            (( s < 0 )) && s=0
            if [[ $debug == 1 ]]; then
                st=$cat
            else
                st=${_fhl_resolved[$cat]-$'\0'}
                [[ $st == $'\0' ]] && _fhl_resolve $cat && st=$REPLY
            fi
        fi
        if [[ -z $st || $st == none ]]; then
            fmt+=('')
        else
            fmt+=("$s $e $st memo=fhl")
        fi
    done
    _fhl_fmt=("${(@)fmt}")
    local -a new=("${(@)fmt:#}")
    region_highlight=("${(@)keep}" "${(@)new}")
    _fhl_last=$state
    _fhl_last_first=${new[1]-}
}

# REPLY = style for category $1 via the fallback chain; memoized until
# FHL_STYLES changes.
_fhl_resolve() {
    local c=$1
    while (( ! ${+FHL_STYLES[$c]} )); do
        if [[ $c == arg0_* ]]; then
            c=arg0
        else
            c=${_fhl_fallback[$c]-}
            [[ -z $c ]] && break
        fi
    done
    REPLY=${c:+$FHL_STYLES[$c]}
    _fhl_resolved[$1]=$REPLY
}

# zsh refills its command hash table when $PATH changes, but not when a
# $path directory gains a command.  Notice the latter so _fhl_type falls back
# to a $path search until $PATH changes again.
_fhl_check_hash() {
    emulate -L zsh
    if [[ $PATH != "$_fhl_hash_path" ]]; then
        _fhl_hash_path=$PATH _fhl_hash_stale=0
    elif (( ! _fhl_hash_stale )); then
        local -a changed=(${^path}(N-/ms-$(( EPOCHSECONDS - _fhl_hash_time + 1 ))))
        (( $#changed )) && _fhl_hash_stale=1
    fi
    _fhl_hash_time=$EPOCHSECONDS
}

_fhl_line_init() {
    # Runs with the user's options: the paint below reads them.
    _fhl_check_hash
    _fhl_type_cache=()
    _fhl_path_cache=() _fhl_prefix_seen=()
    _fhl_resolved=()
    _fhl_last= _fhl_ck_pos=()
    _fhl_finishing=0
    _fhl_redraw
}

_fhl_redraw() {
    # Typeahead pending: the next redraw will catch up.
    (( PENDING || KEYS_QUEUED_COUNT )) && return
    _fhl_highlight
}

# Repaint once more without path_prefix guesses for the line left on screen.
_fhl_line_finish() {
    _fhl_finishing=1
    _fhl_highlight
    _fhl_finishing=0
}

# zsh options at this point are the user's; IGNORE_BRACES, for one, would
# break parsing add-zle-hook-widget when it autoloads.
() {
    emulate -L zsh
    autoload -Uz add-zle-hook-widget
    add-zle-hook-widget zle-line-init _fhl_line_init
    add-zle-hook-widget zle-line-pre-redraw _fhl_redraw
    add-zle-hook-widget zle-line-finish _fhl_line_finish
}

# Inline command lookup helpers: Alt-T (tldr / emergency cheatsheet without
# clearing the command line) and `hlp` (syntax-highlighted --help in moor).

# Precommands whose following command word is the real lookup target, mapped
# to option letters that consume a separate argument (mirrors abbr.zsh).
typeset -gA _nomos_lookup_prefixes=(
    sudo CDghpRrTtUu doas Cu env CPSu exec a nohup ''
    time '' builtin '' command '' noglob '' nocorrect '' - ''
)

# Pure extractor: parses a Zsh command line and sets `reply` to (cmd) or
# (cmd sub) for the last simple command in the line (empty when none).
_nomos_lookup_extract() {
    emulate -L zsh -o extended_glob
    reply=()
    local -a tokens=(${(Z+c+)1})
    (( $#tokens )) || return 0

    local redir='[0-9]#(\&|)(\<\<(-|\<|)|\<\>|\<\&|\<|\>\>|\>\&|\>)(\||!|)'
    local state=cmd cmd= sub= opts=
    local -i skip=0 prefixed=0 seen_arg=0
    local tok

    for tok in "${tokens[@]}"; do
        if (( skip )); then
            skip=0
            continue
        fi
        if [[ $tok == ${~redir} ]]; then
            skip=1
            continue
        fi
        case $tok in
            (\;|\;\;|\;\&|\;\||\&|\&\&|\|\||\||\|\&|\&\||\&!|\(|\{|then|else|do|if|elif|while|until|\!)
                state=cmd cmd= sub= opts= prefixed=0 seen_arg=0
                continue ;;
            (\#*)
                continue ;;
        esac

        if [[ $state == cmd ]]; then
            if [[ $tok == [[:IDENT:]]##(\[*\])#(|+)=* ]]; then
                continue
            fi
            if (( prefixed )) && [[ $tok == -[^-]* ]]; then
                [[ -n $opts && $tok == *[$opts] && ${tok#-*[$opts]} == '' ]] && skip=1
                continue
            fi
            if (( prefixed )) && [[ $tok == --* ]]; then
                continue
            fi
            if (( ${+_nomos_lookup_prefixes[$tok]} )); then
                prefixed=1 opts=$_nomos_lookup_prefixes[$tok]
                continue
            fi
            cmd=${tok:t:l}
            state=arg
        elif (( ! seen_arg )); then
            seen_arg=1
            if [[ $tok == [[:alnum:]][[:alnum:]_-]# ]]; then
                sub=$tok
            fi
        fi
    done

    if [[ -n $cmd && -n $sub ]]; then
        reply=($cmd $sub)
    elif [[ -n $cmd ]]; then
        reply=($cmd)
    fi
}

# Pipe stdin through moor when interactive, or pass through when piped.
_nomos_lookup_pager() {
    if [[ ! -t 1 ]]; then
        command cat
    elif (( $+commands[moor] )); then
        command moor -quit-if-one-screen
    else
        ${=PAGER:-less}
    fi
}

# Read-only lookup: tries offline tldr (subcommand then base command) and falls
# back to man without ever executing the target binary. Empty input opens the
# fleet emergency cheatsheet.
_nomos_lookup_show() {
    emulate -L zsh
    local cmd=${1:-emergency} sub=${2-}
    local out= color=never
    [[ -t 1 ]] && color=always

    if (( $+commands[tldr] )); then
        if [[ -n $sub ]] && out=$(command tldr --no-auto-update --color="$color" -- "$cmd" "$sub" 2>/dev/null); then
            :
        elif out=$(command tldr --no-auto-update --color="$color" -- "$cmd" 2>/dev/null); then
            :
        else
            out=
        fi
    fi

    if [[ -n $out ]]; then
        print -r -- "$out" | _nomos_lookup_pager
        return 0
    fi

    if command man -w "$cmd" >/dev/null 2>&1; then
        command man "$cmd"
        return $?
    fi

    print -ru2 -- "lookup: no tldr or man page for '$cmd'"
    return 1
}

# Display `<cmd> [subcommand...] --help` with bat highlighting in moor.
hlp() {
    emulate -L zsh
    if (( $# == 0 )); then
        print -ru2 -- 'usage: hlp <command> [subcommand...]'
        return 2
    fi
    if (( $+commands[bat] )) && [[ -t 1 ]]; then
        "$@" --help 2>&1 | command bat --language=help --color=always --style=plain | _nomos_lookup_pager
    else
        "$@" --help 2>&1 | _nomos_lookup_pager
    fi
}

# ZLE widget: press Alt-T anywhere on a line to inspect tldr for the active
# command (or `emergency` on an empty prompt) without losing your typed buffer.
nomos-tldr-widget() {
    emulate -L zsh
    local -a reply
    local src="$PREBUFFER$LBUFFER"
    [[ -n ${src//[[:space:]]/} ]] || src="$PREBUFFER$BUFFER"
    _nomos_lookup_extract "$src"
    zle -I
    _nomos_lookup_show "${reply[@]}"
}

if [[ -o zle ]]; then
    zle -N nomos-tldr-widget
    bindkey -M emacs '^[t' nomos-tldr-widget
    bindkey -M viins '^[t' nomos-tldr-widget
fi

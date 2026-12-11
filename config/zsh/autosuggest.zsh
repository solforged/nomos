# Fish-style history suggestions: the newest history entry that starts with
# the line shows in gray after it. Right arrow or Ctrl-E accepts it, Alt-F
# accepts one word. Emacs keymap only.
#
# One zle-line-pre-redraw hook computes the suggestion; no widget is wrapped
# except the accept widgets below, so typing stays on builtin widgets. History
# changes only between lines, so within a line two caches answer most
# keystrokes without a scan:
# - the newest match for a prefix is also the newest match for any longer
#   line it still starts with;
# - a prefix with no match has no match for any longer line.

# _zas_buf: BUFFER the shown suggestion belongs to. _zas_key/_zas_full: last
# prefix that matched and its match. _zas_miss: last prefix that matched
# nothing. _zas_off: the line is finished; show nothing until the next one.
typeset -g _zas_buf= _zas_key= _zas_full= _zas_miss= _zas_off=

# History navigation shows a whole entry; a suggestion would only repeat it.
typeset -gA _zas_quiet_after=(
    up-line-or-beginning-search 1
    down-line-or-beginning-search 1
    up-line-or-history 1
    down-line-or-history 1
    up-history 1
    down-history 1
    history-beginning-search-backward 1
    history-beginning-search-forward 1
    fzf-history-widget 1
    atuin-search 1
    atuin-search-viins 1
    _atuin_search_widget 1
    _navi_widget 1
)

_zas_line_init() {
    _zas_buf= _zas_key= _zas_full= _zas_miss= _zas_off=
}

_zas_line_finish() {
    _zas_off=1
    POSTDISPLAY=
    region_highlight=(${region_highlight:#*memo=zas})
}

_zas_pre_redraw() {
    emulate -L zsh
    [[ -z $_zas_off && $BUFFER != "$_zas_buf" ]] || return 0
    # More input is queued: draw no suggestion and decide at the next redraw.
    if ((PENDING || KEYS_QUEUED_COUNT)); then
        POSTDISPLAY=
        _zas_buf=$'\0'
    else
        local buf=$BUFFER full=
        _zas_buf=$buf
        # ^R shows its match in BUFFER while LASTWIDGET still names the widget
        # before it; a suggestion there would compete with the match.
        if [[ -z $buf || -n ${_zas_quiet_after[$LASTWIDGET]-} ]] || ((ISEARCHMATCH_ACTIVE)); then
            :
        elif [[ -n $_zas_key && ${buf[1,$#_zas_key]} == "$_zas_key" &&
            ${_zas_full[1,$#buf]} == "$buf" ]]; then
            full=$_zas_full
        elif [[ -n $_zas_miss && ${buf[1,$#_zas_miss]} == "$_zas_miss" ]]; then
            :
        else
            full=${history[(r)${(b)buf}*]}
            if [[ -n $full ]]; then
                _zas_key=$buf _zas_full=$full
            else
                _zas_miss=$buf
            fi
        fi
        POSTDISPLAY=${full:$#buf}
    fi
    region_highlight=(${region_highlight:#*memo=zas})
    if (($#POSTDISPLAY)); then
        region_highlight+=("$#BUFFER $(($#BUFFER + $#POSTDISPLAY)) fg=8 memo=zas")
    fi
}

# Takes the whole suggestion when the cursor is at the end of the line.
_zas_accept() {
    if ((CURSOR == $#BUFFER && $#POSTDISPLAY)); then
        BUFFER+=$POSTDISPLAY
        CURSOR=$#BUFFER
    else
        zle .$WIDGET -- "$@"
    fi
}

# Moves through the suggestion as if it were typed, keeping what was passed.
_zas_partial_accept() {
    if ((! $#POSTDISPLAY)); then
        zle .$WIDGET -- "$@"
        return
    fi
    local -i len=$#BUFFER ret
    BUFFER+=$POSTDISPLAY
    zle .$WIDGET -- "$@"
    ret=$?
    if ((CURSOR > len)); then
        BUFFER=${BUFFER[1,CURSOR]}
    else
        BUFFER=${BUFFER[1,len]}
    fi
    return ret
}

# Use add-zle-hook-widget rather than zle -N so other line hooks keep running.
autoload -Uz add-zle-hook-widget
add-zle-hook-widget line-init _zas_line_init
add-zle-hook-widget line-finish _zas_line_finish
add-zle-hook-widget line-pre-redraw _zas_pre_redraw
zle -N forward-char _zas_accept
zle -N end-of-line _zas_accept
zle -N forward-word _zas_partial_accept
zle -N emacs-forward-word _zas_partial_accept

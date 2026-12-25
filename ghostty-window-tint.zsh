# Ghostty Window Tint
#
# Project-aware window tinting for Ghostty, ported from Wezterm-Window-Tint.
# Source this file from ~/.zshrc. On every prompt it finds the project (the
# nearest folder with a .git, or the folder itself) and tells Ghostty:
#
#   OSC 11  background = your background blended with the project color. With
#           Ghostty's default macOS titlebar ("transparent"), the titlebar
#           follows it.
#   OSC 12  cursor color = the project color. The optional border shader
#           (shaders/window-tint-border.glsl) reads this as iCursorColor.
#
# Settings (set before sourcing):
#   GHOSTTY_TINT_STRENGTH   how much of the project color goes into the
#                           background, 0 to 1. Default 0.12. 0 = no bg tint.
#   GHOSTTY_TINT_BASE       your normal background, like '#1e1e2e'. Default: asked
#                           from Ghostty once per shell, and again after
#                           "ghostty-tint on" (use that after a theme change).
#   GHOSTTY_TINT_PALETTE    array of name:#rrggbb entries.
#   GHOSTTY_TINT_STATE      file that stores project -> color assignments.
#
# Commands: ghostty-tint status | reset | off | on
#
# Helpers return their result in $REPLY instead of printing it, so the prompt
# hook never forks a subshell.

[[ -o interactive ]] || return 0

# Your .zshrc may set options (extended_glob, ksh_arrays, noclobber, ...) or
# aliases (print, rm, ...) that change what the code below means. So the file
# loads itself a second time with zsh's own defaults. zsh then also uses those
# defaults inside every function defined here, and your settings stay as they
# are everywhere else.
#
# This only works if the file being read is this script. It is not with
# "source <(...)" or when the text is pasted into .zshrc; it then loads once,
# with your options. Hence the look at the first and last line.
if [[ -z "${_gwt_loading-}" && -f "${(%):-%x}" && "$(<"${(%):-%x}")" == \
      '# Ghostty Window Tint'*'add-zsh-hook preexec _gwt_preexec' ]]; then
  typeset -g _gwt_loading="${(%):-%x}"
  {
    emulate zsh -o no_aliases -c 'builtin source "$_gwt_loading"'
  } always {
    unset _gwt_loading
  }
  return 0
fi

if [[ -z "$GHOSTTY_TINT_FORCE" ]]; then
  # TERM_PROGRAM is passed on to programs started from Ghostty, so another
  # terminal opened from here has it too. TERM tells them apart: Ghostty uses
  # xterm-ghostty, or xterm-256color for people who set that in their config.
  case $TERM in
    xterm-ghostty|ghostty) ;;
    xterm-kitty) return 0 ;;
    xterm*) [[ $TERM_PROGRAM == ghostty ]] || return 0 ;;
    *) return 0 ;;
  esac
  # Inside tmux and screen, escape sequences need passthrough wrapping; not
  # supported yet.
  [[ -n $TMUX || -n $STY ]] && return 0
fi

zmodload zsh/mathfunc 2>/dev/null
zmodload zsh/zselect 2>/dev/null
zmodload zsh/datetime 2>/dev/null

typeset -ga _gwt_default_palette=(
  rose:#fb7185 orange:#fb923c amber:#fbbf24 lime:#a3e635
  emerald:#34d399 teal:#2dd4bf cyan:#22d3ee sky:#38bdf8
  indigo:#818cf8 violet:#a78bfa fuchsia:#e879f9 pink:#f472b6
)
(( ${+GHOSTTY_TINT_PALETTE} )) || typeset -ga GHOSTTY_TINT_PALETTE=($_gwt_default_palette)
: ${GHOSTTY_TINT_STRENGTH:=0.12}
: ${GHOSTTY_TINT_STATE:=${XDG_STATE_HOME:-$HOME/.local/state}/ghostty-window-tint/assignments}

typeset -g _gwt_enabled=1 _gwt_pwd= _gwt_root= _gwt_index= _gwt_base= _gwt_bg=
typeset -g _gwt_cursor_reset_pending=0 _gwt_unanswered=0
typeset -g _gwt_no_lock=0       # 1 after waiting for the lock in vain
typeset -g _gwt_bg_sent=0       # 1 while our background is on screen
typeset -g _gwt_settings=       # the settings as last read, to notice changes
typeset -g _gwt_strength= _gwt_set_base=
typeset -g _gwt_valid=          # pattern for a usable index, like <1-12>
typeset -ga _gwt_palette _gwt_hues
typeset -gA _gwt_old_keys       # what our key binding replaced, per keymap

# --- helpers ---------------------------------------------------------------

# 32-bit FNV-1a, same idea as the WezTerm plugin.
_gwt_fnv1a() {
  local s=$1 ch i
  integer h=2166136261
  for (( i = 1; i <= ${#s}; i++ )); do
    ch=${s[i]}
    (( h = ((h ^ #ch) * 16777619) & 4294967295 ))
  done
  REPLY=$(( [#10] h ))
}

# #rrggbb -> hue in degrees. Not rounded: rounding can turn two almost equal
# distances into a tie and change which color is picked.
_gwt_hue() {
  local hex=${1#\#}
  float r=$(( 0x${hex[1,2]} / 255.0 )) g=$(( 0x${hex[3,4]} / 255.0 )) b=$(( 0x${hex[5,6]} / 255.0 ))
  float mx=$(( r > g ? (r > b ? r : b) : (g > b ? g : b) ))
  float mn=$(( r < g ? (r < b ? r : b) : (g < b ? g : b) ))
  float d=$(( mx - mn )) h=0
  if (( d == 0 )); then REPLY=0; return; fi
  if (( mx == r )); then
    h=$(( (g - b) / d ))
    (( h < 0 )) && (( h += 6 ))
  elif (( mx == g )); then
    h=$(( (b - r) / d + 2 ))
  else
    h=$(( (r - g) / d + 4 ))
  fi
  # Not with printf: it writes a decimal comma where the language uses one
  # (German, French, ...), and zsh can't calculate with that.
  REPLY=$(( fmod(h * 60.0, 360.0) ))
}

# Palette hues, computed once per palette instead of on every new project.
_gwt_palette_hues() {
  (( ${#_gwt_hues} )) && return
  local i
  for (( i = 1; i <= ${#_gwt_palette}; i++ )); do
    _gwt_hue ${_gwt_palette[i]#*:}
    _gwt_hues[i]=$REPLY
  done
}

# Turn #rrggbb, #rgb, or either without the # into #rrggbb. Returns 1 if $1 is
# not a color. (#rrggbbaa is accepted too; the last two digits are dropped.)
_gwt_color() {
  local h=${1#\#}
  [[ $h == *[^0-9a-fA-F]* ]] && return 1
  case ${#h} in
    3) h=${h[1]}${h[1]}${h[2]}${h[2]}${h[3]}${h[3]} ;;
    6) ;;
    8) h=${h[1,6]} ;;
    *) return 1 ;;
  esac
  REPLY=\#$h
}

_gwt_warn() { print -ru2 -- "ghostty-window-tint: $1"; }

# Check the settings and keep the usable values in _gwt_strength,
# _gwt_set_base and _gwt_palette. Runs when the script loads and again when a
# setting changes, so a mistake is reported once and not at every prompt.
_gwt_read_settings() {
  local now="$GHOSTTY_TINT_STRENGTH|$GHOSTTY_TINT_BASE|${GHOSTTY_TINT_PALETTE[*]}"
  [[ $now == "$_gwt_settings" ]] && return
  _gwt_settings=$now

  local s=${GHOSTTY_TINT_STRENGTH:-0.12} old_base=$_gwt_set_base entry
  if [[ ${${s#-}/.} == (|*[^0-9]*) ]]; then
    _gwt_warn "GHOSTTY_TINT_STRENGTH='$s' is not a number like 0.12; using 0.12"
    s=0.12
  elif (( s < 0 || s > 1 )); then
    (( s = s < 0 ? 0 : 1 ))
    _gwt_warn "GHOSTTY_TINT_STRENGTH must be between 0 and 1; using $s"
  fi
  _gwt_strength=$s

  _gwt_set_base=
  if [[ -n $GHOSTTY_TINT_BASE ]]; then
    if _gwt_color $GHOSTTY_TINT_BASE; then
      _gwt_set_base=$REPLY
    else
      _gwt_warn "GHOSTTY_TINT_BASE='$GHOSTTY_TINT_BASE' is not a color like #1e1e2e; asking the terminal instead"
    fi
  fi

  _gwt_palette=() _gwt_hues=()
  for entry in $GHOSTTY_TINT_PALETTE; do
    if _gwt_color "${entry#*:}"; then
      _gwt_palette+=("${entry%%:*}:$REPLY")
    else
      _gwt_warn "skipping palette entry '$entry': it should look like rose:#fb7185"
    fi
  done
  if (( ! ${#_gwt_palette} )); then
    _gwt_warn "GHOSTTY_TINT_PALETTE has no usable colors; using the default palette"
    _gwt_palette=($_gwt_default_palette)
  fi

  _gwt_valid="<1-${#_gwt_palette}>"

  # Work out the color again. The answer from Ghostty stays valid.
  _gwt_index= _gwt_bg=
  [[ $_gwt_set_base == "$old_base" ]] || _gwt_base=
}

# Nearest git root above $1, stopping at $HOME. Falls back to $1 itself.
_gwt_project_root() {
  local dir=${1%/} home=${HOME%/}
  [[ -z $dir ]] && dir=/
  while :; do
    if [[ -e $dir/.git ]]; then REPLY=$dir; return; fi
    # zsh started in a folder that was deleted has "." as $PWD, and the parent of
    # "." is "." again.
    [[ $dir == $home || $dir == (/|.) ]] && break
    dir=${dir:h}
  done
  dir=${1%/}
  REPLY=${dir:-/}
}

# The state file has one line per project: palette index, tab, path. (A newline
# in a path is written as \n.) Lines are only ever added. An index that doesn't
# fit the current palette is skipped, as if the project were new, so the
# project gets a second line; its old color returns with the old palette.

# Assigned palette index for $1 from the state file, or empty. The first line
# for a root wins, so all shells agree.
_gwt_lookup() {
  local key=${1//$'\n'/\\n}
  local -a lines
  REPLY=
  [[ -f $GHOSTTY_TINT_STATE && -r $GHOSTTY_TINT_STATE ]] || return 1
  lines=(${(M)${(f)"$(<$GHOSTTY_TINT_STATE)"}:#${~_gwt_valid}$'\t'$key})
  (( ${#lines} )) || return 1
  REPLY=${lines[1]%%$'\t'*}
}

# Palette index (1-based) for a project root, shared across all shells through
# the state file. The first N projects get N different colors, each one as far
# in hue as possible from the colors already taken.
_gwt_index_for() {
  _gwt_lookup $1 && return

  # One shell at a time from here on, or shells that start together would pick
  # the same color. Give up after half a second: a color clash is better than
  # a stuck prompt. After that, try only once per project, as locks may not work
  # on this disk at all.
  local lock=$GHOSTTY_TINT_STATE.lock fd=
  integer try
  [[ -d ${lock:h} ]] || command mkdir -p -- ${lock:h} 2>/dev/null
  if zmodload zsh/system 2>/dev/null && { : >> $lock } 2>/dev/null; then
    for (( try = 0; try < (_gwt_no_lock ? 1 : 50); try++ )); do
      zsystem flock -t 0 -f fd $lock 2>/dev/null && break
      zselect -t 1   # 10 ms
    done
    [[ -n $fd ]]; _gwt_no_lock=$?
  fi
  {
    if ! _gwt_lookup $1; then
      _gwt_pick $1
      local pick=$REPLY
      # If this can't be written, this shell still has a color.
      { print -r -- "$pick"$'\t'"${1//$'\n'/\\n}" >> $GHOSTTY_TINT_STATE } 2>/dev/null
      # Without the lock, another shell may have added this root just now.
      _gwt_lookup $1 || REPLY=$pick
    fi
  } always {
    [[ -n $fd ]] && zsystem flock -u $fd
  }
}

# Choose a palette index for a new project root.
_gwt_pick() {
  local line idx
  local -a lines best
  local -A used   # index -> number of projects
  integer n=${#_gwt_palette} h i j
  _gwt_fnv1a $1; h=$REPLY

  [[ -f $GHOSTTY_TINT_STATE && -r $GHOSTTY_TINT_STATE ]] &&
    lines=(${(M)${(f)"$(<$GHOSTTY_TINT_STATE)"}:#${~_gwt_valid}$'\t'*})
  for line in $lines; do
    idx=${line%%$'\t'*}
    (( used[$idx]++ ))
  done
  if (( ${#used} == n )); then
    # Every color is taken: count again without the folders that are gone.
    used=()
    for line in $lines; do
      idx=${line%%$'\t'*}
      # Looking at a network disk that went away would hang the prompt.
      [[ ${line#*$'\t'} == /Volumes/* || -d ${line#*$'\t'} ]] && (( used[$idx]++ ))
    done
  fi

  # Assign these with (( )): "$score" is printed with 10 digits only.
  float best_score=-1 score d
  if (( ${#used} == 0 )); then
    REPLY=$(( h % n + 1 ))
    return
  elif (( ${#used} == n )); then
    # Still all taken: share the color with the fewest projects.
    for (( i = 1; i <= n; i++ )); do
      score=$(( 1.0 / used[$i] ))
      if (( score > best_score )); then
        (( best_score = score )); best=($i)
      elif (( score == best_score )); then
        best+=($i)
      fi
    done
  else
    _gwt_palette_hues
    for (( i = 1; i <= n; i++ )); do
      (( ${+used[$i]} )) && continue
      score=360
      for j in ${(k)used}; do
        d=$(( abs(_gwt_hues[i] - _gwt_hues[j]) ))
        (( d > 180 )) && d=$(( 360 - d ))
        (( d < score )) && (( score = d ))
      done
      if (( score > best_score )); then
        (( best_score = score )); best=($i)
      elif (( score == best_score )); then
        best+=($i)
      fi
    done
  fi
  REPLY=${best[$(( h % ${#best} + 1 ))]}
}

_gwt_mix() {  # base accent t -> #rrggbb
  local a=${1#\#} b=${2#\#} out=\# k
  float t=$3
  integer x y
  for k in 1 3 5; do
    x=$(( 0x${a[k,k+1]} )) y=$(( 0x${b[k,k+1]} ))
    out+=${(l:2::0:)$(( [##16] int(x + (y - x) * t + 0.5) ))}
  done
  REPLY=${(L)out}
}

# Parse an OSC 11 reply (rgb:RRRR/GGGG/BBBB or rgb:RR/GG/BB). Sets REPLY to
# #rrggbb, or returns 1.
_gwt_parse_osc11() {
  [[ $1 == *$'\e]11;rgb:'* ]] || return 1
  local s=${1#*$'\e]11;rgb:'} part out=\#
  local -a parts
  parts=(${(s:/:)s%%[$'\a\e']*})
  (( ${#parts} == 3 )) || return 1
  for part in $parts; do
    [[ ${#part} -ge 2 && $part != *[^0-9a-fA-F]* ]] || return 1
    out+=${(L)part[1,2]}
  done
  REPLY=$out
}

# Split what was read from the terminal into the OSC 11 reply and anything the
# user typed before it arrived. Sets REPLY to the typed text.
_gwt_typeahead() {
  local s=$1
  REPLY=${s%%$'\e]11;'*}${s#*$'\e]11;'*($'\a'|$'\e\\')}
  [[ $s == *$'\e]11;'* ]] || REPLY=$s
}

# Make typed-ahead text fit to go back on the command line: apply Backspace and
# drop arrow keys, paste markers and other control keys. Sets REPLY.
_gwt_clean_typed() {
  local s=$1 out=
  while [[ -n $s ]]; do
    case $s in
      ($'\e['*[@-~]*)    s=${s#$'\e['}; s=${s#*[@-~]} ;;
      ($'\eO'?*)         s=${s[4,-1]} ;;
      ($'\e'*)           s=${s[3,-1]} ;;
      ([$'\x7f\b']*)     out=${out%?}; s=${s[2,-1]} ;;
      ($'\n'*|[^[:cntrl:]]*) out+=${s[1]}; s=${s[2,-1]} ;;
      (*)                s=${s[2,-1]} ;;
    esac
  done
  REPLY=${out%%$'\n'}
}

# Ask Ghostty for its configured background (after clearing any earlier tint).
# Keys typed while we wait for the answer are put back on the command line.
# Returns 2 without asking if now is a bad moment; the next prompt asks again:
#   - stdin is not the terminal (Powerlevel10k's instant prompt does this to
#     the first prompt)
#   - a typed-ahead command (a full line) is waiting, and should run normally
# Returns 1 if no answer came.
_gwt_query_base() {
  REPLY=
  [[ -t 0 && -w /dev/tty ]] || return 2
  (( $+builtins[zselect] )) && zselect -t 0 -r 0 2>/dev/null && return 2
  local resp= c question=$'\e]111\e\\\e]11;?\e\\'
  float -F left end=$(( EPOCHREALTIME + 0.3 ))
  # Ctrl-C here would stop the wait and leave the answer to be typed into the
  # prompt, so it is ignored for this moment.
  setopt local_options local_traps
  trap '' INT
  while (( (left = end - EPOCHREALTIME) > 0 )); do
    # The question goes out as the "prompt" of the first read. By then read has
    # switched echo off, so a fast answer can't show up on the screen.
    read -rs -t $left -k 1 "c?$question" < /dev/tty || break
    question=
    resp+=$c
    [[ $resp == *$'\e]11;' ]] && (( end += 0.3 ))   # it has started: let it finish
    [[ $resp == *$'\e]11;'*($'\a'|$'\e\\') ]] && break
  done
  _gwt_typeahead "$resp"
  _gwt_clean_typed "$REPLY"
  [[ -n $REPLY ]] && print -rz -- "$REPLY"   # -r: keep backslashes
  if _gwt_parse_osc11 "$resp"; then
    # This may have been the answer to an earlier question; one more is coming.
    (( _gwt_unanswered )) && _gwt_catch_late
    return 0
  fi

  # The answer may still come (slow SSH, busy machine).
  (( _gwt_unanswered++ ))
  _gwt_catch_late
  return 1
}

# A late answer arrives as if it were typed, so catch it with a key binding.
# It is removed again as soon as it is used or a command starts: while it is
# there, a lone Escape can take longer to work in vi mode.
_gwt_catch_late() {
  (( ${#_gwt_old_keys} )) && return
  local map
  zle -N _gwt_late_reply
  for map in emacs viins vicmd; do
    # The command that puts back what was there ("undefined-key" if nothing).
    _gwt_old_keys[$map]=$(bindkey -M $map -L '\e]11;')
    bindkey -M $map '\e]11;' _gwt_late_reply
  done
}

_gwt_stop_catching() {
  local map
  for map in ${(k)_gwt_old_keys}; do eval "${_gwt_old_keys[$map]}"; done
  _gwt_old_keys=()
}

# The line editor just read the start of a late answer: read the rest and use it.
_gwt_late_reply() {
  local REPLY resp=$'\e]11;' c
  while read -rs -t 0.3 -k 1 c; do
    resp+=$c
    [[ $resp == *($'\a'|$'\e\\') ]] && break
  done
  _gwt_stop_catching
  if [[ -z $_gwt_base ]] && _gwt_parse_osc11 "$resp"; then
    _gwt_base=$REPLY
    _gwt_apply > /dev/tty
  fi
}

# --- main hook -------------------------------------------------------------

# Work out project, color, and background for $PWD (no output).
# Only the prompt hook passes "query": asking the terminal while a command
# runs would echo the reply onto the screen. Returns 1 if the background is
# not known yet; the project and color are always set.
_gwt_update() {
  _gwt_read_settings
  if [[ $PWD != $_gwt_pwd || -z $_gwt_index ]]; then
    _gwt_pwd=$PWD
    _gwt_project_root $PWD
    if [[ $REPLY != $_gwt_root || -z $_gwt_index ]]; then
      _gwt_root=$REPLY
      _gwt_index_for $_gwt_root
      _gwt_index=$REPLY
      _gwt_bg=
    fi
  fi
  [[ -n $_gwt_bg ]] && return 0
  if [[ -z $_gwt_base ]]; then
    if [[ -n $_gwt_set_base ]]; then
      _gwt_base=$_gwt_set_base
    elif [[ $1 != query ]] || (( _gwt_unanswered >= 2 )); then
      return 1   # a terminal that ignored the question twice won't answer
    elif _gwt_query_base; then
      _gwt_base=$REPLY
    else
      return 1
    fi
  fi
  _gwt_mix $_gwt_base ${_gwt_palette[_gwt_index]#*:} $_gwt_strength
  _gwt_bg=$REPLY
}

_gwt_apply() {
  (( _gwt_enabled )) || return 0
  # Re-sent on every prompt so the tint comes back after a program resets colors.
  # If the background is not known it is left alone: a guess could put a dark
  # background under a light theme's dark text.
  if ! _gwt_update $1; then
    :
  elif (( _gwt_strength > 0 )); then
    printf '\e]11;%s\e\\' $_gwt_bg
    _gwt_bg_sent=1
  elif (( _gwt_bg_sent )); then
    printf '\e]111\e\\'   # the strength was just set to 0
    _gwt_bg_sent=0
  fi
  printf '\e]12;%s\e\\' ${_gwt_palette[_gwt_index]#*:}
}

_gwt_precmd() {
  local REPLY   # helpers use it for results; keep the user's own $REPLY
  _gwt_apply query
}

# Look everything up again, and ask for the background again at the next prompt.
_gwt_forget() {
  _gwt_pwd= _gwt_root= _gwt_index= _gwt_base= _gwt_bg= _gwt_unanswered=0
}

# A gray that reads as a normal cursor on the base background.
_gwt_neutral_gray() {
  local b=${${_gwt_base:-#282c34}#\#}
  integer lum=$(( (0x${b[1,2]} * 299 + 0x${b[3,4]} * 587 + 0x${b[5,6]} * 114) / 1000 ))
  (( lum < 128 )) && REPLY='#c8c8c8' || REPLY='#3c3c3c'
}

_gwt_preexec() {
  _gwt_stop_catching
  (( _gwt_cursor_reset_pending )) || return 0
  _gwt_cursor_reset_pending=0
  printf '\e]112\e\\'
}

ghostty-tint() {
  local REPLY
  (( $# > 1 )) && set -- wrong   # "reset something" must not reset everything
  case $1 in
    status)
      _gwt_update
      local entry=${_gwt_palette[_gwt_index]}
      local root=$_gwt_root
      [[ -n $HOME && ( $root == $HOME || $root == $HOME/* ) ]] && root="~${root#$HOME}"
      print -r -- "${(U)entry%%:*}  ${entry#*:}  ${(V)root}"
      (( _gwt_enabled )) || print -r -- "(off in this shell)"
      (( _gwt_unanswered )) && [[ -z $_gwt_base ]] &&
        print -r -- "(background not tinted: the terminal didn't say what it is; set GHOSTTY_TINT_BASE)"
      return 0
      ;;
    reset)
      command rm -f -- $GHOSTTY_TINT_STATE
      _gwt_forget
      _gwt_apply
      ;;
    off)
      _gwt_enabled=0 _gwt_bg_sent=0
      # Ghostty keeps the last iCursorColor when the cursor color is reset
      # (OSC 112), so the border would stay. Set a gray cursor first (the
      # shader draws no border for gray), and reset it when the next command
      # starts, after Ghostty has drawn a frame with the gray.
      _gwt_neutral_gray
      printf '\e]111\e\\\e]12;%s\e\\' $REPLY
      _gwt_cursor_reset_pending=1
      ;;
    on)
      _gwt_enabled=1 _gwt_cursor_reset_pending=0
      _gwt_forget
      _gwt_apply
      ;;
    -h|--help|help)
      print "usage: ghostty-tint status|reset|off|on"
      ;;
    *)
      print -u2 "usage: ghostty-tint status|reset|off|on"
      return 1
      ;;
  esac
}

# Tab completion, if compinit ran before this file was sourced.
_gwt_complete() { (( CURRENT == 2 )) && compadd status reset off on; }
(( $+functions[compdef] )) && compdef _gwt_complete ghostty-tint

_gwt_read_settings

autoload -Uz add-zsh-hook
add-zsh-hook precmd _gwt_precmd
add-zsh-hook preexec _gwt_preexec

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
#   GHOSTTY_TINT_BASE       your normal background as #rrggbb. Default: asked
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
  [[ "$TERM_PROGRAM" == ghostty || "$TERM" == xterm-ghostty ]] || return 0
  # Inside tmux, escape sequences need passthrough wrapping; not supported yet.
  [[ -n "$TMUX" ]] && return 0
fi

zmodload zsh/mathfunc 2>/dev/null
zmodload zsh/zselect 2>/dev/null
zmodload zsh/datetime 2>/dev/null

(( ${+GHOSTTY_TINT_PALETTE} )) || typeset -ga GHOSTTY_TINT_PALETTE=(
  rose:#fb7185 orange:#fb923c amber:#fbbf24 lime:#a3e635
  emerald:#34d399 teal:#2dd4bf cyan:#22d3ee sky:#38bdf8
  indigo:#818cf8 violet:#a78bfa fuchsia:#e879f9 pink:#f472b6
)
: ${GHOSTTY_TINT_STRENGTH:=0.12}
: ${GHOSTTY_TINT_STATE:=${XDG_STATE_HOME:-$HOME/.local/state}/ghostty-window-tint/assignments}

typeset -g _gwt_enabled=1 _gwt_pwd= _gwt_root= _gwt_index= _gwt_base= _gwt_bg=
typeset -g _gwt_cursor_reset_pending=0 _gwt_unanswered=0
typeset -g _gwt_hues_key=
typeset -ga _gwt_hues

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

_gwt_hue() {  # #rrggbb -> hue in degrees (4 decimals)
  local hex=${1#\#}
  float r=$(( 0x${hex[1,2]} / 255.0 )) g=$(( 0x${hex[3,4]} / 255.0 )) b=$(( 0x${hex[5,6]} / 255.0 ))
  float mx=$(( r > g ? (r > b ? r : b) : (g > b ? g : b) ))
  float mn=$(( r < g ? (r < b ? r : b) : (g < b ? g : b) ))
  float d=$(( mx - mn )) h=0
  if (( d == 0 )); then REPLY=0.0000; return; fi
  if (( mx == r )); then
    h=$(( fmod((g - b) / d + 6.0, 6.0) ))
  elif (( mx == g )); then
    h=$(( (b - r) / d + 2 ))
  else
    h=$(( (r - g) / d + 4 ))
  fi
  printf -v REPLY '%.4f' $(( fmod(h * 60.0, 360.0) ))
}

_gwt_hue_distance() {
  float d=$(( abs($1 - $2) ))
  (( d > 180 )) && d=$(( 360 - d ))
  printf -v REPLY '%.4f' $d
}

# Palette hues, computed once per palette instead of on every new project.
_gwt_palette_hues() {
  [[ $_gwt_hues_key == "${GHOSTTY_TINT_PALETTE[*]}" ]] && return
  local i
  _gwt_hues=()
  for (( i = 1; i <= ${#GHOSTTY_TINT_PALETTE}; i++ )); do
    _gwt_hue ${GHOSTTY_TINT_PALETTE[i]#*:}
    _gwt_hues[i]=$REPLY
  done
  _gwt_hues_key="${GHOSTTY_TINT_PALETTE[*]}"
}

# Nearest git root above $1, stopping at $HOME. Falls back to $1 itself.
_gwt_project_root() {
  local dir=${1%/} home=${HOME%/}
  [[ -z $dir ]] && dir=/
  while :; do
    if [[ -e $dir/.git ]]; then REPLY=$dir; return; fi
    [[ $dir == $home || $dir == / ]] && break
    dir=${dir:h}
  done
  dir=${1%/}
  REPLY=${dir:-/}
}

# Assigned palette index for $1 from the state file, or empty. The first line
# for a root wins, so shells that raced to add the same project still agree.
_gwt_lookup() {
  local root=$1 line
  REPLY=
  [[ -r $GHOSTTY_TINT_STATE ]] || return 1
  for line in "${(@f)$(<$GHOSTTY_TINT_STATE)}"; do
    [[ ${line#*$'\t'} == $root ]] && { REPLY=${line%%$'\t'*}; return 0; }
  done
  return 1
}

# Palette index (1-based) for a project root, shared across all shells through
# the state file. The first N projects get N different colors, each one as far
# in hue as possible from the colors already taken.
_gwt_index_for() {
  local root=$1 line idx
  local -A taken
  if [[ -r $GHOSTTY_TINT_STATE ]]; then
    for line in "${(@f)$(<$GHOSTTY_TINT_STATE)}"; do
      [[ $line == *$'\t'* ]] || continue
      idx=${line%%$'\t'*}
      [[ ${line#*$'\t'} == $root ]] && { REPLY=$idx; return; }
      taken[$idx]=1
    done
  fi

  integer n=${#GHOSTTY_TINT_PALETTE} h i j
  _gwt_fnv1a $root; h=$REPLY
  integer pick=$(( h % n + 1 ))
  if (( ${#taken} > 0 && ${#taken} < n )); then
    _gwt_palette_hues
    local -a best
    float best_score=-1 min_d d
    for (( i = 1; i <= n; i++ )); do
      (( ${+taken[$i]} )) && continue
      min_d=360
      for j in ${(k)taken}; do
        (( j < 1 || j > n )) && continue
        d=$(( abs(_gwt_hues[i] - _gwt_hues[j]) ))
        (( d > 180 )) && d=$(( 360 - d ))
        (( d < min_d )) && min_d=$d
      done
      if (( min_d > best_score )); then
        best_score=$min_d best=($i)
      elif (( min_d == best_score )); then
        best+=($i)
      fi
    done
    (( ${#best} )) && pick=${best[$(( h % ${#best} + 1 ))]}
  fi

  [[ -d ${GHOSTTY_TINT_STATE:h} ]] || command mkdir -p -- ${GHOSTTY_TINT_STATE:h} 2>/dev/null
  print -r -- "$pick"$'\t'"$root" >> $GHOSTTY_TINT_STATE 2>/dev/null
  # Another shell may have added this root at the same moment; use its line
  # if it came first.
  _gwt_lookup $root && return
  REPLY=$pick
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
  local resp= c
  float -F left end=$(( EPOCHREALTIME + 0.3 ))
  # Ctrl-C here would stop the wait and leave the answer to be typed into the
  # prompt, so it is ignored for this moment.
  setopt local_options local_traps
  trap '' INT
  printf '\e]111\e\\\e]11;?\e\\' > /dev/tty
  while (( (left = end - EPOCHREALTIME) > 0 )); do
    read -rs -t $left -k 1 c < /dev/tty || break
    resp+=$c
    [[ $resp == *$'\e]11;'*($'\a'|$'\e\\') ]] && break
  done
  _gwt_typeahead "$resp"
  _gwt_clean_typed "$REPLY"
  [[ -n $REPLY ]] && print -z -- "$REPLY"
  _gwt_parse_osc11 "$resp" && return 0

  # The answer may still come (slow SSH, busy machine). It would then arrive as
  # if it were typed, so catch it with a key binding.
  (( _gwt_unanswered++ ))
  local map
  zle -N _gwt_late_reply
  for map in emacs viins vicmd; do bindkey -M $map '\e]11;' _gwt_late_reply; done
  return 1
}

# The line editor just read the start of a late answer: read the rest and use it.
_gwt_late_reply() {
  local REPLY resp=$'\e]11;' c
  while read -rs -t 0.3 -k 1 c; do
    resp+=$c
    [[ $resp == *($'\a'|$'\e\\') ]] && break
  done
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
    if [[ -n $GHOSTTY_TINT_BASE ]]; then
      _gwt_base=$GHOSTTY_TINT_BASE
    elif [[ $1 != query ]] || (( _gwt_unanswered >= 2 )); then
      return 1   # a terminal that ignored the question twice won't answer
    elif _gwt_query_base; then
      _gwt_base=$REPLY
    else
      return 1
    fi
  fi
  _gwt_mix $_gwt_base ${GHOSTTY_TINT_PALETTE[_gwt_index]#*:} $GHOSTTY_TINT_STRENGTH
  _gwt_bg=$REPLY
}

_gwt_apply() {
  (( _gwt_enabled )) || return 0
  # Re-sent on every prompt so the tint comes back after a program resets colors.
  # If the background is not known it is left alone: a guess could put a dark
  # background under a light theme's dark text.
  if _gwt_update $1 && (( GHOSTTY_TINT_STRENGTH > 0 )); then
    printf '\e]11;%s\e\\' $_gwt_bg
  fi
  printf '\e]12;%s\e\\' ${GHOSTTY_TINT_PALETTE[_gwt_index]#*:}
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
  (( _gwt_cursor_reset_pending )) || return 0
  _gwt_cursor_reset_pending=0
  printf '\e]112\e\\'
}

ghostty-tint() {
  local REPLY
  case $1 in
    status)
      _gwt_update
      local entry=${GHOSTTY_TINT_PALETTE[_gwt_index]}
      print -r -- "${(U)entry%%:*}  ${entry#*:}  ${_gwt_root/#$HOME/~}"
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
      _gwt_enabled=0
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
    *)
      print "usage: ghostty-tint status|reset|off|on"
      return 1
      ;;
  esac
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd _gwt_precmd
add-zsh-hook preexec _gwt_preexec

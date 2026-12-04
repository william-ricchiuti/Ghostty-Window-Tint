# Ghostty Window Tint
#
# Project-aware window tinting for Ghostty, ported from Wezterm-Window-Tint.
# Source this file from ~/.zshrc. On every prompt it finds the project for the
# current directory (its git root, or the directory itself) and tells Ghostty:
#
#   OSC 11  background = a dark blend of the project color. With Ghostty's
#           default macOS titlebar ("transparent"), the titlebar follows it.
#   OSC 12  cursor color = the project color. The optional border shader
#           (shaders/window-tint-border.glsl) reads this as iCursorColor.
#
# Settings (set before sourcing):
#   GHOSTTY_TINT_STRENGTH   how much of the project color goes into the
#                           background, 0 to 1. Default 0.12. 0 = no bg tint.
#   GHOSTTY_TINT_BASE       your normal background as #rrggbb. Default: asked
#                           from Ghostty once per shell.
#   GHOSTTY_TINT_PALETTE    array of name:#rrggbb entries.
#   GHOSTTY_TINT_STATE      file that stores project -> color assignments.
#
# Commands: ghostty-tint status | reset | off | on

[[ -o interactive ]] || return 0
if [[ -z "$GHOSTTY_TINT_FORCE" ]]; then
  [[ "$TERM_PROGRAM" == ghostty || "$TERM" == xterm-ghostty ]] || return 0
  # Inside tmux, escape sequences need passthrough wrapping; not supported yet.
  [[ -n "$TMUX" ]] && return 0
fi

zmodload zsh/mathfunc 2>/dev/null

(( ${+GHOSTTY_TINT_PALETTE} )) || typeset -ga GHOSTTY_TINT_PALETTE=(
  rose:#fb7185 orange:#fb923c amber:#fbbf24 lime:#a3e635
  emerald:#34d399 teal:#2dd4bf cyan:#22d3ee sky:#38bdf8
  indigo:#818cf8 violet:#a78bfa fuchsia:#e879f9 pink:#f472b6
)
: ${GHOSTTY_TINT_STRENGTH:=0.12}
: ${GHOSTTY_TINT_STATE:=${XDG_STATE_HOME:-$HOME/.local/state}/ghostty-window-tint/assignments}

typeset -g _gwt_enabled=1 _gwt_pwd= _gwt_root= _gwt_index= _gwt_base= _gwt_bg=

# --- helpers ---------------------------------------------------------------

# 32-bit FNV-1a, same idea as the WezTerm plugin.
_gwt_fnv1a() {
  local s=$1 ch i
  integer h=2166136261
  for (( i = 1; i <= ${#s}; i++ )); do
    ch=${s[i]}
    (( h = ((h ^ #ch) * 16777619) & 4294967295 ))
  done
  print -r -- $(( [#10] h ))
}

_gwt_hue() {  # #rrggbb -> hue in degrees
  local hex=${1#\#}
  float r=$(( 0x${hex[1,2]} / 255.0 )) g=$(( 0x${hex[3,4]} / 255.0 )) b=$(( 0x${hex[5,6]} / 255.0 ))
  float mx=$(( r > g ? (r > b ? r : b) : (g > b ? g : b) ))
  float mn=$(( r < g ? (r < b ? r : b) : (g < b ? g : b) ))
  float d=$(( mx - mn )) h=0
  if (( d == 0 )); then printf '%.4f\n' 0; return; fi
  if (( mx == r )); then
    h=$(( fmod((g - b) / d + 6.0, 6.0) ))
  elif (( mx == g )); then
    h=$(( (b - r) / d + 2 ))
  else
    h=$(( (r - g) / d + 4 ))
  fi
  printf '%.4f\n' $(( fmod(h * 60.0, 360.0) ))
}

_gwt_hue_distance() {
  float d=$(( abs($1 - $2) ))
  (( d > 180 )) && d=$(( 360 - d ))
  printf '%.4f\n' $d
}

# Nearest git root above $1, stopping at $HOME. Falls back to $1 itself.
_gwt_project_root() {
  local dir=${1%/} home=${HOME%/}
  [[ -z $dir ]] && dir=/
  while :; do
    if [[ -e $dir/.git ]]; then print -r -- $dir; return; fi
    [[ $dir == $home || $dir == / ]] && break
    dir=${dir:h}
  done
  dir=${1%/}
  print -r -- ${dir:-/}
}

# Palette index (1-based) for a project root, shared across all shells through
# the state file. The first N projects get N different colors, each one as far
# in hue as possible from the colors already taken.
_gwt_index_for() {
  local root=$1 line idx r
  local -A taken
  local -a lines
  if [[ -r $GHOSTTY_TINT_STATE ]]; then
    lines=("${(@f)$(<$GHOSTTY_TINT_STATE)}")
    for line in $lines; do
      idx=${line%%$'\t'*} r=${line#*$'\t'}
      [[ $r == $root ]] && { print $idx; return; }
      taken[$idx]=1
    done
  fi

  integer n=${#GHOSTTY_TINT_PALETTE} h=$(_gwt_fnv1a $root) i j
  integer pick=$(( h % n + 1 ))
  if (( ${#taken} > 0 && ${#taken} < n )); then
    local -a hues best
    for (( i = 1; i <= n; i++ )); do hues[i]=$(_gwt_hue ${GHOSTTY_TINT_PALETTE[i]#*:}); done
    float best_score=-1 min_d d
    for (( i = 1; i <= n; i++ )); do
      (( ${+taken[$i]} )) && continue
      min_d=360
      for j in ${(k)taken}; do
        (( j > n )) && continue
        d=$(_gwt_hue_distance $hues[i] $hues[j])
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

  mkdir -p ${GHOSTTY_TINT_STATE:h} 2>/dev/null
  print -r -- "$pick"$'\t'"$root" >> $GHOSTTY_TINT_STATE 2>/dev/null
  print $pick
}

_gwt_mix() {  # base accent t -> #rrggbb
  local a=${1#\#} b=${2#\#} out=\# k
  float t=$3
  for k in 1 3 5; do
    integer x=$(( 0x${a[k,k+1]} )) y=$(( 0x${b[k,k+1]} ))
    out+=${(l:2::0:)$(( [##16] int(x + (y - x) * t + 0.5) ))}
  done
  print -r -- ${(L)out}
}

# Ask Ghostty for its configured background (after clearing any earlier tint).
_gwt_query_base() {
  [[ -t 0 && -t 1 ]] || return 1
  local resp= c
  printf '\e]111\e\\\e]11;?\e\\' > /dev/tty
  while read -rs -t 0.3 -k 1 c < /dev/tty; do
    resp+=$c
    [[ $c == $'\a' || $resp == *$'\e\\' ]] && break
  done
  if [[ $resp =~ 'rgb:([0-9a-fA-F]+)/([0-9a-fA-F]+)/([0-9a-fA-F]+)' ]]; then
    print -r -- "#${match[1][1,2]}${match[2][1,2]}${match[3][1,2]}"
    return 0
  fi
  return 1
}

# --- main hook -------------------------------------------------------------

_gwt_apply() {
  (( _gwt_enabled )) || return 0

  if [[ $PWD != $_gwt_pwd ]]; then
    _gwt_pwd=$PWD
    local root=$(_gwt_project_root $PWD)
    if [[ $root != $_gwt_root ]]; then
      _gwt_root=$root
      _gwt_index=$(_gwt_index_for $root)
      if [[ -z $_gwt_base ]]; then
        _gwt_base=${GHOSTTY_TINT_BASE:-$(_gwt_query_base)}
        : ${_gwt_base:=#282c34}
      fi
      local accent=${GHOSTTY_TINT_PALETTE[_gwt_index]#*:}
      _gwt_bg=$(_gwt_mix $_gwt_base $accent $GHOSTTY_TINT_STRENGTH)
    fi
  fi

  local accent=${GHOSTTY_TINT_PALETTE[_gwt_index]#*:}
  # Re-sent on every prompt so the tint comes back after a program resets colors.
  if (( GHOSTTY_TINT_STRENGTH > 0 )); then
    printf '\e]11;%s\e\\' $_gwt_bg
  fi
  printf '\e]12;%s\e\\' $accent
}

ghostty-tint() {
  case $1 in
    status)
      local entry=${GHOSTTY_TINT_PALETTE[_gwt_index]}
      print -r -- "${(U)entry%%:*}  ${entry#*:}  ${_gwt_root/#$HOME/~}"
      ;;
    reset)
      rm -f $GHOSTTY_TINT_STATE
      _gwt_pwd= _gwt_root=
      _gwt_apply
      ;;
    off)
      _gwt_enabled=0
      printf '\e]111\e\\\e]112\e\\'
      ;;
    on)
      _gwt_enabled=1 _gwt_pwd= _gwt_root=
      _gwt_apply
      ;;
    *)
      print "usage: ghostty-tint status|reset|off|on"
      return 1
      ;;
  esac
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd _gwt_apply

# Unit tests for ghostty-window-tint.zsh. Runs headless; no Ghostty needed.
# Usage: zsh -f -i tests/run.zsh   (-i because the script only loads in interactive shells)

typeset -g ROOT=${0:A:h:h}
typeset -g TMP=$(mktemp -d)
trap 'rm -rf $TMP' EXIT

export HOME=$TMP/home GHOSTTY_TINT_FORCE=1 GHOSTTY_TINT_BASE='#282c34'
mkdir -p $HOME/code/{alpha,beta,gamma}/sub $HOME/notes "$HOME/code/with space/.git"
for p in alpha beta gamma; do mkdir $HOME/code/$p/.git; done
touch $HOME/code/gamma/.git.tmp   # noise
# A worktree-style repo, where .git is a file instead of a directory.
mkdir -p $HOME/code/worktree && print 'gitdir: /elsewhere' > $HOME/code/worktree/.git

source $ROOT/ghostty-window-tint.zsh

integer fails=0 passes=0
check() {  # name expected actual
  if [[ $2 == $3 ]]; then (( passes++ )); else (( fails++ )); print -r -- "FAIL $1: expected [$2] got [$3]"; fi
}

check fnv1a           440920331                  "$(_gwt_fnv1a abc)"
check hue-red         0.0000                     "$(_gwt_hue '#ff0000')"
check hue-sky         198.4375                   "$(_gwt_hue '#38bdf8')"
check hue-distance    20.0000                    "$(_gwt_hue_distance 350 10)"
check mix-zero        '#282c34'                  "$(_gwt_mix '#282c34' '#fb7185' 0)"
check mix-one         '#fb7185'                  "$(_gwt_mix '#282c34' '#fb7185' 1)"
check mix-012         '#41343e'                  "$(_gwt_mix '#282c34' '#fb7185' 0.12)"
check root-subdir     $HOME/code/alpha           "$(_gwt_project_root $HOME/code/alpha/sub)"
check root-nongit     $HOME/notes                "$(_gwt_project_root $HOME/notes)"
check root-trailing   $HOME/code/beta            "$(_gwt_project_root $HOME/code/beta/)"
check root-home       $HOME                      "$(_gwt_project_root $HOME)"
check root-slash      /                          "$(_gwt_project_root /)"
check root-space      "$HOME/code/with space"    "$(_gwt_project_root "$HOME/code/with space")"
check root-worktree   $HOME/code/worktree        "$(_gwt_project_root $HOME/code/worktree)"

# Distinct colors for the first projects, and stable on repeat.
local -a idx
for d in alpha beta gamma; do idx+=$(_gwt_index_for $HOME/code/$d); done
local -a uniq=(${(u)idx})
check distinct-3      3                          "${#uniq}"
check stable          $idx[1]                    "$(_gwt_index_for $HOME/code/alpha)"
check state-lines     3                          "$(wc -l < $GHOSTTY_TINT_STATE | tr -d ' ')"

# Twelve projects -> twelve different colors.
rm -f $GHOSTTY_TINT_STATE; idx=()
for i in {1..12}; do idx+=$(_gwt_index_for /p$i); done
uniq=(${(u)idx})
check distinct-12     12                         "${#uniq}"

# Escape sequences emitted at the prompt.
cd $HOME/code/beta
out=$(_gwt_apply)
[[ $out == *$'\e]11;#'* ]]; check osc11 0 $?
[[ $out == *$'\e]12;#'* ]]; check osc12 0 $?
GHOSTTY_TINT_STRENGTH=0
_gwt_pwd= _gwt_root=
out=$(_gwt_apply)
[[ $out == *$'\e]11;'* ]]; check strength-0-no-osc11 1 $?

print "passed $passes, failed $fails"
(( fails == 0 ))

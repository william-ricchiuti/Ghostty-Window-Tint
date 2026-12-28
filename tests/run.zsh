# Unit tests for ghostty-window-tint.zsh. Runs headless; no Ghostty needed.
# Usage: zsh -f -i tests/run.zsh   (-i because the script only loads in interactive shells)

typeset -g ROOT=${0:A:h:h}
typeset -g TMP=$(mktemp -d)
[[ -d $TMP ]] || { print -u2 "no temporary folder, stopping"; exit 1 }

# Forget the settings of the shell that runs this. With XDG_STATE_HOME or
# GHOSTTY_TINT_STATE exported, the tests below would delete your saved colors.
unset -m 'GHOSTTY_TINT_*' 'XDG_*'
export HOME=$TMP/home GHOSTTY_TINT_FORCE=1 GHOSTTY_TINT_BASE='#282c34'
mkdir -p $HOME/code/{alpha,beta,gamma}/sub $HOME/notes "$HOME/code/with space/.git"
for p in alpha beta gamma; do mkdir $HOME/code/$p/.git; done
touch $HOME/code/gamma/.git.tmp   # noise
# A worktree-style repo, where .git is a file instead of a directory.
mkdir -p $HOME/code/worktree && print 'gitdir: /elsewhere' > $HOME/code/worktree/.git

typeset -g SCRIPT=${GWT_TEST_SCRIPT:-$ROOT/ghostty-window-tint.zsh}  # override to test another copy
source $SCRIPT
# A second guard: nothing below may run on a state file outside the test folder.
[[ $GHOSTTY_TINT_STATE == $TMP/?* ]] || { print -u2 "state file is $GHOSTTY_TINT_STATE, stopping"; exit 1 }

integer fails=0 passes=0
check() {  # name expected actual
  if [[ $2 == $3 ]]; then (( passes++ )); else (( fails++ )); print -r -- "FAIL $1: expected [$2] got [$3]"; fi
}
r() { "$@"; print -r -- "$REPLY"; }  # run a REPLY-returning helper, print the result

check fnv1a           440920331                  "$(r _gwt_fnv1a abc)"
check hue-red         0.                         "$(r _gwt_hue '#ff0000')"
check hue-sky         198.4375                   "$(r _gwt_hue '#38bdf8')"
check mix-zero        '#282c34'                  "$(r _gwt_mix '#282c34' '#fb7185' 0)"
check mix-one         '#fb7185'                  "$(r _gwt_mix '#282c34' '#fb7185' 1)"
check mix-012         '#41343e'                  "$(r _gwt_mix '#282c34' '#fb7185' 0.12)"
check root-subdir     $HOME/code/alpha           "$(r _gwt_project_root $HOME/code/alpha/sub)"
check root-nongit     $HOME/notes                "$(r _gwt_project_root $HOME/notes)"
check root-trailing   $HOME/code/beta            "$(r _gwt_project_root $HOME/code/beta/)"
check root-home       $HOME                      "$(r _gwt_project_root $HOME)"
check root-slash      /                          "$(r _gwt_project_root /)"
check root-space      "$HOME/code/with space"    "$(r _gwt_project_root "$HOME/code/with space")"
check root-worktree   $HOME/code/worktree        "$(r _gwt_project_root $HOME/code/worktree)"
# A shell started in a deleted folder has "." as $PWD. The search for .git never
# ended there, and the shell hung before its first prompt.
gone=$(cd $HOME/notes; ulimit -t 1; zsh -f -c "${functions[_gwt_project_root]}"$'\nprint -r -- $REPLY' x . 2>/dev/null)
check root-of-deleted-folder .                   "$gone"

# Distinct colors for the first projects, and stable on repeat.
local -a idx
for d in alpha beta gamma; do idx+=$(r _gwt_index_for $HOME/code/$d); done
local -a uniq=(${(u)idx})
check distinct-3      3                          "${#uniq}"
check stable          $idx[1]                    "$(r _gwt_index_for $HOME/code/alpha)"
check state-lines     3                          "$(wc -l < $GHOSTTY_TINT_STATE | tr -d ' ')"

# Twelve projects -> twelve different colors.
rm -f $GHOSTTY_TINT_STATE; idx=()
for i in {1..12}; do idx+=$(r _gwt_index_for /p$i); done
uniq=(${(u)idx})
check distinct-12     12                         "${#uniq}"

# In a language with a decimal comma (German, French, ...) every new project
# failed with "division by zero". macOS has de_DE; on Linux, build it if possible.
[[ $OSTYPE == darwin* ]] || { mkdir $TMP/loc; localedef -i de_DE -f UTF-8 $TMP/loc/de_DE.UTF-8 } &>/dev/null
[[ -d $TMP/loc/de_DE.UTF-8 ]] && export LOCPATH=$TMP/loc
comma=$(LC_ALL=de_DE.UTF-8; printf '%.1f' 1.5 2>/dev/null)
if [[ $comma == 1,5 ]]; then
  picks() { rm -f $GHOSTTY_TINT_STATE; _gwt_hues=(); for i in {1..12}; do r _gwt_index_for /p$i; done }
  check decimal-comma "$(LC_ALL=C; picks 2>&1)" "$(LC_ALL=de_DE.UTF-8; picks 2>&1)"
else
  print "skipped decimal-comma: no de_DE.UTF-8 here"
fi
unset LOCPATH

# Escape sequences emitted at the prompt.
cd $HOME/code/beta
out=$(_gwt_apply)
[[ $out == *$'\e]11;#'* ]]; check osc11 0 $?
[[ $out == *$'\e]12;#'* ]]; check osc12 0 $?
# Every byte, for a known color: rose at 12% over #282c34.
print -r -- $'1\t'$HOME/code/alpha > $GHOSTTY_TINT_STATE; cd $HOME/code/alpha
check exact-sequences $'\e]11;#41343e\e\\\e]12;#fb7185\e\\' "$(_gwt_apply)"
GHOSTTY_TINT_STRENGTH=0
_gwt_pwd= _gwt_root=
out=$(_gwt_apply)
[[ $out == *$'\e]11;'* ]]; check strength-0-no-osc11 1 $?

# --- regressions -----------------------------------------------------------

# Helpers must not need a subshell: the background query only works when it
# runs in the shell itself (it checks for a terminal). It used to be called as
# $(_gwt_query_base), where stdout is a pipe, so it never ran.
[[ ${functions[_gwt_update]} != *'$('* && ${functions[_gwt_apply]} != *'$('* ]]
check no-subshell-in-prompt-path 0 $?

check parse-osc11-st     '#f4f1ea'  "$(r _gwt_parse_osc11 $'\e]11;rgb:f4f4/f1f1/eaea\e\\')"
check parse-osc11-bel    '#1e1e2e'  "$(r _gwt_parse_osc11 $'\e]11;rgb:1e1e/1e1e/2e2e\a')"
check typeahead-before   'ls -la'   "$(r _gwt_typeahead $'ls -la\e]11;rgb:1e1e/1e1e/2e2e\e\\')"
check typeahead-none     ''         "$(r _gwt_typeahead $'\e]11;rgb:1e1e/1e1e/2e2e\a')"
check typeahead-noreply  'gi'       "$(r _gwt_typeahead 'gi')"

# Status right after cd (same command line) reports the new project.
cd $HOME/code/alpha && out=$(ghostty-tint status); cd $HOME
[[ $out == *code/alpha ]]; check status-after-cd 0 $?

# Two shells adding the same new project at once: both must end up with the
# first line written to the state file.
rm -f $GHOSTTY_TINT_STATE
print -r -- $'7\t/raced' >> $GHOSTTY_TINT_STATE
print -r -- $'2\t/raced' >> $GHOSTTY_TINT_STATE
check race-first-line-wins 7 "$(r _gwt_index_for /raced)"

# off: a gray cursor right away (clears the border), the real reset at the
# next command, and nothing from the prompt hook while off.
cd $HOME/code/alpha; _gwt_apply >/dev/null
out=$(ghostty-tint off; print -n '|'; _gwt_apply; print -n '|'; _gwt_preexec; print -n '|'; _gwt_preexec)
check off-forgets-background 0 "$(_gwt_bg_sent=1; ghostty-tint off >/dev/null; print $_gwt_bg_sent)"
check off-sequence $'\e]111\e\\\e]12;#c8c8c8\e\\||\e]112\e\\|' "$out"
ghostty-tint on >/dev/null; cd $HOME
# On a light background the gray is dark.
check off-gray-light '#3c3c3c' "$(_gwt_base='#f4f1ea'; r _gwt_neutral_gray)"
check off-gray-middle '#3c3c3c' "$(_gwt_base='#a0a0a0'; r _gwt_neutral_gray)"

# End to end in a real pty: the shell asks for the background, the "terminal"
# answers, and keys typed before the answer end up on the command line.
zmodload zsh/zpty
unset GHOSTTY_TINT_BASE
cat > $TMP/child.zsh <<CHILD
source $SCRIPT
_gwt_precmd >/dev/null
read -z line
print -r -- "BASE=\$_gwt_base LINE=[\$line] END"
CHILD
zpty -b gwt "env -u GHOSTTY_TINT_BASE HOME=$HOME GHOSTTY_TINT_FORCE=1 GHOSTTY_TINT_STATE=$TMP/pty-state zsh -f -i $TMP/child.zsh"
buf=
for i in {1..100}; do zpty -r -t gwt chunk 2>/dev/null && buf+=$chunk; [[ $buf == *$'\e]11;?'* ]] && break; sleep 0.02; done
[[ $buf == *$'\e]11;?'* ]]; check pty-query-sent 0 $?
zpty -w -n gwt $'git st\e]11;rgb:f4f4/f1f1/eaea\e\\'
for i in {1..100}; do zpty -r -t gwt chunk 2>/dev/null && buf+=$chunk; [[ $buf == *END* ]] && break; sleep 0.02; done
[[ $buf == *'BASE=#f4f1ea '* ]]; check pty-base-from-terminal 0 $?
[[ $buf == *'LINE=[git st]'* ]]; check pty-typeahead-kept 0 $?
zpty -d gwt

# A full command line typed before the first prompt must not be read by the
# query: skip the query, leave the line for the shell, ask at the next prompt.
cat > $TMP/child2.zsh <<CHILD
sleep 0.3
source $SCRIPT
_gwt_precmd >/dev/null
print -r -- "FIRST base=[\$_gwt_base]"
read -r line
print -r -- "LINE=[\$line] END"
CHILD
zpty -b gwt2 "env -u GHOSTTY_TINT_BASE HOME=$HOME GHOSTTY_TINT_FORCE=1 GHOSTTY_TINT_STATE=$TMP/pty-state2 zsh -f -i $TMP/child2.zsh"
zpty -w gwt2 'echo typed-ahead'
buf=
for i in {1..100}; do zpty -r -t gwt2 chunk 2>/dev/null && buf+=$chunk; [[ $buf == *END* ]] && break; sleep 0.02; done
[[ $buf != *$'\e]11;?'* && $buf == *'FIRST base=[]'* ]]; check pty-fullline-skips-query 0 $?
[[ $buf == *'LINE=[echo typed-ahead] END'* ]]; check pty-fullline-left-for-shell 0 $?
zpty -d gwt2

# Commands never ask the terminal (the reply would be echoed as garbage like
# ^[]11;rgb:...): status and on work before the background is known, and the
# next prompt asks.
cat > $TMP/child3.zsh <<CHILD
source $SCRIPT
cd $HOME/code/beta
ghostty-tint status
ghostty-tint on
print -r -- "BG=[\$_gwt_bg] END"
CHILD
zpty -b gwt3 "env -u GHOSTTY_TINT_BASE HOME=$HOME GHOSTTY_TINT_FORCE=1 GHOSTTY_TINT_STATE=$TMP/pty-state3 zsh -f -i $TMP/child3.zsh"
buf=
for i in {1..100}; do zpty -r -t gwt3 chunk 2>/dev/null && buf+=$chunk; [[ $buf == *END* ]] && break; sleep 0.02; done
[[ $buf != *$'\e]11;?'* ]]; check commands-never-query 0 $?
[[ $buf == *'~/code/beta'* && $buf == *'BG=[] END'* ]]; check status-without-base 0 $?
zpty -d gwt3

# --- a real shell with a real .zshrc ---------------------------------------

seen() { local rest=${buf//"$1"/}; REPLY=$(( (${#buf} - ${#rest}) / ${#1} )); }  # how often $1 is in $buf
asked() { r seen $'\e]11;?'; }

# session [-r reply] [-s script] [-a after] before line...
# Starts an interactive zsh whose .zshrc runs $before, sources the script and
# then runs $after. This test plays the terminal: it answers the background
# question with $reply (default: a dark background; "none" = stay silent; at a
# "|" it pauses),
# waits for each prompt, and types each line. Everything the shell wrote ends
# up in $buf.
session() {
  local dark=$'\e]11;rgb:1e1e/1e1e/2e2e\e\\'
  local reply=$dark script=$SCRIPT after= opt OPTARG OPTIND=1
  while getopts r:s:a: opt; do
    case $opt in
      r) reply=$OPTARG ;;
      s) script=$OPTARG ;;
      a) after=$OPTARG ;;
    esac
  done
  shift $(( OPTIND - 1 ))
  local zd=$(mktemp -d $TMP/zd.XXXX) chunk line
  print -r -- "unsetopt promptsp; unset zle_bracketed_paste
PROMPT='[%?]READY '
$1
${SOURCE_CMD:-source} ${(q)script}
$after" > $zd/.zshrc
  shift
  integer prompts=0 answered=0 i
  buf=
  zpty -b sess "env -u GHOSTTY_TINT_BASE HOME=$HOME ZDOTDIR=$zd TERM=xterm-256color GHOSTTY_TINT_FORCE=1 GHOSTTY_TINT_STATE=$zd/state zsh -d -i"
  for line in "$@" ''; do
    (( prompts++ ))
    for i in {1..600}; do
      zpty -r -t sess chunk 2>/dev/null && buf+=$chunk || sleep 0.005
      seen $'\e]11;?'
      if [[ $reply != none ]] && (( REPLY > answered )); then
        (( answered++ ))
        [[ $reply == $'\x03' ]] && { zpty -w -n sess $reply; reply=$dark; }
        sleep ${SLOW:-0}
        zpty -w -n sess ${reply%%\|*}
        [[ $reply == *\|* ]] && { sleep 0.25; zpty -w -n sess ${reply#*\|}; }
      fi
      seen READY; (( REPLY >= prompts )) && break
    done
    [[ -n $line ]] && zpty -w sess $line
  done
  zpty -d sess
}


# These .zshrc settings change what the script's own code would mean. Whatever
# is set, before or after the source line, the shell must start without errors
# and tint both projects exactly as it does with no options set.
cd $HOME/code
two=('cd alpha' 'cd ../beta')
session '' $two
tints() { print -r -- ${(M)${(ps:\e:)buf}:#\]1[12];\#*}; }   # colors sent
plain=$(tints)
check session-tints 6 ${#${=plain}}
for o in extended_glob ksh_arrays ksh_glob sh_glob no_unset no_clobber bash_rematch \
         warn_create_global warn_nested_var glob_subst sh_word_split err_return posix_builtins; do
  session "setopt $o" $two
  check option-before-$o "$plain" "$(tints)"
  [[ $buf == *(_gwt_|command\ not|window-tint.zsh:)* ]]; check option-before-quiet-$o 1 $?
  session -a "setopt $o" '' $two
  check option-after-$o "$plain" "$(tints)"
  [[ $buf == *(_gwt_|command\ not|window-tint.zsh:)* ]]; check option-after-quiet-$o 1 $?
done

# Aliases for the commands the script uses must not end up inside it.
session "alias print='print BAD' printf='printf BAD' rm='echo BAD' mkdir='mkdir -v' local='echo BAD'" $two
check aliases "$plain" "$(tints)"
[[ $buf == *(BAD|created directory)* ]]; check aliases-unused 1 $?

# off and on in a real shell: gray cursor, then the real reset when the next
# command starts, then no tint until "on".
session '' 'ghostty-tint off' 'print o''ne' 'ghostty-tint on' :
[[ $buf == *$'\e]12;#c8c8c8\e\\'*READY*$'\e]112\e\\'*one*READY*$'\e]11;#'* ]]; check off-then-command 0 $?
[[ ${${buf#*$'\e]12;#c8c8c8'}%%one*} == *$'\e]12;'* ]]; check off-stays-off 1 $?

# The user's $REPLY, $match and exit status survive a prompt, and their
# options are left as they were.
session -a 'REPLY=mine match=(m) mbegin=(7)' 'setopt ksh_arrays no_clobber' 'cd alpha' \
  'print "<$REPLY ${match[0]} ${mbegin[0]} ${options[ksharrays]} ${options[clobber]} ${options[aliases]}>"' '(exit 3)'
[[ $buf == *'<mine m 7 on off on>'* ]]; check user-variables-kept 0 $?
[[ $buf == *'[3]READY '* ]]; check exit-status-kept 0 $?

# Ways people load it: twice, by a path with spaces, through a symlink, from
# inside a plugin manager's function, and compiled.
mkdir -p "$TMP/my plugins/tint"; cp $SCRIPT "$TMP/my plugins/tint/tint.zsh"
ln -s "$TMP/my plugins/tint/tint.zsh" $TMP/link.zsh
session -s "$TMP/my plugins/tint/tint.zsh" '' $two;      check load-path-with-space "$plain" "$(tints)"
session -s $TMP/link.zsh '' $two;                        check load-symlink "$plain" "$(tints)"
session -a "source ${(q)SCRIPT}" '' $two;                check load-twice "$plain" "$(tints)"
SOURCE_CMD=plug session 'plug() { setopt local_options ksh_arrays; builtin source "$1"; }' $two
check load-from-function "$plain" "$(tints)"
zcompile "$TMP/my plugins/tint/tint.zsh"
session -s "$TMP/my plugins/tint/tint.zsh" 'setopt extended_glob ksh_arrays' $two
check load-compiled "$plain" "$(tints)"

# Ways where there is no file of our own to load a second time. .zshrc must not
# run twice, and what it sets later must stay.
for how in "source <(cat $SCRIPT)" "eval \"\$(<$SCRIPT)\"" "$(<$SCRIPT)"; do
  SOURCE_CMD=: session -a 'setopt no_clobber; print RC-RAN' "$how" $two 'print "<${options[clobber]}>"'
  n=${${how%% *}/\#/pasted}
  check load-$n-once 1 "$(r seen RC-RAN)"
  check load-$n-tints 8 ${#${=$(tints)}}
  [[ $buf == *'<off>'* && $buf != *(_gwt_|parse\ error|not\ found)* ]]; check load-$n-quiet 0 $?
done

# --- the state file --------------------------------------------------------

S=$GHOSTTY_TINT_STATE
slots() { local d; for d in "$@"; do _gwt_index_for $d; print -n -- "$REPLY "; done; }
fill() { rm -f $S; for i in {1..12}; do print -r -- "$i"$'\t'"$TMP/full/p$i" >> $S; done; }
mkdir -p $TMP/full/p{1..12} $TMP/new/{1..12}

# The picks for these 12 paths must never change: people know their projects
# by these colors.
rm -f $S
check first-12-unchanged '12 5 9 4 2 11 8 1 10 3 6 7 ' "$(slots /work/p{1..12})"

# With all 12 taken by folders that exist, the next ones share the least used.
fill
idx=($(slots $TMP/new/{1..12}))
uniq=(${(u)idx})
check full-shares-evenly 12 "${#uniq}"
# Folders that are gone give their color to new projects, but keep it
# themselves in case they come back.
fill; rmdir $TMP/full/p4 $TMP/full/p9
idx=($(slots $TMP/new/{1..2}))
check deleted-folders-reused '4 9' "${(on)idx}"
check deleted-folder-keeps-color 4 "$(r _gwt_index_for $TMP/full/p4)"
# Folders under /Volumes are not looked at: a network disk that went away would
# hang the prompt. They count as still there.
mkdir -p $TMP/full/p{4,9}; rm -f $S
for i in {1..11}; do print -r -- "$i"$'\t'"/Volumes/nas/p$i" >> $S; done
print -r -- $'12\t/gone/p12' >> $S
check volumes-count-as-there 12 "$(r _gwt_index_for $TMP/new/1)"
# A free color comes first, even if there are deleted folders.
rm -f $S; for i in {1..11}; do print -r -- "$i"$'\t'/gone/$i >> $S; done
check free-color-first 12 "$(r _gwt_index_for /new/1)"

# A saved index that doesn't fit the palette (it was shorter, or the file is
# damaged): the project gets a new one, and its old one with the old palette.
print -r -- $'12\t/kept\nabc\t/broken\n\n0\t/zero' > $S
old_palette=($GHOSTTY_TINT_PALETTE)
GHOSTTY_TINT_PALETTE=(rose:#fb7185 sky:#38bdf8 lime:#a3e635); _gwt_read_settings
idx=($(slots /kept /broken /zero))
check palette-shrunk-distinct '1 2 3' "${(on)idx}"
check palette-shrunk-stable "$idx " "$(slots /kept /broken /zero)"
GHOSTTY_TINT_PALETTE=($old_palette); _gwt_read_settings
check palette-back 12 "$(r _gwt_index_for /kept)"

# Evenly spaced hues, where rounding used to create ties. Expected picks are
# from Wezterm-Window-Tint, which chooses the same way.
rm -f $S
GHOSTTY_TINT_PALETTE=(x:#{ff0000,ff4d00,ff9900,ffe600,ccff00,80ff00,33ff00,00ff1a,00ff66,00ffb3,00ffff,00b3ff,0066ff,001aff,3300ff,8000ff,cc00ff,ff00e6,ff0099,ff004c}); _gwt_read_settings
check hue-ties '10 20 15 5 18 8 3 13 12 7 16 19 2 4 1 14 11 9 6 17 ' "$(slots /p{1..20})"
GHOSTTY_TINT_PALETTE=($old_palette); _gwt_read_settings

# Odd paths are found again: same index, no extra line.
odd=($'/new\nline' $'/tab\there' '/[x]*' '/a\b' "/q'\"" '/ü日' '/(a|b)~#' '/-n')
rm -f $S; idx=($(slots $odd))
check odd-paths-stable "$idx " "$(slots $odd)"
check odd-paths-lines ${#odd} "$(wc -l < $S | tr -d ' ')"
check tab-path-not-suffix 1 "$(print -r -- $'3\t/tab\t/here' > $S; _gwt_lookup /here; print $?)"

# A state file that can't be used is no reason for errors at the prompt.
for bad in $HOME/notes /dev/null/x; do
  session "GHOSTTY_TINT_STATE=$bad" 'cd alpha' 'cd ../beta'
  check "unusable-state-quiet-$bad" 1 "$([[ $buf == *(_gwt_|directory)* ]]; print $?)"
  check "unusable-state-tinted-$bad" 3 "$(r seen $'\e]11;#')"
done

# Shells that start together in new projects get different colors.
rm -f $S; mkdir -p $TMP/go; mkfifo $TMP/go/{1..12}
for i in {1..12}; do
  ( read < $TMP/go/$i; _gwt_index_for /together/$i ) &!
done
for i in {1..12}; do exec {fd}<>$TMP/go/$i; print go >&$fd; done
for i in {1..200}; do [[ -f $S && $(wc -l < $S) -ge 12 ]] && break; sleep 0.01; done
check together-distinct 12 "$(cut -f1 $S | sort -u | wc -l | tr -d ' ')"

# If the lock never comes (some network disks), only the first project waits.
out=$(disable zsystem; zsystem() { return 1 }; tries=0; zselect() { (( tries++ )) }
  _gwt_index_for /nolock/1; print -n "$tries "; tries=0; _gwt_index_for /nolock/2; print $tries)
check no-lock-waits-once '50 1' "$out"

# --- the background question -----------------------------------------------

clean() { r _gwt_clean_typed "$1"; }
check clean-plain       'ls -la'      "$(clean 'ls -la')"
check clean-arrows      'ls'          "$(clean $'l\e[A\eOBs\e[1;5C')"
check clean-paste       'echo hi'     "$(clean $'\e[200~echo hi\e[201~')"
check clean-backspace   'lx'          "$(clean $'ls\x7fx')"
check clean-controls    'ab'          "$(clean $'a\x01\eb\tb\n')"
check clean-unicode     'é日本'       "$(clean 'é日本')"
_gwt_parse_osc11 $'\e]11;rgb:1e1e/zz/2e2e\a'; check parse-osc11-bad 1 $?

# No answer: the background is left alone (a guess could put a dark background
# under dark text), the cursor still gets its color, and it asks only twice.
session -r none -a '' '' 'cd alpha' 'cd ../beta' 'ghostty-tint status'
check silent-no-background  0  "$(r seen $'\e]11;#')"
check silent-cursor         4  "$(r seen $'\e]12;#')"
check silent-asks-twice     2  "$(asked)"
[[ $buf == *'set GHOSTTY_TINT_BASE'* ]]; check silent-status 0 $?

# A late answer is used, and doesn't end up on the command line.
SLOW=0.5 session '' : 'print -r -- "<$_gwt_base>"'
[[ $buf == *'<#1e1e2e>'* && $buf != *(not\ found|11\;rgb)* ]]; check late-answer 0 $?
check late-answer-redraws 3 "$(r seen $'\e]11;#')"   # by itself, then at two prompts

# The key binding for it is gone once it is used or a command starts, and your
# own binding for those keys is back.
keys='bindkey -M vicmd "\e]11;" beep; bindkey -s -M viins "\e]11;" abc'
show='for m in emacs viins vicmd; do bindkey -M $m "\e]11;"; done'
want=$'"^[]11;" undefined-key\n"^[]11;" "abc"\n"^[]11;" beep'
session -r none $keys $show
[[ ${buf//$'\r'/} == *$want* ]]; check late-binding-gone-after-command 0 $?
SLOW=0.5 session "$keys; show() { $show }; zle -N show; bindkey ^T show" $'\x14'
[[ ${buf//$'\r'/} == *$want* ]]; check late-binding-gone-after-use 0 $?

# An answer cut in two by the time limit is read to the end.
SLOW=0.15 session -r $'\e]11;rgb:1e1e/1|e1e/2e2e\e\\' '' 'print "<$_gwt_base>"'
[[ $buf == *'<#1e1e2e>'* && $buf != *11\;rgb* ]]; check split-answer 0 $?

# Keys pressed during the question: "l", Up, "x", Backspace, "s" becomes "ls",
# and the line typed here continues it. The answer is still read after Ctrl-C.
session -r $'l\e[Ax\x7fs\e]11;rgb:f4f4/f1f1/eaea\e\\' '' ' >/dev/null; print "<$_gwt_base>"'
[[ $buf == *'<#f4f1ea>'* && $buf != *(\^\[|not\ found|11\;rgb)* ]]; check keys-during-question 0 $?
SLOW=0.1 session -r $'\x03' '' 'print "<$_gwt_base>"'
[[ $buf == *'<#1e1e2e>'* && $buf != *(not\ found|11\;rgb)* ]]; check ctrl-c-during-question 0 $?
session -r $'print -r "<"My\\ \\*\e]11;rgb:1e1e/1e1e/2e2e\e\\' '' '".txt>"'
[[ $buf == *'<My *.txt>'* ]]; check backslash-during-question 0 $?

# Powerlevel10k's instant prompt points stdin at /dev/null until after the
# first prompt hook. The shell must ask at the next prompt instead of guessing.
# The second one is a stdin that has nothing to read yet.
for from in /dev/null '<(sleep 2)'; do
  session -a "exec {in}<&0 <$from; fix() { [[ -t 0 ]] || exec <&\$in }; precmd_functions+=(fix)" '' 'cd alpha'
  check "no-stdin-asks-later-$from" 1 "$(asked)"
  check "no-stdin-tints-$from"      1 "$(r seen $'\e]11;#')"
done

# on and reset ask again: the theme may have changed since.
session '' 'ghostty-tint on' 'ghostty-tint reset'
check on-and-reset-ask-again 3 "$(asked)"
session -r none '' : : 'ghostty-tint on'
check on-asks-a-silent-terminal-again 3 "$(asked)"

# A terminal that doesn't answer holds up the prompt for 0.3 seconds, not more.
session -r none -a 'zmodload zsh/datetime; float t=$EPOCHREALTIME; _gwt_query_base; print "<$(( EPOCHREALTIME - t < 1 ))>"' ''
[[ $buf == *'<1>'* ]]; check silent-is-short 0 $?

# --- settings --------------------------------------------------------------

color() { REPLY=bad; _gwt_color "$1"; print -r -- $REPLY; }
check color-6    '#FB7185' "$(color '#FB7185')"
check color-3    '#ff77aa' "$(color '#f7a')"
check color-bare '#fb7185' "$(color fb7185)"
check color-8    '#fb7185' "$(color '#fb7185ff')"
for c in '' red '#ff' '#zzzzzz' '#12345'; do check "color-bad-$c" bad "$(color $c)"; done

# A bad setting is reported once, not at every prompt, and the rest still works.
# $1 = name, $2 = the setting, $3 = the message (empty for none), $4 = the
# background it should give.
setting() {
  session $2 'cd alpha' 'cd ../beta'
  check $1-messages $(( ${#3} > 0 )) "$(r seen 'ghostty-window-tint: ')"
  [[ $buf == *"$3"* && $buf != *_gwt_* ]]; check $1-text 0 $?
  check $1-tinted 3 "$(r seen $'\e]11;#')"
  [[ $buf == *$'\e]11;'$4* ]]; check $1-color 0 $?
}
one='GHOSTTY_TINT_PALETTE=(rose:#ff0000);'   # one color, so the result is known
setting base-short      "$one GHOSTTY_TINT_BASE='#fff'"     ''                     '#ffe0e0'
setting base-name       "$one GHOSTTY_TINT_BASE=red"        "'red' is not a color" '#391a28'
setting strength-high   "$one GHOSTTY_TINT_STRENGTH=2"      'between 0 and 1'      '#ff0000'
setting strength-comma  "$one GHOSTTY_TINT_STRENGTH=0,12"   'not a number'         '#391a28'
setting strength-text   "$one GHOSTTY_TINT_STRENGTH=12%"    'not a number'         '#391a28'
setting palette-short   'GHOSTTY_TINT_PALETTE=(rose:#f00)'  ''                     '#391a28'
setting palette-no-hash 'GHOSTTY_TINT_PALETTE=(rose:ff0000)' ''                    '#391a28'
setting palette-bad     'GHOSTTY_TINT_PALETTE=(rose:zzz x:#f00)' "'rose:zzz'"      '#391a28'
setting palette-empty   'GHOSTTY_TINT_PALETTE=()'           'default palette'
session 'GHOSTTY_TINT_PALETTE=(rose:ff0000)'
[[ $buf == *$'\e]12;#ff0000\e\\'* ]]; check palette-no-hash-cursor 0 $?

# Setting the strength to 0 in a running shell gives the background back, once.
session '' 'GHOSTTY_TINT_STRENGTH=0' : 'GHOSTTY_TINT_STRENGTH=0.12'
check strength-0-live       2 "$(r seen $'\e]11;#')"
check strength-0-restores   2 "$(r seen $'\e]111')"   # one of these belongs to the question
check strength-0-asks-once  1 "$(asked)"
# So does a new background.
session "$one GHOSTTY_TINT_BASE='#ffffff'" "GHOSTTY_TINT_BASE='#000000'"
[[ $buf == *$'\e]11;#ffe0e0\e\\'*$'\e]11;#1f0000\e\\'* ]]; check base-live 0 $?
cd $HOME

# --- commands --------------------------------------------------------------

mkdir -p $HOME-too/app; cd $HOME-too/app
[[ "$(ghostty-tint status)" == *"  $HOME-too/app" ]]; check status-other-home 0 $?
cd $HOME; [[ "$(ghostty-tint status)" == *'  ~' ]]; check status-home 0 $?
mkdir -p $HOME/code/$'new\nline'; cd $HOME/code/$'new\nline'
check status-one-line 1 "$(ghostty-tint status | wc -l | tr -d ' ')"; cd $HOME

print -r -- $'5\t/keep' > $S
for args in 'reset --help' 'reset now' 'nonsense' ''; do
  ghostty-tint $=args >/dev/null 2>&1; check "args-rejected-$args" 1 $?
done
check bad-args-reset-nothing $'5\t/keep' "$(<$S)"
for args in -h --help help; do [[ "$(ghostty-tint $args)" == usage* ]]; check "help$args" 0 $?; done
check completion 'status reset off on|' "$(compadd() { print -n -- "$@" }; CURRENT=2 _gwt_complete; print -n '|'; CURRENT=3 _gwt_complete)"
ghostty-tint reset >/dev/null; [[ -e $S ]] && [[ "$(<$S)" == */keep* ]]; check reset-forgets 1 $?

# --- where it loads --------------------------------------------------------

loads() {  # settings... -> yes or no
  env -u GHOSTTY_TINT_FORCE -u TMUX -u STY -u TERM_PROGRAM GHOSTTY_TINT_STATE=$TMP/loads "$@" \
    zsh -f -i -c "source ${(q)SCRIPT}; (( \$+functions[ghostty-tint] )) && print yes || print no" 2>/dev/null
}
G=TERM_PROGRAM=ghostty
check loads-ghostty            yes "$(loads $G TERM=xterm-ghostty)"
check loads-ssh-terminfo       yes "$(loads TERM=xterm-ghostty)"
check loads-custom-term        yes "$(loads $G TERM=xterm-256color)"
check loads-force              yes "$(loads TERM=dumb TMUX=x GHOSTTY_TINT_FORCE=1)"
check loads-not-tmux           no  "$(loads $G TERM=xterm-ghostty TMUX=x)"
check loads-not-screen         no  "$(loads $G TERM=xterm-256color STY=1.x)"
check loads-not-other          no  "$(loads TERM=xterm-256color)"
for t in dumb screen-256color tmux-256color xterm-kitty alacritty linux; do
  check loads-not-$t           no  "$(loads $G TERM=$t)"
done
check loads-not-in-scripts     no  "$(env $G TERM=xterm-ghostty zsh -f -c "source ${(q)SCRIPT}; (( \$+functions[ghostty-tint] )) && print yes || print no")"

rm -rf $TMP   # not an EXIT trap: zpty children would run it too
print "passed $passes, failed $fails"
(( fails == 0 ))

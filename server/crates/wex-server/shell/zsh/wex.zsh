# Wex shell integration for zsh: prompt marks (OSC 133), working directory (OSC 7) and
# window title (OSC 2). Hooks only; the prompt itself is left alone apart from the end
# of prompt mark.

(( ${+_wex_loaded} )) && builtin return 0
builtin typeset -g _wex_loaded=1 _wex_ret=0 _wex_ran=0

_wex_urlencode() {
  builtin emulate -L zsh
  builtin local LC_ALL=C out= c hex
  for c in ${(s::)1}; do
    if [[ $c == [A-Za-z0-9/._~-] ]]; then
      out+=$c
    else
      builtin printf -v hex '%%%02X' "'$c"
      out+=$hex
    fi
  done
  builtin print -rn -- $out
}

# First precmd hook: the exit status of the command, before other hooks change it.
_wex_status() {
  _wex_ret=$?
}

# Last precmd hook: everything it prints lands right before the prompt.
_wex_precmd() {
  if (( _wex_ran )); then
    builtin print -rn -- $'\e]133;D;'$_wex_ret$'\e\\'
    _wex_ran=0
  fi
  builtin print -rn -- $'\e]7;file://'${HOST}$(_wex_urlencode $PWD)$'\e\\'
  builtin print -rn -- $'\e]2;'${(%):-%~}$'\e\\'
  builtin print -rn -- $'\e]133;A\e\\'
  [[ $PS1 == *$'\e]133;B'* ]] || PS1+=$'%{\e]133;B\e\\%}'
  # Frameworks add hooks after startup; stay first and last.
  precmd_functions=(_wex_status ${precmd_functions:#(_wex_status|_wex_precmd)} _wex_precmd)
}

_wex_preexec() {
  builtin local cmd=${1//[[:cntrl:]]/ }
  builtin print -rn -- $'\e]2;'${cmd[1,120]}$'\e\\'
  builtin print -rn -- $'\e]133;C\e\\'
  _wex_ran=1
}

builtin autoload -Uz add-zsh-hook
add-zsh-hook precmd _wex_precmd
add-zsh-hook preexec _wex_preexec
precmd_functions=(_wex_status ${precmd_functions:#_wex_status})

# Wex shell integration for bash: prompt marks (OSC 133), working directory (OSC 7) and
# window title (OSC 2).
#
# wex-server starts bash as `bash --rcfile THIS -i`. With WEX_BASH_LOGIN set, this file
# first reads the startup files of a login shell (bash(1), INVOCATION); otherwise those
# of an interactive shell.

if [[ -n $WEX_BASH_LOGIN ]]; then
  builtin unset WEX_BASH_LOGIN
  [[ -r /etc/profile ]] && builtin source /etc/profile
  for _wex_f in ~/.bash_profile ~/.bash_login ~/.profile; do
    [[ -r $_wex_f ]] && { builtin source "$_wex_f"; break; }
  done
  builtin unset _wex_f
else
  for _wex_f in /etc/bash.bashrc /etc/bash/bashrc /etc/bashrc; do
    [[ -r $_wex_f ]] && { builtin source "$_wex_f"; break; }
  done
  builtin unset _wex_f
  [[ -r ~/.bashrc ]] && builtin source ~/.bashrc
fi

if [[ $- == *i* && -z $_wex_loaded ]]; then
  _wex_loaded=1
  _wex_ret=0
  _wex_prompts=0

  _wex_urlencode() {
    local LC_ALL=C s=$1 out= c i
    for (( i = 0; i < ${#s}; i++ )); do
      c=${s:i:1}
      case $c in
        [A-Za-z0-9/._~-]) out+=$c ;;
        *) builtin printf -v c '%%%02X' "'$c"; out+=$c ;;
      esac
    done
    builtin printf '%s' "$out"
  }

  # First in PROMPT_COMMAND: keeps the command's status for the hooks after it.
  _wex_status() {
    _wex_ret=$?
    return $_wex_ret
  }

  # Last in PROMPT_COMMAND: everything it prints lands right before the prompt.
  _wex_prompt() {
    if (( _wex_prompts++ )); then builtin printf '\e]133;D;%s\e\\' "$_wex_ret"; fi
    builtin printf '\e]7;file://%s%s\e\\' "$HOSTNAME" "$(_wex_urlencode "$PWD")"
    builtin printf '\e]2;%s\e\\' "${PWD/#$HOME/\~}"
    builtin printf '\e]133;A\e\\'
    [[ $PS1 == *'133;B'* ]] || PS1+='\[\e]133;B\e\\\]'
    # PS0 (bash 4.4 and later) prints after a command line is read, before it runs.
    [[ $PS0 == *'133;C'* ]] || PS0+='\e]133;C\e\\'
    return $_wex_ret
  }

  if [[ $(builtin declare -p PROMPT_COMMAND 2>/dev/null) == "declare -a"* ]]; then
    PROMPT_COMMAND=(_wex_status "${PROMPT_COMMAND[@]}" _wex_prompt)
  else
    PROMPT_COMMAND="_wex_status${PROMPT_COMMAND:+; $PROMPT_COMMAND}; _wex_prompt"
  fi
fi

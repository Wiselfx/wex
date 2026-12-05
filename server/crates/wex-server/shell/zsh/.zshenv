# Wex shell integration, zsh entry. wex-server points ZDOTDIR here; this file puts the
# user's ZDOTDIR back, so zsh reads the user's own startup files from here on.
if [[ -n ${WEX_ZSH_ZDOTDIR+x} ]]; then
  builtin export ZDOTDIR=$WEX_ZSH_ZDOTDIR
else
  builtin unset ZDOTDIR
fi
builtin unset WEX_ZSH_ZDOTDIR
builtin typeset _wex_dir=${${(%):-%x}:A:h}
[[ -r ${ZDOTDIR-$HOME}/.zshenv ]] && builtin source -- ${ZDOTDIR-$HOME}/.zshenv
[[ -o interactive ]] && builtin source -- $_wex_dir/wex.zsh
builtin unset _wex_dir

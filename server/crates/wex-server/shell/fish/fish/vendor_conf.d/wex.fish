# Wex shell integration for fish: prompt marks (OSC 133), working directory (OSC 7) and
# window title come from fish_title. wex-server adds this directory to XDG_DATA_DIRS;
# it is removed again here.

if set -q WEX_FISH_DATA
    set -l dirs (string split : -- "$XDG_DATA_DIRS")
    set -l keep
    for dir in $dirs
        test "$dir" = "$WEX_FISH_DATA"; or set -a keep $dir
    end
    if test (count $keep) -gt 0
        set -gx XDG_DATA_DIRS (string join : -- $keep)
    else
        set -e XDG_DATA_DIRS
    end
    set -e WEX_FISH_DATA
end

status is-interactive; or return

function __wex_pwd --on-variable PWD
    set -l path (string join / -- (string split / -- $PWD | string escape --style=url))
    printf '\e]7;file://%s%s\e\\' (hostname) $path
end

function __wex_prompt --on-event fish_prompt
    printf '\e]133;A\e\\'
end

function __wex_preexec --on-event fish_preexec
    printf '\e]133;C\e\\'
end

function __wex_postexec --on-event fish_postexec
    printf '\e]133;D;%s\e\\' $status
end

__wex_pwd

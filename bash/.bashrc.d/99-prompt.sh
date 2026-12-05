# Configuration should go in ~/.bashrc.d/10-options.sh

# Default layout. Color defaults are defined in each module.
if [[ -z ${PROMPT_CONFIG[*]} ]]; then
    declare -A PROMPT_CONFIG=(
        [0]=user
        [1]=host
        [2]=path
        [3]=git
        [4]=ec
        [10]=icon
    )
fi

declare -A __SGR=(
    [reset]=0
    [default]=39

    #* = support depends on the terminal emulator
    [bold]=1
    [dim]=2 #*
    [italic]=3
    [underline]=4
    [blinking]=5 #*
    [inverse]=7
    [hidden]=8 #*
    [strikethrough]=9 #*

    [black]=30
    [red]=31
    [green]=32
    [yellow]=33
    [blue]=34
    [magenta]=35
    [cyan]=36
    [white]=37

    [bright_black]=90
    [bright_red]=91
    [bright_green]=92
    [bright_yellow]=93
    [bright_blue]=94
    [bright_magenta]=95
    [bright_cyan]=96
    [bright_white]=97
)

# The modules append to __PS1_OUT; PS1 only expands this variable. Text must
# never be put into PS1 itself: a branch or directory named '$(cmd)' would run.
__PS1_OUT=''

__ps1_sgr() {
    # Append the SGR escape code for the given styles to __PS1_OUT
    #   $@: style names from __SGR; unknown names are skipped
    local -a params=()
    local arg

    for arg; do
        [[ -v __SGR[$arg] ]] || continue
        params+=("${__SGR[$arg]}")
    done

    # Readline needs \001 and \002 around zero-width text (what '\[' and '\]'
    # mean in a PS1 literal).
    local IFS=';'
    __PS1_OUT+=$'\001\033['"${params[*]}"$'m\002'
}

__ps1_print() {
    # Append styled text to __PS1_OUT, then reset the style
    #   $1: text to print
    #   $2: space-separated style names from __SGR
    #   $3: "false" to leave out the trailing space
    local text=$1
    local style=$2
    local space=$3

    # shellcheck disable=SC2086
    __ps1_sgr $style
    __PS1_OUT+=$text
    __ps1_sgr reset
    [[ $space == false ]] || __PS1_OUT+=" "
}

# Prompt modules
# =============================================================================
__ps1_ec() {
    # Append the last command's exit code, if non-zero

    local style=${PROMPT_CONFIG[ec_style]:-bright_red bold}
    local space=${PROMPT_CONFIG[ec_space]:-true}

    if (( _LAST_EC != 0 )); then
        __ps1_print "[$_LAST_EC]" "$style" "$space"
    fi
}

__ps1_user() {
    # Append the current user

    local style=${PROMPT_CONFIG[user_style]:-bright_blue}
    local space=${PROMPT_CONFIG[user_space]:-false}

    __ps1_print "$__PS1_USER" "$style" "$space"
}

__ps1_host() {
    # Append the short hostname with a leading "@"

    local style=${PROMPT_CONFIG[host_style]:-blue}
    local space=${PROMPT_CONFIG[host_space]:-true}

    __ps1_print "@$__PS1_HOST" "$style" "$space"
}

__ps1_path() {
    # Append the cwd, abbreviating the left-most directories to fit the window

    local style=${PROMPT_CONFIG[path_style]:-white}
    local space=${PROMPT_CONFIG[path_space]:-true}
    local limit=${PROMPT_CONFIG[path_limit]:-40}
    local result dirparts d abbr i last reserve=40

    # Substitute $HOME with ~, but only on a path boundary
    if [[ $PWD == "$HOME" || $PWD == "$HOME"/* ]]; then
        result="~${PWD#"$HOME"}"
    else
        result=$PWD
    fi

    # Use the smaller of the configured limit and what fits in the window
    # ($COLUMNS is unset when there's no tty, leaving the limit as-is)
    if [[ $COLUMNS ]] && (( COLUMNS - reserve < limit )); then
        limit=$(( COLUMNS - reserve ))
    fi

    # Return early if not over the character limit
    if (( ${#result} <= limit )); then
        __ps1_print "[${result}]" "$style" "$space"
        return
    fi

    # Split path into array of directory names
    IFS=/ read -ra dirparts <<<"${result}"

    # Substitute directory names with their first letter until the length of
    # result is less than the character limit. Always show the last directory.
    last=$(( ${#dirparts[@]} - 1 ))
    for (( i = 0; i < last; i++ )); do
        (( ${#result} > limit )) || break
        d=${dirparts[i]}
        abbr=${d:0:1}
        [[ $d != .?* ]] || abbr=${d:0:2}  # keep the letter after a dot
        result=${result/"$d"/"$abbr"}
    done

    __ps1_print "[${result}]" "$style" "$space"
}

__ps1_icon() {
    # Append the icon just before text entry, with a trailing space

    local style=${PROMPT_CONFIG[icon_style]:-white}
    local space=${PROMPT_CONFIG[icon_space]:-true}
    local char=${PROMPT_CONFIG[icon_char]:-"$"}

    __ps1_print "$char" "$style" "$space"
}

__ps1_time() {
    # Append the current time

    local style=${PROMPT_CONFIG[time_style]:-white}
    local space=${PROMPT_CONFIG[time_space]:-true}
    local format=${PROMPT_CONFIG[time_format]:-"%R"}
    local now

    # strftime format via the printf builtin
    printf -v now "%(${format})T" -1
    __ps1_print "[$now]" "$style" "$space"
}

__ps1_git() {
    # Append the git tag or branch, ahead/behind counts and a dirty mark;
    # nothing outside a repo

    local style=${PROMPT_CONFIG[git_style]:-yellow}
    local space=${PROMPT_CONFIG[git_space]:-true}

    # Prints the branch (or "(detached)"), the commit, the ahead/behind counts,
    # and whether the worktree is dirty. It also fails outside a repo (or
    # without git), which is our repo check. Optional locks are off so the
    # prompt never blocks a concurrent git command on the index.
    local out
    out=$(GIT_OPTIONAL_LOCKS=0 git status --porcelain=v2 --branch 2>/dev/null) || return

    # Parse porcelain output. Any lines not starting with '#' indicate changed
    # files that have not yet been committed.
    local line head oid ahead=0 behind=0 dirty=false
    while IFS= read -r line; do
        case $line in
            '# branch.oid '*) oid=${line#'# branch.oid '} ;;
            '# branch.head '*) head=${line#'# branch.head '} ;;
            '# branch.ab '*)  # "+1 -2": only present with an upstream
                line=${line#'# branch.ab +'}
                ahead=${line%% -*}
                behind=${line##* -}
                ;;
            '#'*) ;;
            *) dirty=true; break ;;
        esac
    done <<<"$out"

    # Prefer displaying the tag over the branch
    local result tag
    tag=$(git describe --tags --exact-match 2>/dev/null || :)

    if [[ $tag ]]; then
        result="◆ ${tag}"
    elif [[ $head == '(detached)' ]]; then
        result="@ ${oid:0:7}"
    else
        result="${head}"
    fi

    (( ahead == 0 )) || result+=" ↑$ahead"
    (( behind == 0 )) || result+=" ↓$behind"
    [[ $dirty == false ]] || result+="*"

    __ps1_print "[${result}]" "$style" "$space"
}

__ps1_msg() {
    # Append PROMPT_CONFIG[msg_text]: whatever you want it to say!
    # Colors and styles can be set in the message itself:
    #     [msg_text]="$(tput setaf1 )red text!"
    #
    # Or a script can be sourced instead:
    #     [msg_text]="$(~/.bin/my_script.sh)"

    local style=${PROMPT_CONFIG[msg_style]:-default}
    local space=${PROMPT_CONFIG[msg_space]:-true}
    local text=${PROMPT_CONFIG[msg_text]:-"your text here"}

    __ps1_print "$text" "$style" "$space"
}

# Prompt module ordering
# =============================================================================
_set_ec() {
    # Save $? in _LAST_EC; must run first in PROMPT_COMMAND
    _LAST_EC=$?
}

_set_ps1() {
    # Rebuild __PS1_OUT by running the configured modules in order
    local i line prev_line=0

    __PS1_OUT=''

    # I imagine 3 lines are all you'll ever need...
    for i in {0..29}; do
        # Ensure position has a module defined
        [[ -n ${PROMPT_CONFIG[$i]} ]] || continue

        # New line when a module sits on a later line than the previous one
        line=$(( i / 10 ))
        if (( line > prev_line )); then
            __PS1_OUT+=$'\n'
            prev_line=$line
        fi

        "__ps1_${PROMPT_CONFIG[$i]}"

        # If we're at the icon module, stop
        [[ ! ${PROMPT_CONFIG[$i]} == icon ]] || break
    done
}

# User and host never change in a session
__PS1_USER=$USER
__PS1_HOST=${HOSTNAME%%.*}

# Preserve existing PROMPT_COMMAND. _set_ec must run first, then _set_ps1.
if [[ ${PROMPT_COMMAND[0]} != _set_ec ]]; then
    PROMPT_COMMAND=(_set_ec _set_ps1 "${PROMPT_COMMAND[@]}")
fi

# shellcheck disable=SC2016
PS1='${__PS1_OUT}'

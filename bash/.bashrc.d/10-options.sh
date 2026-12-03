# History: append to the history file rather than overwrite it on exit
shopt -s histappend
HISTSIZE=10000
HISTFILESIZE=20000

# For the love of god, no Ctrl+S, Ctrl+Q (stty fails without a tty)
if [[ -t 0 ]]; then
    stty -ixon -ixoff
fi

# Setup colors for prompt
declare -A PROMPT_CONFIG
# shellcheck disable=SC2034
PROMPT_CONFIG=(
    [0]=user
    [user_style]=bright_green

    [1]=host
    [host_style]=green

    [2]=path
    [path_style]=white

    [3]=git
    [git_style]=yellow

    [4]=ec
    [ec_style]=bright_red

    [10]=icon
    [icon_char]=">"
    [icon_style]="white bold"
)

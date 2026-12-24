alias cp='cp -i'
alias mv='mv -i'
alias rm='rm -i'
alias mkdir='mkdir -p'

# On macOS, eza defaults to ~/Library/Application Support/eza for theme.yml
export EZA_CONFIG_DIR="${HOME}/.config/eza"
alias ls='eza -F --group-directories-first'
alias ll='ls -l --time-style=long-iso --git'
alias la='ll -A'

alias k='kubectl'
alias vim='nvim'
alias vimdiff='nvim -d'

alias gc='git checkout'
alias gC='git commit'
alias gs='git status'
alias gd='git diff'
alias gp='git pull'
alias gP='git push'

alias claude='CLAUDE_CONFIG_DIR=~/.claude-personal command claude'
alias claude-work='CLAUDE_CONFIG_DIR=~/.claude-work command claude'

gr() {
    # Change to the root of the current git repo
    local repo_root
    repo_root="$(git rev-parse --show-toplevel)"

    echo "Changing to repo's root dir..."
    cd "$repo_root"
}

gH() (
    # Check out and pull the main branch, then delete local branches merged into it

    # This func uses a subshell ( ... ), not a compound command { ... } so
    # that I can use "set" and not have it affect the caller
    set -euo pipefail

    local main_branch
    local -a branches
    main_branch=$(basename "$(git rev-parse --abbrev-ref origin/HEAD)")

    git checkout "$main_branch"
    git pull

    # grep -x compares whole lines; branches merely containing "main" are kept
    readarray -t branches < <(
        git branch --merged "$main_branch" --format='%(refname:short)' \
            | grep -vxF "$main_branch"
    )

    for branch in "${branches[@]}"; do
        git branch -d "$branch"
    done
)

certinfo() {
    # Print the validity dates of a host's TLS certificate
    #   $1: hostname to connect to on port 443
    echo -n Q \
        | openssl s_client -servername "$1" -connect "${1}:443" \
        | openssl x509 -noout -dates
}

serve() {
    # Serve the current directory over HTTP
    #   $1: port, 8000 if not given

    # Python's http.server dies when serving ISOs to iLO but not Ruby's :)

    # Not "run" but "require un". Crazy. https://github.com/ruby/un
    ruby -run -e httpd -- --port "${1:-8000}" .
}

geoip() {
    # Print the geolocation of an IP address or hostname
    #   $1: IP address or hostname to look up
    curl "https://api.hackertarget.com/geoip/?q=$1"
    echo
}

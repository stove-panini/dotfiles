#!/usr/bin/env bash
#
# deploy.sh - Setup MacOS CLI tools
#

set -euo pipefail

# Package lists (brew packages are in the Brewfile)
npm_pkgs=(
    @ansible/ansible-language-server
    @caveman-ai/cli
    awk-language-server
    bash-language-server
    vim-language-server
    yaml-language-server
    neovim
)

uv_tools=(
    'ansible-core --with-executables-from ansible-lint --with boto3'
)

ruby_gems=(
    puppet-lint@3.4.0
    standard
    webrick
)

# 0. Upgrade - bypass initial install stuff
# =============================================================================
if [[ ${1:-} == upgrade || ${1:-} == update ]]; then
    brew upgrade
    uv tool upgrade --all

    if ! npm outdated --global "${npm_pkgs[@]}"; then
        npm update --global "${npm_pkgs[@]}"
    else
        echo "All npm packages up to date"
    fi

    # Only update non-versioned gems
    for gem in "${ruby_gems[@]}"; do
        if [[ $gem != *@* ]]; then
            gem update "$gem"
        fi
    done

    exit
fi

# 1. Global packages
# =============================================================================
if ! type brew &>/dev/null; then
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    eval "$(/opt/homebrew/bin/brew shellenv bash)"
fi

brew bundle --file=Brewfile

# These end up in the /opt/homebrew tree!
npm install --global --loglevel info "${npm_pkgs[@]}"

# Login shell: Homebrew bash (the prompt needs bash 5.1+)
brew_bash="$(brew --prefix)/bin/bash"
if ! grep -qxF "$brew_bash" /etc/shells; then
    echo "$brew_bash" | sudo tee -a /etc/shells >/dev/null
fi
if [[ $(dscl . -read "$HOME" UserShell | awk '{print $2}') != "$brew_bash" ]]; then
    chsh -s "$brew_bash"
fi

# 2. Dotfiles
# =============================================================================
echo "Linking dotfiles"
for pkg in */; do
    pkg=${pkg%/}
    [[ $pkg == claude ]] && continue
    echo "$pkg"
    stow --restow -t "$HOME" "$pkg"
done

# Shared CLAUDE.md and agents go into each Claude Code config dir
for dir in "$HOME/.claude-personal" "$HOME/.claude-work"; do
    echo "claude -> $dir"
    mkdir -p "$dir"
    stow --restow -t "$dir" claude
done

# Fetch vim-plug once, then install the plugins listed in init.lua
plug="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/site/autoload/plug.vim"
if [[ ! -f $plug ]]; then
    curl -fLo "$plug" --create-dirs \
        https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
fi
nvim --headless +'PlugInstall --sync' +qa

# 3. User packages
# =============================================================================
for spec in "${uv_tools[@]}"; do
    # shellcheck disable=SC2086
    uv tool install $spec
done

# Trickery required for versioned gems...
for gem in "${ruby_gems[@]}"; do
    if [[ $gem == *@* ]]; then
        gem_name="${gem%@*}"
        gem_ver="${gem#*@}"

        gem install "$gem_name" -v "$gem_ver"
    else
        gem install "$gem"
    fi
done

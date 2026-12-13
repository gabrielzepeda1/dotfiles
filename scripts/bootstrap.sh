#!/usr/bin/env bash

set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
	printf 'This bootstrap script currently supports macOS only.\n' >&2
	exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
	printf 'Homebrew is required. Install it from https://brew.sh, then rerun this script.\n' >&2
	exit 1
fi

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Machine profile: work or personal. Saved to ~/.brew_profile so later
# `brew bundle --global` runs pick the same profile.
PROFILE_FILE="$HOME/.brew_profile"
profile="${1:-}"
if [[ -z "$profile" && -f "$PROFILE_FILE" ]]; then
    profile="$(<"$PROFILE_FILE")"
fi
if [[ "$profile" != "work" && "$profile" != "personal" ]]; then
    printf 'Usage: %s <work|personal>\n' "$0" >&2
    exit 1
fi
printf '%s\n' "$profile" > "$PROFILE_FILE"

HOMEBREW_DOTFILES_PROFILE="$profile" brew bundle --file="$DOTFILES_DIR/homebrew/.Brewfile"

# Spaceman writes logs and window state beside its config. Create the real
# directory first so Stow links only config.toml, not the whole folder.
mkdir -p "$HOME/Library/Application Support/Spaceman"
# Same for Zed: its rules library (prompts/) lives beside settings.json.
mkdir -p "$HOME/.config/zed"
# Hex keeps models, history and a local API token beside settings.json.
mkdir -p "$HOME/Library/Application Support/hex"

stow --dir="$DOTFILES_DIR" --target="$HOME" --restow \
	ghostty git hex homebrew nvim opencode spaceman starship wezterm zed zsh

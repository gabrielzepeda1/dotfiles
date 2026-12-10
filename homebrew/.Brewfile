# Brewfile — managed by dotfiles (stow homebrew → ~/.Brewfile)
# Install everything: brew bundle --global
# Check what's missing: brew bundle check --global
# Preview unlisted packages: brew bundle cleanup --global
#
# This file is the core shared by every machine. A profile file
# (.Brewfile.work or .Brewfile.personal) is layered on top, chosen by
# $HOMEBREW_DOTFILES_PROFILE or, failing that, the machine-local ~/.brew_profile
# (written by scripts/bootstrap.sh).

tap "anomalyco/tap", trusted: true
tap "abue-ammar/tinycast", trusted: true

# Command-line tools and runtimes
brew "bat"
brew "eza"
brew "fzf"
brew "gh"
brew "git"
brew "git-delta"
brew "lazygit"
brew "mise"
brew "neovim"
brew "ollama"
brew "ripgrep"
brew "opencode"
brew "openjdk"
brew "pnpm"
brew "starship"
brew "stow"
brew "tlrc"
brew "tmux"
brew "uv"
brew "zoxide"
brew "zsh-autosuggestions"
brew "zsh-history-substring-search"
brew "zsh-syntax-highlighting"

# macOS applications and fonts
cask "betterdisplay"
cask "brave-browser"
cask "claude"
cask "claude-code@latest"
cask "font-jetbrains-mono-nerd-font"
cask "ghostty"
cask "google-chrome"
cask "anomalyco/tap/hex"
cask "iina"
cask "mac-mouse-fix"
cask "obsidian"
cask "opencode-desktop"
cask "shottr"
cask "anomalyco/tap/spaceman"
cask "tailscale-app"
cask "abue-ammar/tinycast/tinycast"
cask "vorssaint"
cask "visual-studio-code"
cask "wezterm"
cask "zed"

# Machine profile
brew_profile = ENV.fetch("HOMEBREW_DOTFILES_PROFILE") do
  profile_file = File.expand_path("~/.brew_profile")
  File.exist?(profile_file) ? File.read(profile_file).strip : ""
end

unless brew_profile.empty?
  profile_brewfile = File.join(File.dirname(__FILE__), ".Brewfile.#{brew_profile}")
  unless File.exist?(profile_brewfile)
    raise "Unknown Brewfile profile #{brew_profile.inspect}: #{profile_brewfile} not found"
  end

  instance_eval(File.read(profile_brewfile), profile_brewfile)
end

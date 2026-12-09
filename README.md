# dotfiles

Config files for my dev setup. Managed with [`gnu-stow`](https://www.gnu.org/software/stow/) — each package directory mirrors the structure under `~`.

## Structure

Each package follows the stow convention:

```
wezterm/
└── .wezterm.lua          # → ~/.wezterm.lua
```

```
<package>/
└── .config/
    └── <package>/
        └── config.*      # → ~/.config/<package>/config.*
```

| Package | Tool | What it configures |
|---|---|---|
| `spaceman` | [Spaceman](https://github.com/anomalyco/spaceman) | Tiling WM — workspaces, `alt-hjkl` focus/move, app → workspace routing |
| `git` | Git | Global identity, SSH signing, `delta` pager, rebase-on-pull, work identity conditional include |
| `hex` | [Hex](https://github.com/anomalyco/hex) | Dictation — hotkeys, transcription model, labs toggles (`settings.json` only; Hex keeps the link on save) |
| `homebrew` | Homebrew | `.Brewfile` — shared core plus `.Brewfile.work` / `.Brewfile.personal` profiles; `brew bundle --global` to install |
| `nvim` | Neovim *(submodule)* | Full Neovim config — tracked separately at [`gabrielzepeda1/nvim`](https://github.com/gabrielzepeda1/nvim) |
| `opencode` | [OpenCode](https://opencode.ai) | AI coding agent — autoupdate, `context7` MCP server, npm manifest/lockfile for plugin dependencies |
| `wezterm` | WezTerm | Terminal — Kanagawa Bones, JetBrains Mono, keybindings |
| `zed` | [Zed](https://zed.dev) | Editor — vim mode, Kanagawa theme, files left / git + agent right, `cmd-b`/`cmd-r` panel toggles, `cmd-g` go to line, extensions via `auto_install_extensions` |
| `zsh` | Zsh | Shell — Starship prompt, aliases, `eza`/`zoxide`/`bat`/`fzf`, `mise`, plugins |

Spaceman stores its config outside `~/.config`, so its package mirrors that path:
`spaceman/Library/Application Support/Spaceman/config.toml` → `~/Library/Application Support/Spaceman/config.toml`.
Hex is the same: `hex/Library/Application Support/hex/settings.json` is the only file tracked; `local-api.json` holds an API token and must never be committed.
The old `aerospace/` package is kept for rollback but is no longer stowed or installed.

## Quick Start (macOS)

**Prerequisites:** macOS, Git, and [Homebrew](https://brew.sh). The bootstrap installs the Brewfile packages (including GNU Stow) and links the dotfiles.

```sh
git clone --recurse-submodules <repo-url> ~/dotfiles
cd ~/dotfiles
./scripts/bootstrap.sh work   # or: personal
```

The script saves the machine profile to `~/.brew_profile`, runs `brew bundle` against `homebrew/.Brewfile`, then Stows each package. `.Brewfile` holds the core shared by every machine and loads `.Brewfile.work` or `.Brewfile.personal` on top, based on `$HOMEBREW_DOTFILES_PROFILE` or `~/.brew_profile`. After the first run, the profile argument is optional. Stow reports conflicts rather than overwriting existing files; resolve any conflicts and rerun the script. The Brewfile is a curated list of CLI tools, apps, and required taps. VS Code extensions are not managed by this repository. Docker CLI and Podman are included; Docker Desktop is not. Node.js versions are managed with mise, with pnpm installed through Homebrew.

To apply macOS system settings (Dock, Spaces, menu bar, Finder, keyboard, trackpad), run `./scripts/macos.sh`. Add `--dry-run` to preview the changes without writing anything. The script is safe to rerun. The Dock app list follows the profile in `~/.brew_profile`.

On the always-on Mac mini, also run `./scripts/macos-server.sh` (with `--dry-run` to preview). It keeps the Mac awake, restarts it after a power failure, turns on SSH and allows key logins only. Copy your laptop's key over first with `ssh-copy-id`; without a key it leaves password logins on. It refuses to run on a laptop.

After Stowing the Homebrew package, use `brew bundle --global` to install packages or `brew bundle check --global` to check for missing packages. Removing a Brewfile entry does not uninstall existing software.

To upgrade Homebrew packages, run `./scripts/brew-upgrade.sh`, or add `--dry-run` to preview. It upgrades command-line tools and apps that aren't open, and reports Brewfile packages that aren't installed. Run it with `--install` once per Mac to schedule it for Sundays at 10:00, or `--uninstall` to remove the schedule. The log is `~/Library/Logs/brew-upgrade.log`.

To link just one package after setup:

```sh
stow wezterm
```

Add `~/.zshrc.local` for machine-specific shell settings; `.zshrc` sources it automatically.

## OpenCode dependencies

The OpenCode config includes `package.json` and `package-lock.json` for npm-managed plugin dependencies. With Node.js/npm installed, run `npm ci` from `opencode/.config/opencode` when you need those dependencies. OpenCode itself is installed separately through Homebrew; its config does not require npm just to load.

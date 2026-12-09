# macOS takeaways from a reference dotfiles repo

Review of the macOS scripts in another public dotfiles repo, compared with our `scripts/macos.sh`.
Reviewed 2026-12-08 on macOS 27.2.1, personal profile. The Adopt settings and lessons 1 and 2 were
applied to `scripts/macos.sh` the same day; the sections below describe the state before that.

## Summary

- **Keep our script and borrow their settings.** `scripts/macos.sh` is the better engine: it
  compares before writing, has `--dry-run`, and prints a summary. Their `defaults.sh` writes
  everything blindly and needs sudo.
- **Our gaps are keyboard, Finder, Dock speed and screenshots.** Every setting under
  [Adopt](#adopt) is unset on this Mac, so each would be a real change.
- **Borrow one robustness lesson:** a single failed `defaults write` should not abort the run.
- **Leave the rest.** Several of their choices weaken security or conflict with ours.

## What's in their folder

| File | What it does | Use for us |
|---|---|---|
| `defaults.sh` | System settings | Main source of ideas |
| `setup.sh` | Homebrew zsh as login shell, tmux and zsh plugin managers, hostname | Little; `/bin/zsh` and our Brewfile plugins cover it |
| `brew-autoupgrade.sh` | Scheduled Homebrew upgrades through a LaunchAgent | Good ideas, later |
| `server-setup.sh` | Always-on Mac: SSH on, sleep off | None, unless we set up a server |
| `trading-window.sh`, `nyse-holidays.txt` | Opens and quits trading apps on market days | None |

## Adopt

Ready to paste into the matching sections of `scripts/macos.sh`.

```bash
# Finder
setd NSGlobalDomain AppleShowAllExtensions bool true "show all file extensions"
setd com.apple.finder ShowPathbar bool true
setd com.apple.finder ShowStatusBar bool true
setd com.apple.finder _FXSortFoldersFirst bool true "folders on top"
setd com.apple.finder FXDefaultSearchScope string SCcf "search current folder"

# Keyboard & text
setd NSGlobalDomain KeyRepeat int 2 "fast key repeat"
setd NSGlobalDomain InitialKeyRepeat int 15 "short delay before repeat"
setd NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled bool false "smart quotes: off"
setd NSGlobalDomain NSAutomaticDashSubstitutionEnabled bool false "smart dashes: off"
# Hold a key to repeat it (for vim motions). Per app, so the accent menu
# still works everywhere else.
for domain in com.microsoft.VSCode dev.zed.Zed; do
    setd "$domain" ApplePressAndHoldEnabled bool false "hold key to repeat"
done

# Dock
setd com.apple.dock autohide-delay float 0 "no delay before showing"
setd com.apple.dock autohide-time-modifier float 0.3 "faster animation"

# Spaces & Mission Control
setd com.apple.dock mru-spaces bool false "don't reorder Spaces"

# Screenshots (new section; built-in tool only, Shottr has its own settings)
((DRY_RUN)) || mkdir -p "$HOME/Pictures/Screenshots"
setd com.apple.screencapture location string "$HOME/Pictures/Screenshots"
setd com.apple.screencapture disable-shadow bool true
```

Why these:

- **Key repeat** matters most: we use Neovim daily and this Mac is on the system default speed.
  They turn off the accent menu globally; per app gets the editing benefit without losing it.
- **Smart quotes and dashes** corrupt code and commands pasted through text fields.
- **Dock delay** is noticeable because we already auto-hide the Dock.

## Matter of taste

| Setting | Theirs | Note |
|---|---|---|
| Hidden files in Finder | Shown | Cmd+Shift+. toggles it on demand |
| Full path in Finder title | On | Redundant with the path bar |
| Warning when changing an extension | Off | The warning catches accidental renames |
| Save new documents to disk, not iCloud | On | Depends on iCloud use |
| Expanded save and print dialogs | On | Harmless |
| TextEdit in plain text | On | Harmless |
| Show `~/Library` | On | Useful, since Spaceman's config lives there; needs `chflags`, not `setd` |

## Don't adopt

| Theirs | Why not |
|---|---|
| `LSQuarantine` off | Removes the warning on downloaded apps, a security safeguard |
| Auto-capitalization and period shortcut off | We set both on explicitly |
| Spelling correction off | No need to change it without complaints |
| Dock icons at 36, minimize to app icon | We set 22 with magnification, and the opposite minimize choice |
| `AppleKeyboardUIMode` 3, Activity Monitor `ShowCategory` 0 | Ours (2 and 100) were captured from this Mac |
| `NSDisableAutomaticTermination` | Keeps idle apps in memory for little benefit |
| Safari settings | Need Full Disk Access for the terminal; we use Brave |
| Mail, Time Machine and App Store settings | No matching need |

## Engineering lessons

**1. One failed write should not end the run.** Their Safari writes failed without Full Disk
Access, and `set -e` silently skipped everything after them. We have the same weakness: `setd`
calls `defaults write` under `set -e`, so a failure exits before the summary prints. It also
records the change before attempting it. Fix: catch the failure, collect it in a `FAILED` list,
and show that list in the summary.

**2. Read back what you wrote.** Their Terminal font step checks the result because macOS can
accept a bad value and change nothing. Once `setd` handles failures, a re-read after each write
would catch this too.

**3. Comment the reason.** Their best comments record the bug behind odd-looking code. We do this
in places, and should do it for magic numbers.

**4. Upgrades need care.** This Mac has 45 outdated Homebrew packages and no scheduled upgrade.
Their script is too tied to their schedule to copy, but these rules are worth reusing: skip apps
that are open, never wait for a password, keep going after one failure, and offer `--check`.

## Suggested order

1. Done: make `setd` survive a failed write.
2. Done: add the [Adopt](#adopt) block.
3. Decide on the matter-of-taste items.
4. Done: add a Homebrew upgrade script (`scripts/brew-upgrade.sh`).

## Limits of this review

- Settings were compared by reading values. None were tested, and Apple may have stopped honoring
  some on macOS 27.
- Their repo has no license file, so reuse setting names and ideas rather than copying scripts.

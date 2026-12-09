#!/usr/bin/env bash
#
# Upgrade Homebrew tools, plus apps that aren't open. Runs weekly through a
# LaunchAgent once installed, or by hand at any time.
#
# Usage: scripts/brew-upgrade.sh              upgrade now
#        scripts/brew-upgrade.sh --dry-run    show what would be upgraded
#        scripts/brew-upgrade.sh --install    schedule it weekly
#        scripts/brew-upgrade.sh --uninstall  remove the schedule
#
# Open apps wait for a later run. Pinned packages (brew pin) are left alone.
# Packages in the Brewfile that aren't installed are reported, not installed.
# One failed package doesn't stop the rest. Every run ends with a notification.
# Log: ~/Library/Logs/brew-upgrade.log

set -euo pipefail

# Sunday 10:00. launchd runs a time missed during sleep at the next wake, but
# not one missed while the Mac was off. Rerun --install after changing these.
WEEKDAY=0
HOUR=10
MINUTE=0

LABEL="local.dotfiles.brew-upgrade"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/brew-upgrade.log"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
BREWFILE="$SCRIPT_DIR/../homebrew/.Brewfile"

usage() {
    printf 'Usage: %s [--dry-run | --install | --uninstall]\n' "$0" >&2
    exit 2
}

notify() {
    osascript - "$1" >/dev/null 2>&1 <<'APPLESCRIPT' || true
on run argv
    display notification (item 1 of argv) with title "Homebrew upgrade"
end run
APPLESCRIPT
}

install_agent() {
    mkdir -p "$(dirname "$PLIST")"
    cat >"$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$SELF</string>
        <string>--scheduled</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Weekday</key>
        <integer>$WEEKDAY</integer>
        <key>Hour</key>
        <integer>$HOUR</integer>
        <key>Minute</key>
        <integer>$MINUTE</integer>
    </dict>
</dict>
</plist>
PLIST
    plutil -lint -s "$PLIST"
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$PLIST"
    printf 'Scheduled weekly (weekday %d, %02d:%02d). Log: %s\n' "$WEEKDAY" "$HOUR" "$MINUTE" "$LOG"
}

uninstall_agent() {
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    printf 'Schedule removed.\n'
}

(($# <= 1)) || usage
DRY_RUN=0
SCHEDULED=0
case "${1:-}" in
    "") ;;
    --dry-run) DRY_RUN=1 ;;
    --scheduled) SCHEDULED=1 ;;
    --install) install_agent; exit ;;
    --uninstall) uninstall_agent; exit ;;
    *) usage ;;
esac

# launchd starts with a bare PATH and no locale.
export LANG="${LANG:-en_US.UTF-8}"
command -v brew >/dev/null 2>&1 || export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if ! ((DRY_RUN)); then
    mkdir -p "$(dirname "$LOG")"
    if [[ -f "$LOG" ]] && (($(stat -f %z "$LOG") > 1048576)); then mv "$LOG" "$LOG.old"; fi
    exec > >(tee -a "$LOG") 2>&1
    printf '\n=== %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
    caffeinate -i -w $$ & # don't sleep mid-upgrade

    FINISHED=0
    trap '((FINISHED)) || notify "Stopped before finishing. See $LOG"' EXIT
fi

die() {
    printf '%s\n' "$1"
    if ! ((DRY_RUN)); then
        FINISHED=1
        notify "$1 See $LOG"
    fi
    exit 1
}

# Outdated, unpinned package names, one per line. outdated <formula|cask>
outdated() {
    local json
    json="$(brew outdated "--$1" --json=v2)" || return 1
    jq -r '(.formulae + .casks)[] | select(.pinned | not) | .name' <<<"$json"
}

contains() { grep -qxF -- "$2" <<<"$1"; } # list item

join() { # items..., as "a, b, c"
    local out="" item
    for item in "$@"; do out="${out:+$out, }$item"; done
    printf '%s' "$out"
}

# Is this cask in use? When that can't be determined, assume it is.
cask_open() {
    local json apps app running
    json="$(brew info --cask --json=v2 "$1" 2>/dev/null)" || return 0
    apps="$(jq -r '.casks[].artifacts[] | .app? // empty | .[]
        | if type == "object" then .target // empty else . end | split("/") | last' <<<"$json")" || return 0
    running="$(ps -axo comm=)"
    while IFS= read -r app; do
        [[ -n "$app" ]] && grep -qF -- "/$app/Contents/" <<<"$running" && return 0
    done <<<"$apps"
    # Command-line casks (such as claude-code) run straight from the Caskroom.
    [[ -n "$(lsof -t +D "$(brew --caskroom)/${1##*/}" 2>/dev/null || true)" ]]
}

###############################################################################
# Find what's outdated
###############################################################################
if ! ((DRY_RUN)); then
    # After a wake, the network can take a while to come back.
    tries=1
    ((SCHEDULED)) && tries=5
    until brew update; do
        tries=$((tries - 1))
        ((tries > 0)) || die "Nothing upgraded: brew update failed."
        sleep 60
    done
    export HOMEBREW_NO_AUTO_UPDATE=1
fi

formula_list="$(outdated formula)" || die "Nothing upgraded: couldn't list outdated tools."
cask_list="$(outdated cask)" || die "Nothing upgraded: couldn't list outdated apps."

formulae=() casks=() open=() upgraded=() failed=() missing=()
while IFS= read -r name; do
    [[ -n "$name" ]] && formulae+=("$name")
done <<<"$formula_list"
while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    if cask_open "$name"; then open+=("$name"); else casks+=("$name"); fi
done <<<"$cask_list"

###############################################################################
# Compare with the Brewfile
###############################################################################
brewfile_error=""
if ! check="$(brew bundle check --verbose --no-upgrade --file="$BREWFILE" 2>&1)"; then
    while IFS= read -r name; do
        [[ -n "$name" ]] && missing+=("$name")
    done <<<"$(sed -nE 's/^[^A-Za-z]*(Cask|Formula|Tap) (.*) needs to be (installed|tapped).*/\2/p' <<<"$check")"
    ((${#missing[@]})) || brewfile_error="Brewfile check failed"
fi

print_list() { # heading items...
    local heading="$1"
    shift
    (($#)) || return 0
    printf '\n%s (%d):\n' "$heading" "$#"
    printf '  %s\n' "$@"
}

if ((DRY_RUN)); then
    print_list "Would upgrade tools" ${formulae[@]+"${formulae[@]}"}
    print_list "Would upgrade apps" ${casks[@]+"${casks[@]}"}
    print_list "Open, would skip" ${open[@]+"${open[@]}"}
    print_list "In the Brewfile but not installed" ${missing[@]+"${missing[@]}"}
    [[ -z "$brewfile_error" ]] || printf '\n%s:\n%s\n' "$brewfile_error" "$check"
    printf '\nDry run: nothing was upgraded.\n'
    exit 0
fi

###############################################################################
# Upgrade
###############################################################################
# --yes: Homebrew asks for confirmation by default, which would hang here.
if ((${#formulae[@]})); then
    brew upgrade --yes --formula "${formulae[@]}" </dev/null || true
fi

# One at a time, rechecking first: an app may have been opened meanwhile.
attempted=()
for name in ${casks[@]+"${casks[@]}"}; do
    if cask_open "$name"; then
        open+=("$name")
        continue
    fi
    attempted+=("$name")
    brew upgrade --yes --no-quit --cask "$name" </dev/null || true
done

# Whatever is still outdated didn't upgrade, whatever brew's exit code said.
formulae_left="$(outdated formula)" || die "Couldn't verify the upgrades."
casks_left="$(outdated cask)" || die "Couldn't verify the upgrades."
for name in ${formulae[@]+"${formulae[@]}"}; do
    if contains "$formulae_left" "$name"; then failed+=("$name"); else upgraded+=("$name"); fi
done
for name in ${attempted[@]+"${attempted[@]}"}; do
    if contains "$casks_left" "$name"; then failed+=("$name"); else upgraded+=("$name"); fi
done

###############################################################################
# Summary
###############################################################################
print_list "Upgraded" ${upgraded[@]+"${upgraded[@]}"}
print_list "Failed" ${failed[@]+"${failed[@]}"}
print_list "Skipped, open" ${open[@]+"${open[@]}"}
print_list "In the Brewfile but not installed" ${missing[@]+"${missing[@]}"}
[[ -z "$brewfile_error" ]] || printf '\n%s:\n%s\n' "$brewfile_error" "$check"

# Problems first: macOS cuts long notifications short.
message=""
((${#failed[@]} == 0)) || message="Failed: $(join "${failed[@]}"). "
message+="${#upgraded[@]} upgraded, ${#open[@]} skipped (open)."
((${#missing[@]} == 0)) || message+=" Not installed: $(join "${missing[@]}")."
[[ -z "$brewfile_error" ]] || message+=" $brewfile_error."
printf '\n%s\n' "$message"
FINISHED=1
notify "$message"

((${#failed[@]} == 0)) || exit 1

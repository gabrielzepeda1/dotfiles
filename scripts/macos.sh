#!/usr/bin/env bash
#
# Apply macOS system settings: Dock, Spaces, desktop & window behavior,
# menu bar, Finder, keyboard, trackpad and shortcuts.
#
# Usage: scripts/macos.sh [--dry-run]
#
# Each setting is compared with its current value; only differences are
# written. Both modes end with a summary of what changed (or would change)
# and what was already set. Safe to rerun. A setting that fails to apply is
# listed in the summary and doesn't stop the rest; the script then exits 1.
#
# Values were captured from the primary machine; edit them here, not in
# System Settings, to keep machines in sync. The Dock app list depends on
# the machine profile in ~/.brew_profile (work or personal).

set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
    printf 'This script supports macOS only.\n' >&2
    exit 1
fi

DRY_RUN=0
case "${1:-}" in
    "") ;;
    --dry-run) DRY_RUN=1 ;;
    *)
        printf 'Usage: %s [--dry-run]\n' "$0" >&2
        exit 1
        ;;
esac

PROFILE=""
[[ -f "$HOME/.brew_profile" ]] && PROFILE="$(<"$HOME/.brew_profile")"

# Results, one "section<TAB>label<TAB>current<TAB>target" line per setting.
CHANGES=()
ALREADY=()
FAILED=()
SECTION=""

section() { SECTION="$1"; }

record() { # changed? label current target
    local line
    line="$(printf '%s\t%s\t%s\t%s' "$SECTION" "$2" "$3" "$4")"
    if [[ "$1" == yes ]]; then CHANGES+=("$line"); else ALREADY+=("$line"); fi
}

fail() { # label current target reason
    FAILED+=("$(printf '%s\t%s\t%s\t%s' "$SECTION" "$1 [$4]" "$2" "$3")")
}

# value_matches <type> <current> <target>: compare as `defaults read` prints it.
value_matches() {
    [[ "$2" != "(unset)" ]] || return 1
    case "$1" in
        float) awk -v a="$2" -v b="$3" 'BEGIN { exit !(a + 0 == b + 0) }' ;;
        *) [[ "$2" == "$3" ]] ;;
    esac
}

# read_setting <type> <defaults read arguments...>
read_setting() {
    local type="$1" value
    shift
    value="$(defaults "$@" 2>/dev/null)" || value="(unset)"
    if [[ "$type" == bool ]]; then
        case "$value" in true | YES) value=1 ;; false | NO) value=0 ;; esac
    fi
    printf '%s' "$value"
}

# setd [-currentHost] <domain> <key> <bool|int|float|string> <value> [description]
setd() {
    local host=()
    if [[ "$1" == -currentHost ]]; then
        host=(-currentHost)
        shift
    fi
    local domain="$1" key="$2" type="$3" value="$4" desc="${5:-}"
    local label="$domain $key"
    [[ -n "$desc" ]] && label="$label ($desc)"
    ((${#host[@]})) && label="$label [currentHost]"

    local current want="$value" after err
    if [[ "$type" == bool ]]; then
        [[ "$value" == true ]] && want=1 || want=0
    fi
    current="$(read_setting "$type" ${host[@]+"${host[@]}"} read "$domain" "$key")"

    if value_matches "$type" "$current" "$want"; then
        record no "$label" "$current" "$want"
    elif ((DRY_RUN)); then
        record yes "$label" "$current" "$want"
    elif ! err="$(defaults ${host[@]+"${host[@]}"} write "$domain" "$key" "-$type" "$value" 2>&1)"; then
        fail "$label" "$current" "$want" "${err##*$'\n'}"
    else
        # macOS can accept a write and ignore it, so check that it took.
        after="$(read_setting "$type" ${host[@]+"${host[@]}"} read "$domain" "$key")"
        if value_matches "$type" "$after" "$want"; then
            record yes "$label" "$current" "$want"
        else
            fail "$label" "$current" "$want" "write had no effect"
        fi
    fi
}

# Disable a system keyboard shortcut (com.apple.symbolichotkeys entry).
# disable_hotkey <id> <description> <param1> <param2> <param3>
disable_hotkey() {
    local id="$1" desc="$2" current
    current="$(/usr/libexec/PlistBuddy -c "Print :AppleSymbolicHotKeys:$id:enabled" \
        "$HOME/Library/Preferences/com.apple.symbolichotkeys.plist" 2>/dev/null)" || current="(unset)"
    local label="shortcut $id ($desc)"
    if [[ "$current" == false ]]; then
        record no "$label" disabled disabled
        return
    fi
    [[ "$current" == true ]] && current=enabled
    local err
    if ((DRY_RUN)) || err="$(defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add "$id" \
        "<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>$3</integer><integer>$4</integer><integer>$5</integer></array><key>type</key><string>standard</string></dict></dict>" 2>&1)"; then
        record yes "$label" "$current" disabled
    else
        fail "$label" "$current" disabled "${err##*$'\n'}"
    fi
}

# Replace the Dock's pinned apps. Apps that aren't installed are skipped.
set_dock_apps() {
    local want=() app
    for app in "$@"; do
        if [[ -d "$app" ]]; then
            want+=("$app")
        else
            printf 'note: skipping Dock item, not installed: %s\n' "$app"
        fi
    done

    local current
    current="$(defaults read com.apple.dock persistent-apps 2>/dev/null |
        sed -nE 's/.*"_CFURLString" = "file:\/\/(.*)\/";/\1/p' |
        sed 's/%20/ /g')" || current=""

    local wanted names_current names_wanted
    wanted="$(printf '%s\n' "${want[@]}")"
    names_current="$(printf '%s' "$current" | xargs -I{} basename {} .app | paste -sd, - | sed 's/,/, /g')"
    names_wanted="$(printf '%s' "$wanted" | xargs -I{} basename {} .app | paste -sd, - | sed 's/,/, /g')"

    if [[ "$current" == "$wanted" ]]; then
        record no "com.apple.dock persistent-apps" "$names_current" "$names_wanted"
        return
    fi
    # One write for the whole list, so a failure can't leave it half-filled.
    local tiles=() err
    for app in "${want[@]}"; do
        tiles+=("<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$app</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>")
    done
    if ((DRY_RUN)) || err="$(defaults write com.apple.dock persistent-apps -array "${tiles[@]}" 2>&1)"; then
        record yes "com.apple.dock persistent-apps" "${names_current:-(empty)}" "$names_wanted"
    else
        fail "com.apple.dock persistent-apps" "${names_current:-(empty)}" "$names_wanted" "${err##*$'\n'}"
    fi
}

# Close System Settings so it doesn't overwrite what we write.
((DRY_RUN)) || osascript -e 'tell application "System Settings" to quit' 2>/dev/null || true

###############################################################################
section "Dock"
###############################################################################
setd com.apple.dock autohide bool true
setd com.apple.dock tilesize int 22
setd com.apple.dock magnification bool true
setd com.apple.dock largesize int 44
setd com.apple.dock orientation string bottom
setd com.apple.dock mineffect string scale
setd com.apple.dock minimize-to-application bool false
setd com.apple.dock show-recents bool false
setd com.apple.dock autohide-delay float 0 "no delay before showing"
setd com.apple.dock autohide-time-modifier float 0.3 "faster show/hide animation"

# Hot corners: none (bottom-right defaults to Quick Note).
for corner in tl tr bl br; do
    setd com.apple.dock "wvous-$corner-corner" int 1 "hot corner: none"
    setd com.apple.dock "wvous-$corner-modifier" int 0
done

dock_apps=(
    "/System/Applications/Apps.app"
    "/Applications/Brave Browser.app"
    "/System/Applications/Mail.app"
    "/Applications/Obsidian.app"
    "/Applications/Claude.app"
    "/Applications/Zed.app"
    "/Applications/WezTerm.app"
)
if [[ "$PROFILE" == "personal" ]]; then
    dock_apps+=(
        "/Applications/Proton Pass.app"
        "/Applications/Ente Auth.app"
        "/System/Applications/FaceTime.app"
    )
fi
dock_apps+=("/System/Applications/System Settings.app")
set_dock_apps "${dock_apps[@]}"

###############################################################################
section "Spaces & Mission Control"
###############################################################################
setd com.apple.dock expose-group-apps bool true "group windows by app"
setd com.apple.dock mru-spaces bool false "reorder Spaces by recent use: off"
setd com.apple.spaces spans-displays bool true "separate Spaces per display: off"

###############################################################################
section "Desktop & window management"
###############################################################################
# false = "Only in Stage Manager", i.e. click-to-show-desktop off.
setd com.apple.WindowManager EnableStandardClickToShowDesktop bool false "click wallpaper to show desktop: off"
# Native tiling off (Spaceman handles tiling).
setd com.apple.WindowManager EnableTilingByEdgeDrag bool false "native edge tiling: off"
setd com.apple.WindowManager EnableTiledWindowMargins bool false
setd com.apple.WindowManager HideDesktop bool true "Stage Manager: hide desktop items"
setd com.apple.WindowManager StandardHideWidgets bool false "show widgets on desktop"

###############################################################################
section "Menu bar"
###############################################################################
setd NSGlobalDomain _HIHideMenuBar bool false "auto-hide menu bar: off"
setd NSGlobalDomain AppleMenuBarVisibleInFullscreen bool false
setd com.apple.menuextra.clock ShowDate int 0 "clock: hide date"
setd com.apple.menuextra.clock ShowDayOfWeek bool true
setd com.apple.Siri StatusMenuVisible bool false
# Control Center modules: 2 = show in menu bar, 8 = don't show.
setd -currentHost com.apple.controlcenter BatteryShowPercentage bool true
setd -currentHost com.apple.controlcenter Bluetooth int 2 "show"
setd -currentHost com.apple.controlcenter Display int 2 "show"
setd -currentHost com.apple.controlcenter Weather int 2 "show"
setd -currentHost com.apple.controlcenter NowPlaying int 8 "hide"
setd -currentHost com.apple.controlcenter KeyboardBrightness int 8 "hide"
setd -currentHost com.apple.controlcenter Siri int 8 "hide"
setd -currentHost com.apple.controlcenter VPN int 8 "hide"
setd -currentHost com.apple.controlcenter VoiceControl int 8 "hide"

###############################################################################
section "Appearance"
###############################################################################
setd NSGlobalDomain AppleInterfaceStyle string Dark
setd NSGlobalDomain NSTableViewDefaultSizeMode int 2 "sidebar icons: medium"

###############################################################################
section "Finder"
###############################################################################
setd com.apple.finder FXPreferredViewStyle string Nlsv "list view"
setd com.apple.finder NewWindowTarget string PfAF "new window: Recents"
setd com.apple.finder ShowHardDrivesOnDesktop bool false
setd com.apple.finder ShowExternalHardDrivesOnDesktop bool true
setd com.apple.finder ShowRemovableMediaOnDesktop bool true
setd com.apple.finder FXRemoveOldTrashItems bool true "empty Trash after 30 days"
setd NSGlobalDomain AppleShowAllExtensions bool true "show all file extensions"
setd com.apple.finder ShowPathbar bool true "path bar"
setd com.apple.finder ShowStatusBar bool true "status bar"
setd com.apple.finder _FXSortFoldersFirst bool true "folders first"
setd com.apple.finder FXDefaultSearchScope string SCcf "search current folder"
setd com.apple.desktopservices DSDontWriteNetworkStores bool true "no .DS_Store on network volumes"
setd com.apple.desktopservices DSDontWriteUSBStores bool true "no .DS_Store on USB volumes"

###############################################################################
section "Keyboard & text"
###############################################################################
setd NSGlobalDomain AppleKeyboardUIMode int 2 "Tab moves between all controls"
setd com.apple.HIToolbox AppleFnUsageType int 2 "Fn key: Emoji & Symbols"
setd NSGlobalDomain NSAutomaticCapitalizationEnabled bool true
setd NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled bool true
setd NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled bool false "smart quotes: off"
setd NSGlobalDomain NSAutomaticDashSubstitutionEnabled bool false "smart dashes: off"
# Units of 15 ms: start repeating after 225 ms, then every 30 ms.
setd NSGlobalDomain InitialKeyRepeat int 15 "delay before key repeat"
setd NSGlobalDomain KeyRepeat int 2 "key repeat speed"
# Hold a key to repeat it. Per app, so the accent menu still works elsewhere.
for domain in com.microsoft.VSCode dev.zed.Zed; do
    setd "$domain" ApplePressAndHoldEnabled bool false "hold key to repeat"
done
disable_hotkey 60 "previous input source, Ctrl+Space" 32 49 262144
disable_hotkey 61 "next input source, Ctrl+Option+Space" 32 49 786432
disable_hotkey 64 "Spotlight search, Cmd+Space" 32 49 1048576

###############################################################################
section "Trackpad & mouse"
###############################################################################
for domain in com.apple.AppleMultitouchTrackpad com.apple.driver.AppleBluetoothMultitouch.trackpad; do
    setd "$domain" Clicking bool true "tap to click"
    setd "$domain" TrackpadRightClick bool true
    setd "$domain" TrackpadThreeFingerDrag bool false
    setd "$domain" TrackpadThreeFingerHorizSwipeGesture int 2
    setd "$domain" TrackpadFourFingerHorizSwipeGesture int 2
    setd "$domain" TrackpadThreeFingerVertSwipeGesture int 2
    setd "$domain" TrackpadFourFingerVertSwipeGesture int 2
    setd "$domain" ForceSuppressed bool false "Force Click: on"
done
setd -currentHost NSGlobalDomain com.apple.mouse.tapBehavior int 1 "tap to click"
setd NSGlobalDomain com.apple.trackpad.scaling float 0.875 "tracking speed"
setd NSGlobalDomain com.apple.mouse.scaling float 1 "mouse speed"

###############################################################################
section "Screenshots"
###############################################################################
# The built-in tool only; Shottr has its own settings.
screenshots="$HOME/Pictures/Screenshots"
if ((DRY_RUN)) || mkdir -p "$screenshots"; then
    setd com.apple.screencapture location string "$screenshots"
else
    fail "com.apple.screencapture location" "(unchanged)" "$screenshots" "could not create folder"
fi
setd com.apple.screencapture disable-shadow bool true "no window shadow"

###############################################################################
section "Apps"
###############################################################################
setd com.apple.ActivityMonitor ShowCategory int 100 "Activity Monitor: all processes"

###############################################################################
# Summary
###############################################################################
print_group() { # heading, then lines on stdin
    local heading="$1" last="" sec label cur want
    printf '\n%s\n' "$heading"
    while IFS=$'\t' read -r sec label cur want; do
        if [[ "$sec" != "$last" ]]; then
            printf '  [%s]\n' "$sec"
            last="$sec"
        fi
        if [[ "$cur" == "$want" ]]; then
            printf '    %s = %s\n' "$label" "$cur"
        else
            printf '    %s: %s -> %s\n' "$label" "$cur" "$want"
        fi
    done
}

if ((DRY_RUN)); then
    change_heading="Would change (${#CHANGES[@]}):"
else
    change_heading="Changed (${#CHANGES[@]}):"
fi

if ((${#CHANGES[@]})); then
    printf '%s\n' "${CHANGES[@]}" | print_group "$change_heading"
else
    printf '\n%s\n  nothing\n' "$change_heading"
fi
if ((${#ALREADY[@]})); then
    printf '%s\n' "${ALREADY[@]}" | print_group "Already set (${#ALREADY[@]}):"
fi
if ((${#FAILED[@]})); then
    printf '%s\n' "${FAILED[@]}" | print_group "Failed (${#FAILED[@]}):"
fi
printf '\nProfile: %s\n' "${PROFILE:-none (set ~/.brew_profile for profile-specific Dock apps)}"

if ((DRY_RUN)); then
    printf 'Dry run: nothing was written. Run without --dry-run to apply.\n'
    exit 0
fi
if ((${#CHANGES[@]} == 0)); then
    ((${#FAILED[@]} == 0)) || exit 1
    exit 0
fi

# Reload shortcut and keyboard preferences, then restart affected UI.
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u 2>/dev/null || true
for app in Dock Finder SystemUIServer ControlCenter; do
    killall "$app" 2>/dev/null || true
done
printf 'Applied. Some settings (trackpad, Spaces across displays) take effect after logging out.\n'
((${#FAILED[@]} == 0)) || exit 1

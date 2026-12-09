#!/usr/bin/env bash
#
# Set up a Mac mini to run 24/7: self-hosted services and AI agents, reached
# over SSH. Run it on that Mac, after scripts/macos.sh.
#
# Usage: scripts/macos-server.sh [--dry-run]
#
# Power: never sleep, restart after a power failure, wake for network access.
# SSH: Remote Login on, keys only (no password logins).
# Also reports what it can't safely change: FileVault, automatic login and
# the firewall.
#
# Each setting is compared with its current value; only differences are
# written, and each write is read back. Asks for your admin password once.
# Desktop Macs only: on a laptop, never sleeping would keep it awake in a bag.
#
# Before the first run, copy your laptop's key to this Mac, or SSH is left
# accepting passwords: on the laptop, run  ssh-copy-id <user>@<this-mac>
# Ending password logins doesn't affect SSH sessions that are already open.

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

# Sorts before macOS's own 100-macos.conf; sshd keeps the first value it reads.
SSHD_DROPIN="${SSHD_DROPIN:-/etc/ssh/sshd_config.d/050-dotfiles.conf}" # override for tests only
SSHD_SETTINGS='# Managed by ~/dotfiles/scripts/macos-server.sh. Keys only, no passwords.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no'

LAPTOP=0
# Here-strings, not pipes: with pipefail, grep -q closing a pipe early can
# kill the writer and fail the whole line.
grep -q InternalBattery <<<"$(pmset -g batt)" && LAPTOP=1
if ((LAPTOP && !DRY_RUN)); then
    printf 'This Mac has a battery. This script is for a desktop Mac that stays plugged in.\n' >&2
    printf 'Use --dry-run to preview it here.\n' >&2
    exit 1
fi

# Results, one "section<TAB>label<TAB>current<TAB>target" line per setting.
CHANGES=()
ALREADY=()
FAILED=()
NOTES=()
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

note() { NOTES+=("$1"); }

if ! ((DRY_RUN)); then
    printf 'Admin password needed for power and SSH settings.\n'
    sudo -v
    # Keep sudo's timestamp fresh until this script exits.
    while kill -0 $$ 2>/dev/null; do
        sudo -n true 2>/dev/null || true
        sleep 50
    done &
fi

###############################################################################
section "Power"
###############################################################################
# The power adapter's value, as `pmset -g custom` lists it.
pm_get() {
    awk -v key="$1" '
        /^AC Power/ { ac = 1; next }
        /^[^ ]/     { ac = 0 }
        ac && $1 == key && !found { print $2; found = 1 }
        END { if (!found) print "(unset)" }' <<<"$(pmset -g custom)"
}

# pm_set <key> <value> [description]
pm_set() {
    local key="$1" value="$2" label="pmset $1" current err
    [[ -n "${3:-}" ]] && label="$label ($3)"
    if ! grep -qxF "$key" <<<"$(awk 'NR > 1 { print $1 }' <<<"$(pmset -g cap)")"; then
        note "$label: not supported on this Mac, skipped."
        return
    fi
    current="$(pm_get "$key")"
    if [[ "$current" == "$value" ]]; then
        record no "$label" "$current" "$value"
    elif ((DRY_RUN)); then
        record yes "$label" "$current" "$value"
    elif ! err="$(sudo pmset -a "$key" "$value" 2>&1)"; then
        fail "$label" "$current" "$value" "${err##*$'\n'}"
    elif [[ "$(pm_get "$key")" != "$value" ]]; then
        fail "$label" "$current" "$value" "write had no effect"
    else
        record yes "$label" "$current" "$value"
    fi
}

pm_set sleep 0 "never sleep"
pm_set disksleep 0 "never sleep disks"
pm_set displaysleep 10 "display off after 10 min"
pm_set womp 1 "wake for network access"
pm_set autorestart 1 "restart after power failure"
pm_set powernap 0 "Power Nap: off"

###############################################################################
section "SSH"
###############################################################################
remote_login_on() {
    grep -q '"com.openssh.sshd" => enabled' <<<"$(launchctl print-disabled system 2>/dev/null)"
}

label="Remote Login"
if remote_login_on; then
    record no "$label" on on
elif ((DRY_RUN)); then
    record yes "$label" off on
else
    # What the Remote Login switch in System Settings does. Bootstrap fails
    # harmlessly when the service is already loaded.
    sudo launchctl enable system/com.openssh.sshd || true
    sudo launchctl bootstrap system /System/Library/LaunchDaemons/ssh.plist 2>/dev/null || true
    if remote_login_on && nc -z -G 2 127.0.0.1 22 2>/dev/null; then
        record yes "$label" off on
    else
        fail "$label" off on "turn it on in System Settings > General > Sharing"
    fi
fi

# Password logins: off, but only once a key can log in instead.
label="password logins ($SSHD_DROPIN)"
key_count=0
if [[ -s "$HOME/.ssh/authorized_keys" ]]; then
    key_count="$(ssh-keygen -l -f "$HOME/.ssh/authorized_keys" 2>/dev/null | grep -c . || true)"
fi

if [[ -f "$SSHD_DROPIN" && "$(<"$SSHD_DROPIN")" == "$SSHD_SETTINGS" ]]; then
    record no "$label" off off
elif ((key_count == 0)); then
    fail "$label" on off "no key in ~/.ssh/authorized_keys; from your laptop run: ssh-copy-id $USER@$(scutil --get LocalHostName).local"
elif ((DRY_RUN)); then
    record yes "$label" on off
else
    tmp="$(mktemp)"
    printf '%s\n' "$SSHD_SETTINGS" >"$tmp"
    if ! sudo install -m 644 -o root -g wheel "$tmp" "$SSHD_DROPIN"; then
        fail "$label" on off "could not write the file"
    elif ! err="$(sudo sshd -t 2>&1)"; then
        # Never leave sshd with a config it rejects.
        sudo rm -f "$SSHD_DROPIN"
        fail "$label" on off "sshd rejected the config, removed it: ${err##*$'\n'}"
    elif grep -qx 'passwordauthentication no' <<<"$(sudo sshd -T 2>/dev/null)"; then
        record yes "$label" on off
    else
        fail "$label" on off "sshd still allows passwords"
    fi
    rm -f "$tmp"
fi
note "SSH keys that can log in: $key_count."

###############################################################################
section "Checks"
###############################################################################
# Reported only. Changing these needs a decision or System Settings.
if fdesetup isactive >/dev/null 2>&1; then
    note "FileVault is on: after a restart (a power failure too), nothing runs and SSH is down until someone types the password at this Mac."
fi
if ! defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser >/dev/null 2>&1; then
    note "Automatic login is off: apps and LaunchAgents (Tailscale app, Ollama app, brew-upgrade) start only after you log in."
fi
if [[ "$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null)" != *enabled* ]]; then
    note "Firewall is off: every service listening on this Mac is reachable from your local network."
fi
if [[ ! -d /Applications/Tailscale.app ]]; then
    note "Tailscale isn't installed: SSH works only on your local network."
fi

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
if ((${#NOTES[@]})); then
    printf '\nNotes:\n'
    printf '  - %s\n' "${NOTES[@]}"
fi

if ((DRY_RUN)); then
    ((LAPTOP)) && printf '\nThis Mac has a battery: a real run would refuse here.\n'
    printf '\nDry run: nothing was written. Run without --dry-run to apply.\n'
    exit 0
fi
if ((${#CHANGES[@]})); then
    printf '\nTo check from your laptop that passwords are refused:\n'
    printf '  ssh -o PubkeyAuthentication=no %s@%s.local   (should fail)\n' "$USER" "$(scutil --get LocalHostName)"
fi
((${#FAILED[@]} == 0)) || exit 1

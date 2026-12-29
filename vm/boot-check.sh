#!/usr/bin/bash
# Reports over the serial port, then switches the machine off.
set -uo pipefail

ok=1
problem() {
    echo "BOOTCHECK PROBLEM: $*"
    ok=0
}

echo "BOOTCHECK start"
state=$(timeout 600 systemctl is-system-running --wait)
echo "system state: $state"
# Give the login screen time to start, or to crash.
sleep 45

systemctl --failed --no-pager --plain
failed=$(systemctl --failed --no-legend --plain)
[[ -z $failed ]] || problem "there are failed units"
[[ $state == running || $state == degraded ]] || problem "the system did not finish starting"
systemctl is-active --quiet display-manager.service || problem "the login manager is not running"
# Process names are cut to 15 characters (sddm-greeter-qt6).
pgrep -x sddm-greeter-qt >/dev/null || problem "the login screen is not running"
pgrep -x weston >/dev/null || problem "weston is not running"
id test >/dev/null || problem "the test user is missing"
# Log the test user into Hyprland and see whether the shell comes up.
printf '[Autologin]\nUser=test\nSession=hyprland.desktop\n' > /etc/sddm.conf.d/99-bootcheck.conf
systemctl restart display-manager.service
sleep 90
uid=$(id -u test)
pgrep -x Hyprland >/dev/null || problem "Hyprland is not running after login"
pgrep -x quickshell >/dev/null || problem "the shell is not running"
log=$(find "/run/user/$uid/quickshell" -name '*.log' -type f -exec cat {} + 2>/dev/null)
echo "--- shell log"
echo "$log" | tail -n 80
grep -q 'Configuration Loaded' <<<"$log" || problem "the shell did not load its files"
grep -qE 'ERROR|TypeError|ReferenceError' <<<"$log" && problem "the shell reports errors"
instance=$(ls "/run/user/$uid/hypr" 2>/dev/null | head -n 1)
desk() {
    runuser -u test -- env XDG_RUNTIME_DIR="/run/user/$uid" HYPRLAND_INSTANCE_SIGNATURE="$instance" hyprctl "$@"
}
layers=$(desk layers)
grep -q 'avola-topbar' <<<"$layers" || problem "there is no top bar"
errors=$(desk configerrors)
echo "--- Hyprland config errors: $errors"
[[ -z ${errors//[[:space:]]/} ]] || problem "Hyprland reports config errors"
# The host takes a picture of the screen now.
echo "BOOTCHECK SCREEN"
sleep 20
cat /etc/os-release

if [[ $ok == 1 ]]; then
    echo "BOOTCHECK RESULT OK"
else
    for unit in $(awk '{print $1}' <<<"$failed") sddm.service; do
        journalctl -b --no-pager -u "$unit" | tail -n 80
    done
    journalctl -b --no-pager -p err | tail -n 80
    echo "BOOTCHECK RESULT FAILED"
fi
systemctl poweroff

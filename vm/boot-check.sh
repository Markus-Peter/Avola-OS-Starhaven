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

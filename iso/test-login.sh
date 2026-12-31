#!/usr/bin/bash
# Handed to the virtual machine by the test: the stick's entry "Test the login screen".
exec > /dev/ttyS0 2>&1
set -uo pipefail
ok=1
problem() { echo "ISOTEST PROBLEM: $*"; ok=0; }
echo "ISOTEST start"
timeout 300 systemctl is-system-running --wait
sleep 20
pgrep -x sddm-greeter-qt >/dev/null || problem "the login screen does not come from the stick"
echo "ISOTEST SCREEN login-test"
sleep 10
echo "ISOTEST TYPE login"
sleep 45
pgrep -u liveuser -x Hyprland >/dev/null || problem "the password of the login test does not work"
pgrep -f 'avola-login-test report' >/dev/null || problem "the login test does not say how it went"
echo "ISOTEST SCREEN login-test-report"
sleep 10
journalctl -b --no-pager | grep -E 'Login screen:|start-up picture'
[[ $ok == 1 ]] && echo "ISOTEST LOGIN OK"
sync
systemctl poweroff

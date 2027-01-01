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
# On real computers the login screen holds the graphics card a moment too long after the password.
# This takes the card in the gap between login screen and desktop.
cat > /run/hold.py <<'HOLD'
import fcntl, glob, os, time
card = os.open(glob.glob("/dev/dri/card*")[0], os.O_RDWR)
try:
    fcntl.ioctl(card, 0x641F, 0)  # DRM_IOCTL_DROP_MASTER
except OSError:
    pass
end = time.time() + 60
while time.time() < end:
    try:
        fcntl.ioctl(card, 0x641E, 0)  # DRM_IOCTL_SET_MASTER
    except OSError:
        continue
    print("the graphics card is busy", flush=True)
    time.sleep(4)
    break
HOLD
python3 /run/hold.py &
sleep 1
echo "ISOTEST TYPE login"
sleep 45
pgrep -u liveuser -x Hyprland >/dev/null || problem "the password of the login test does not work"
journalctl -b --no-pager | grep -q 'Desktop: try' || problem "the test with a busy graphics card after the password tested nothing"
compgen -G '/home/liveuser/.cache/hyprland/hyprlandCrashReport*' >/dev/null && problem "reports of the failed tries are left"
pgrep -f 'avola-login-test report' >/dev/null || problem "the login test does not say how it went"
echo "ISOTEST SCREEN login-test-report"
sleep 10
journalctl -b --no-pager | grep -E 'Login screen:|Desktop:|start-up picture'
[[ $ok == 1 ]] && echo "ISOTEST LOGIN OK"
sync
systemctl poweroff

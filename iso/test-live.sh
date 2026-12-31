#!/usr/bin/bash
# Handed to the virtual machine by the test, it is not on the stick. Looks at the live
# system, then installs onto the empty disk without anybody at the keyboard.
exec > /dev/ttyS0 2>&1
set -uo pipefail
ok=1
problem() { echo "ISOTEST PROBLEM: $*"; ok=0; }
picture() { echo "ISOTEST SCREEN $1"; sleep 15; }
echo "ISOTEST start"
timeout 300 systemctl is-system-running --wait
systemctl --failed --no-pager --plain
mokutil --sb-state | grep -q 'SecureBoot enabled' || problem "Secure Boot is off in this test"
podman image exists localhost/avola-install:latest || problem "the image to install is not on the stick"
curl -s -m 8 -o /dev/null https://ghcr.io && problem "this test should have no internet"
as_live() {
    local uid instance
    uid=$(id -u liveuser) instance=$(ls "/run/user/$(id -u liveuser)/hypr" 2>/dev/null | head -n 1)
    runuser -u liveuser -- env XDG_RUNTIME_DIR="/run/user/$uid" HYPRLAND_INSTANCE_SIGNATURE="$instance" \
        WAYLAND_DISPLAY=wayland-1 DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" "$@"
}
asking() { [[ $(as_live quickshell ipc -p /usr/share/avola/shell call driverkey open 2>/dev/null) == true ]]; }
# Secure Boot is on, so before the installer comes the password for the driver key.
for (( waited = 0; waited < 240; waited += 5 )); do asking && break; sleep 5; done
if asking; then
    sleep 20
    picture driver-key
    echo "ISOTEST TYPE driverkey"
    sleep 30
    compgen -G '/sys/firmware/efi/efivars/MokNew-*' >/dev/null || problem "the driver key was not handed to the computer"
    mokutil --list-new | grep 'Subject:'
    picture driver-key-set
    echo "ISOTEST TYPE enter"
    sleep 10
    asking && problem "the window for the driver key does not close"
else
    problem "nobody asks for the password of the driver key"
fi
for (( waited = 0; waited < 240; waited += 5 )); do
    pgrep -u liveuser -f anaconda-webui >/dev/null && pgrep -u liveuser firefox >/dev/null && break
    sleep 5
done
sleep 45
picture live
pgrep -u liveuser -x Hyprland >/dev/null || problem "the live desktop did not start"
pgrep -u liveuser -x quickshell >/dev/null || problem "the live desktop has no shell"
pgrep -x ptla >/dev/null && problem "PTLA-portal opens in the live system"
uid=$(id -u liveuser)
instance=$(ls "/run/user/$uid/hypr" | head -n 1)
windows=$(runuser -u liveuser -- env XDG_RUNTIME_DIR="/run/user/$uid" HYPRLAND_INSTANCE_SIGNATURE="$instance" hyprctl clients)
echo "$windows" | grep -E 'class:|title:'
grep -qiE 'class: .*(firefox|anaconda|liveinst)' <<<"$windows" || problem "the installer's window did not open"
# A person creates the first user here, so that page must not be hidden.
grep -q 'hidden_webui_pages' /run/anaconda/anaconda.conf || problem "the installer's settings cannot be read"
grep -A6 '^hidden_webui_pages' /run/anaconda/anaconda.conf | grep -q 'accounts' && problem "the installer hides the page for the first user"
[[ $ok == 1 ]] || { journalctl -b --no-pager | grep -iE 'anaconda|liveinst|cockpit|webui|pkexec|avola' | tail -n 60; tail -n 40 /tmp/anaconda.log; }

# Only one installer may run: close the one with the window.
pkill -f webui-desktop; pkill -u liveuser firefox; pkill -f 'bin/anaconda'
sleep 10
pkill -KILL -f 'bin/anaconda|pyanaconda'
rm -f /run/user/0/anaconda.pid /var/run/anaconda.pid
# Open it again, this time so that the test can press and type in the window.
cat > /run/iso-as <<AS
#!/usr/bin/bash
exec runuser -u liveuser -- env HOME=/home/liveuser XDG_RUNTIME_DIR=/run/user/$uid HYPRLAND_INSTANCE_SIGNATURE=$instance \
    WAYLAND_DISPLAY=wayland-1 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus "\$@"
AS
chmod 755 /run/iso-as
/run/iso-as systemctl --user set-environment MOZ_MARIONETTE=1
/run/iso-as hyprctl dispatch 'hl.dsp.exec_cmd("liveinst")'
if [[ $ok == 1 ]]; then
    if timeout 3600 python3 -u "$CREDENTIALS_DIRECTORY/avola.window" testdisk test; then
        # The button must really restart the computer; the test machine then ends.
        sleep 120
        problem "the button at the end does not restart the computer"
    else
        problem "the installation in the window failed"
    fi
fi
for file in /tmp/anaconda.log /tmp/program.log /tmp/packaging.log /tmp/storage.log /tmp/avola-*.log; do
    echo "### $file"; tail -n 40 "$file"
done
ps axo pid,stat,etimes,wchan:30,args | tail -n 60
journalctl -b --no-pager | tail -n 60
sync
systemctl poweroff

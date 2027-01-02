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
ipc() { as_live quickshell ipc -p /usr/share/avola/shell call "$@" 2>/dev/null; }
asking() { [[ $(ipc driverkey open) == true ]]; }
requested() { compgen -G '/sys/firmware/efi/efivars/MokNew-*' >/dev/null; }
until_true() { local waited; for (( waited = 0; waited < $1; waited += 2 )); do "${@:2}" && return; sleep 2; done; return 1; }
welcoming() { [[ $(ipc stick asking) == true ]]; }
click() { as_live hyprctl dispatch 'hl.dsp.exec_cmd("avola-install")'; }    # what the dock does
# Types the password for the driver key; the marks need a name of their own each time.
give_key() {    # <"" or "-again">
    if ! until_true 60 asking; then problem "nobody asks for the password of the driver key"; return; fi
    sleep 5
    [[ -n $1 ]] || picture driver-key
    echo "ISOTEST TYPE driverkey$1"
    sleep 25
    requested || problem "the driver key was not handed to the computer"
    [[ -n $1 ]] || picture driver-key-set
    echo "ISOTEST TYPE enter$1"
    sleep 10
    asking && problem "the window for the driver key does not close"
}
# First the question: try or install? Escape means try, and nothing may happen then.
if until_true 240 welcoming; then
    sleep 15
    [[ $(ipc stick chosen) == "en_US us" ]] || problem "the stick does not start in American English: $(ipc stick chosen)"
    picture try-install
    # The rest of this test is French.
    ipc stick choose fr_FR fr
    sleep 5
    localectl status | grep -q 'X11 Layout: fr' || problem "the keyboard of the first window does not count"
    picture try-install-french
    echo "ISOTEST TYPE escape"
    sleep 25
    pgrep -u liveuser -x quickshell >/dev/null || problem "the bars do not come back in the chosen language"
    tr '\0' '\n' < "/proc/$(pgrep -u liveuser -x quickshell | head -n 1)/environ" | grep -qx 'LANG=fr_FR.UTF-8' || problem "the desktop on the stick does not speak the chosen language"
    welcoming && problem "the question try or install does not close"
    asking && problem "trying asks for a password"
    requested && problem "trying asks the computer for something"
    pgrep -f 'bin/anaconda' >/dev/null && problem "trying opens the installer"
    pgrep -f /usr/bin/avola-install >/dev/null && problem "trying leaves the installer waiting"
    picture trying
else
    problem "nobody asks: try or install?"
fi
# Then the icon in the dock.
click
give_key ""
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
# Closed without installing: the computer must not ask about the key at the next start.
until_true 40 eval '! requested' || problem "the request for the driver key stays although nothing was installed"
until_true 20 eval '! pgrep -f /usr/bin/avola-install >/dev/null' || problem "the installer cannot be opened again"
# Open it again, this time so that the test can press and type in the window.
cat > /run/iso-as <<AS
#!/usr/bin/bash
exec runuser -u liveuser -- env HOME=/home/liveuser XDG_RUNTIME_DIR=/run/user/$uid HYPRLAND_INSTANCE_SIGNATURE=$instance \
    WAYLAND_DISPLAY=wayland-1 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus "\$@"
AS
chmod 755 /run/iso-as
/run/iso-as systemctl --user set-environment MOZ_MARIONETTE=1
/run/iso-as hyprctl dispatch 'hl.dsp.exec_cmd("avola-install")'
give_key -again
if [[ $ok == 1 ]]; then
    if timeout 3600 python3 -u "$CREDENTIALS_DIRECTORY/avola.window" zydisk-1 zy-1; then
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

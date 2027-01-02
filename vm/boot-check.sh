#!/usr/bin/bash
# Reports over the serial port, then switches the machine off.
set -uo pipefail

ok=1
problem() {
    echo "BOOTCHECK PROBLEM: $*"
    ok=0
}

# If this script itself breaks off, the machine must still switch off, or the test waits for hours.
trap 'echo "BOOTCHECK PROBLEM: the test broke off"; sync; systemctl poweroff' EXIT

echo "BOOTCHECK start"
# The Flatpaks are checked at the end; downloading them now would slow the test down.
systemctl stop avola-flathub.timer
state=$(timeout 600 systemctl is-system-running --wait)
echo "system state: $state"
# The login does not wait for disks on the network, Fedora's time servers are there, and the
# processor belongs to our power modes alone.
! systemctl --quiet is-enabled iscsi-starter.service iscsi-onboot.service || problem "the services for network disks are on"
[[ $(readlink /etc/NetworkManager/dispatcher.d/04-iscsi) == /dev/null ]] || problem "the script for network disks is on"
journalctl -b --no-pager -u iscsi.service | grep -q Starting && problem "the service for network disks was started"
sed -i 's/^pool .*/server _gateway iburst/' /etc/chrony.conf
systemctl restart chronyd.service
grep -q '^pool 2.fedora.pool.ntp.org' /etc/chrony.conf && grep -q '^server _gateway' /etc/chrony.conf || problem "Fedora's time servers do not come back"
jq -e '.cpuSettingsEnabled == false and .fanControlEnabled == true' /etc/tcc/settings >/dev/null || problem "TUXEDO's service still sets the processor: $(cat /etc/tcc/settings)"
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
[[ -d /root/ ]] || problem "there is no home for root"
id test >/dev/null || problem "the test user is missing"
# A picture of the login screen.
echo "BOOTCHECK SCREEN login"
sleep 20
# On real computers the start-up picture can hold the graphics card a moment too long. Weston gives up then.
cat > /run/hold.py <<'HOLD'
import fcntl, glob, os, time
cards = [os.open(card, os.O_RDWR) for card in glob.glob("/dev/dri/card*")]
for card in cards:
    fcntl.ioctl(card, 0x641E, 0)  # DRM_IOCTL_SET_MASTER
print("the graphics card is busy", flush=True)
time.sleep(4)
HOLD
systemctl stop display-manager.service
sleep 2
began=$(date '+%F %T')
python3 /run/hold.py &
sleep 1
systemctl start display-manager.service
sleep 10
journalctl --since "$began" --no-pager | grep -E 'Login screen:|start-up picture|resource busy' | cut -c1-200 | tail -n 5
journalctl --since "$began" --no-pager | grep -q 'Login screen: try' || problem "the test with a busy graphics card tested nothing"
pgrep -x sddm-greeter-qt >/dev/null && pgrep -x weston >/dev/null || problem "no login screen if the graphics card is busy for a moment"
# And until the start-up picture is gone, nothing starts.
printf '#!/usr/bin/bash\nsleep 3\n:\n' > /run/plymouthd
chmod 755 /run/plymouthd
/run/plymouthd &
SECONDS=0
/usr/libexec/avola-login-screen --wait
(( SECONDS >= 2 )) || problem "the login screen does not wait for the start-up picture"
# Log the test user into Hyprland and see whether the shell comes up.
printf '[Autologin]\nUser=test\nSession=hyprland.desktop\n' > /etc/sddm.conf.d/99-bootcheck.conf
systemctl restart display-manager.service
sleep 90
uid=$(id -u test)
home=$(getent passwd test | cut -d: -f6)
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
for layer in avola-dock avola-wallpaper; do
    grep -q "$layer" <<<"$layers" || problem "there is no $layer"
done
session() {
    runuser -u test -- env XDG_RUNTIME_DIR="/run/user/$uid" HYPRLAND_INSTANCE_SIGNATURE="$instance" \
        WAYLAND_DISPLAY=wayland-1 DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
        QT_QPA_PLATFORMTHEME=qt6ct "$@"
}
shell() {
    session quickshell ipc -p /usr/share/avola/shell call "$@"
}
# PTLA-portal's welcome comes at the first login.
desk clients | grep -q 'PTLA' || problem "PTLA-portal does not welcome a new user"
# So does the tour of Avola. Both can be told not to come again.
[[ $(shell welcome showing) == true ]] || problem "the welcome tour does not open for a new user"
desk clients | grep -q 'Welcome to Avola' || problem "the welcome tour has no window"
echo "BOOTCHECK SCREEN welcome"
sleep 20
shell welcome page 9
echo "BOOTCHECK SCREEN welcome-look"
sleep 15
shell welcome close
pkill -x ptla
session /usr/libexec/ptla/backend startup off
session timeout 20 ptla --startup || problem "PTLA-portal opens although it was told not to"
session /usr/libexec/ptla/backend startup on
session gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify \
    "Boot check" 0 "" "A test message" "Notifications work." "[]" "{}" 20000 >/dev/null \
    || problem "a notification could not be sent"
sleep 3
desk layers | grep -q 'avola-notifications' || problem "the notification is not shown"
# The host takes a picture of the screen now.
echo "BOOTCHECK SCREEN desktop"
sleep 20
# A program installed now, for everyone or for one person, is found at once.
applications=/var/lib/flatpak/exports/share/applications
printf '[Desktop Entry]\nType=Application\nName=Boot check\nExec=true\n' > /tmp/bootcheck.desktop
cp /tmp/bootcheck.desktop "$applications/org.avola.BootCheck.desktop" || problem "there is no folder for Flatpak programs"
session cp /tmp/bootcheck.desktop "$(getent passwd test | cut -d: -f6)/.local/share/flatpak/exports/share/applications/org.avola.BootCheckOwn.desktop" \
    || problem "there is no folder for a person's own Flatpak programs"
sleep 3
for id in org.avola.BootCheck org.avola.BootCheckOwn; do
    [[ $(shell launcher knows "$id") == true ]] || problem "the launcher does not notice a new program ($id)"
done
rm -f "$applications/org.avola.BootCheck.desktop"
# The launcher, then the lock screen and unlocking it with the password.
shell launcher toggle
sleep 3
echo "BOOTCHECK SCREEN launcher"
sleep 20
shell launcher toggle
shell lock lock
sleep 5
[[ $(shell lock locked) == true ]] || problem "the screen did not lock"
echo "BOOTCHECK SCREEN lock"
sleep 20
echo "BOOTCHECK TYPE lock"
sleep 30
[[ $(shell lock locked) == false ]] || problem "the password did not unlock the screen"
# No lock or sleep for the rest of the test.
shell settings set lockAfter 0
shell settings set sleepAfter 0
picture() { echo "BOOTCHECK SCREEN $1"; sleep "${2:-15}"; }

# Two virtual machines share the tests, to be done sooner.
desktop_part() {
# The float button and Super+T use this.
session kitty >/dev/null 2>&1 &
sleep 8
desk layers | grep -q 'avola-notifications' && problem "the notification does not go away"
shell window float
sleep 3
window=$(desk activewindow -j)
echo "$window" | grep -E '"(floating|size|at)"' -A3
echo "$window" | grep -q '"floating": true' || problem "the window does not float"
echo "BOOTCHECK SCREEN window"
sleep 20
# The screenshot editor opens with a picture of the whole screen.
session avola-screenshot all >/dev/null 2>&1 &
sleep 8
desk clients | grep -qi 'swappy' || problem "the screenshot editor does not open"
echo "BOOTCHECK SCREEN shot"
sleep 20
# Every pop-up opens.
for name in settings sound network bluetooth battery calendar clipboard power keys caffeine; do
    shell panel toggle "$name"
    sleep 3
    desk layers | grep -q 'avola-popup' || problem "the $name pop-up does not open"
    if [[ $name == settings || $name == keys || $name == network ]]; then
        echo "BOOTCHECK SCREEN $name"
        sleep 20
    fi
    shell panel toggle "$name"
    sleep 1
done
# Programs can ask whether the desktop is dark: 1 means dark.
dark=$(session gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop \
    --method org.freedesktop.portal.Settings.ReadOne org.freedesktop.appearance color-scheme 2>&1)
echo "colour scheme: $dark"
[[ $dark == *"uint32 1"* ]] || problem "programs are not told that the desktop is dark"
# Sound on and off can be told apart (this machine has no speakers, so it gets pretended ones).
session pactl load-module module-null-sink sink_name=bootcheck >/dev/null
session pactl load-module module-null-sink media.class=Audio/Source/Virtual sink_name=bootcheckmic >/dev/null
sleep 2
shell panel toggle sound
sleep 3
echo "BOOTCHECK SCREEN sound-on"
sleep 15
session wpctl set-mute @DEFAULT_AUDIO_SINK@ 1
session wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1
sleep 1
echo "BOOTCHECK SCREEN sound-off"
sleep 15
session wpctl set-mute @DEFAULT_AUDIO_SINK@ 0
session wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0
shell panel toggle sound
# Two themes are not part of the system: loaded from our own place, as with the button.
own() { session python3 -B /usr/share/avola/shell/themes.py "$@"; }
[[ $(own list | jq -r '[.themes[] | select(.here) | .id] | join(" ")') == supernova ]] || problem "more than Supernova is part of the system"
for name in avola midgard; do
    own install "$name" > /dev/null || problem "the theme $name cannot be loaded"
done
# The themes: each one with its picture; many choices at once must all be kept.
for name in avola midgard supernova midgard; do
    shell settings theme "$name"
    now=$(shell settings themeNow)
    echo "theme: $now"
    [[ $now == *"/themes/$name "* ]] || problem "the theme $name does not come"
done
shell settings set wallpaper '"rain"'
sleep 6
echo "BOOTCHECK SCREEN midgard"
sleep 15
ls -d "$home"/.local/share/icons/avola-cursor-* || problem "there is no pointer for Midgard"
shell settings theme avola
sleep 6
echo "BOOTCHECK SCREEN avola"
sleep 15
[[ $(shell settings themeNow) == *"/themes/avola arches"* ]] || problem "the theme goes back by itself"
shell settings theme supernova
sleep 6
# Folders in the accent colour, with a sign for what is inside. Files follows a new theme while open.
folders() { session gsettings get org.gnome.desktop.interface icon-theme | tr -d "'"; }
before=$(folders)
[[ $before == avola-folders-* && -s $home/.local/share/icons/$before/places/scalable/folder-music.svg ]] || problem "the folders are not ours: $before"
pkill -x swappy     # the window of the screenshot would cover the folders and the dock
session mkdir -p "$home/Projects"
session xdg-user-dirs-update
session nautilus --new-window "$home" >/dev/null 2>&1 &
sleep 12
echo "BOOTCHECK SCREEN folders"
sleep 15
shell settings theme midgard
sleep 8
after=$(folders)
[[ $after == avola-folders-* && $after != "$before" ]] || problem "the folders do not follow the theme: $before, $after"
echo "BOOTCHECK SCREEN folders-midgard"
sleep 15
# "Open in Terminal": Files loads add-ons, ours can be read, and the terminal starts in the folder.
[[ $(AVOLA_LANG=de python3 -B /usr/share/avola/shell/words.py 'Shut down') != 'Shut down' ]] || problem "the word book for other languages is missing"
grep -q 'nautilus-python' /proc/"$(pgrep -x nautilus | head -n1)"/maps || problem "Files does not load add-ons"
python3 -I -c 'compile(open("/usr/share/nautilus-python/extensions/avola-terminal.py").read(), "x", "exec")' \
    || problem "the add-on for Open in Terminal cannot be read"
mkdir -p "/tmp/boot check"
session bash /usr/share/avola/shell/default-terminal.sh "/tmp/boot check" >/dev/null 2>&1 &
sleep 6
found=
for p in $(pgrep -u test bash); do [[ $(readlink "/proc/$p/cwd") == "/tmp/boot check" ]] && found=$p; done
[[ -n $found ]] || problem "the terminal does not open in the chosen folder"
[[ -z $found ]] || kill -HUP "$found"
session nautilus -q
# App icons in the theme's colours, as PTLA-portal draws them: dock and search must take them at
# once, follow a new theme, and go back.
state=$home/.local/state/avola/icons.json
[[ $(shell launcher picture kitty) == image://* ]] || problem "kitty has a coloured icon before it was asked for"
session bash -c "echo '{\"mode\":\"theme\",\"scope\":\"all\"}' > '$state'"
session timeout 90 ptla --retint
sleep 3
first=$(shell launcher picture kitty)
[[ $first == file://*/Avola-Tinted-* ]] || problem "the dock does not take the coloured icons: $first"
echo "BOOTCHECK SCREEN coloured-icons"
sleep 15
shell settings theme supernova
for _ in {1..30}; do second=$(shell launcher picture kitty); [[ ${second%\?*} == "${first%\?*}" ]] || break; sleep 2; done
[[ $second == file://*/Avola-Tinted-* && ${second%\?*} != "${first%\?*}" ]] || problem "the coloured icons do not follow the theme: $first, $second"
[[ $(jq -r .base "$state") == avola-folders-* ]] || problem "coloured icons lose our folders: $(jq -r .base "$state")"
session gsettings set org.gnome.desktop.interface icon-theme "$(jq -r .base "$state")"
session bash -c "echo '{\"mode\":\"original\"}' > '$state'"
sleep 3
[[ $(shell launcher picture kitty) == image://* ]] || problem "the original icons do not come back"
# Loading a theme: from a list of our own, and one that was tampered with.
work=$(mktemp -d); mkdir "$work/testnova"
cp -r "$home"/.local/share/avola/themes/avola/{wallpapers,preview.jpg} "$work/testnova/"
sed '0,/"id": "avola"/s//"id": "testnova"/' "$home/.local/share/avola/themes/avola/theme.json" > "$work/testnova/theme.json"
tar -czf "$work/t.tar.gz" -C "$work" testnova
offer() {
    printf '{"format":"starhaven-themes-1","themes":[{"id":"testnova","name":"Testnova","version":"%s","description":"","package":"file://%s/t.tar.gz","bytes":%s,"sha256":"%s"}]}' \
        "$(jq -r .version "$work/testnova/theme.json")" "$work" "$(stat -c %s "$work/t.tar.gz")" "$1" > "$work/index.json"
}
themes() { session env AVOLA_THEME_LIST="$work/index.json" python3 -B /usr/share/avola/shell/themes.py "$@"; }
chmod -R a+rX "$work"
offer "$(printf '0%.0s' {1..64})"
themes install testnova && problem "a theme with a wrong checksum is taken"
offer "$(sha256sum "$work/t.tar.gz" | cut -d' ' -f1)"
themes install testnova >/dev/null || problem "a theme cannot be loaded"
shell settings theme testnova
sleep 3
[[ $(shell settings themeNow) == *"share/avola/themes/testnova arches"* ]] || problem "a loaded theme does not show"
shell settings theme supernova
sleep 1
themes remove testnova >/dev/null || problem "a theme cannot be removed"
for name in avola midgard; do
    own remove "$name" > /dev/null || problem "the theme $name cannot be removed"
done
[[ ! -e $home/.local/share/avola/themes/midgard ]] || problem "Midgard is still there"
rm -rf "$work"
# The light under the keys, with one that Linux pretends to have.
modprobe uleds || problem "no pretended light"
python3 -I - <<'PY' &
import struct, time
light = open("/dev/uleds", "r+b", buffering=0)
light.write(struct.pack("64si", b"test::kbd_backlight", 4))
time.sleep(150)
PY
sleep 3
light=/sys/class/leds/test::kbd_backlight/brightness
shell keylight find
sleep 4
[[ $(shell keylight level) == 0 ]] || problem "the keyboard light is not found: $(shell keylight level)"
shell keylight step 3
sleep 2
[[ $(cat "$light") == 3 ]] || problem "the slider does not change the keyboard light: $(cat "$light")"
echo 0 > "$light"       # what TUXEDO's service may do right after the login
sleep 6
[[ $(cat "$light") == 3 ]] || problem "the chosen keyboard light does not come back: $(cat "$light")"
sleep 20
echo 1 > "$light"       # what the Fn keys do
sleep 5
[[ $(shell keylight level) == 1 ]] || problem "the slider does not follow the Fn keys: $(shell keylight level)"
# Bluetooth: the service runs from the start, also without an adapter, so a stick plugged in
# later is found. It must know who answers when a new device asks.
systemctl is-active --quiet bluetooth.service || problem "the Bluetooth service does not run without an adapter"
modprobe hci_vhci || problem "no pretended Bluetooth adapter"
exec 8<>/dev/vhci
printf '\xff\x00' >&8
sleep 2
sleep 5
systemctl is-active --quiet bluetooth.service || problem "the Bluetooth service does not run"
[[ $(shell pairing ready) == true ]] || problem "nobody answers when a new Bluetooth device asks"
# The pretended adapter above never answers, so the service does not offer it to the bars.
# Then a pretended service, a stick plugged into it after 8 seconds, and a mouse, a speaker, a phone and a keyboard that want to pair.
systemctl mask --runtime --now bluetooth.service
exec 8>&-
sleep 2
python3 -I /usr/libexec/avola-vm/pretend-bluez.py > /run/bluez.log 2>&1 &
bluez=$!
sleep 4
[[ $(shell pairing adapter) == false ]] || problem "the bars show Bluetooth without an adapter"
sleep 8
[[ $(shell pairing adapter) == true ]] || problem "the bars do not find a Bluetooth stick that is plugged in later"
[[ $(shell pairing ready) == true ]] || problem "nobody answers after the Bluetooth service was restarted"
shell pairing pair AA:00:00:00:00:01
sleep 2
shell pairing pair AA:00:00:00:00:02
sleep 2
shell pairing pair AA:00:00:00:00:03
sleep 2
[[ $(shell pairing asking) == *042137* ]] || problem "the number of the phone is not shown: $(shell pairing asking)"
picture bluetooth-number
shell pairing answer true ""
sleep 1
shell pairing pair AA:00:00:00:00:04
sleep 2
shell pairing answer true 9999
sleep 2
[[ $(shell pairing failed) == AA:00:00:00:00:04 ]] || problem "a wrong Bluetooth code is not reported"
shell pairing pair AA:00:00:00:00:04
sleep 2
picture bluetooth-code
shell pairing answer true 1234
sleep 2
shell panel toggle bluetooth
sleep 2
picture bluetooth
shell panel toggle bluetooth
cat /run/bluez.log
for device in Mouse Speaker Phone Keyboard; do
    grep -qx "PAIRED Test $device" /run/bluez.log || problem "the Bluetooth $device does not pair"
    grep -qx "TRUSTED Test $device" /run/bluez.log || problem "the Bluetooth $device will not come back by itself"
done
kill "$bluez"
systemctl unmask --runtime bluetooth.service
shell settings tab system
shell system part keyboard
shell panel toggle settings
sleep 3
echo "BOOTCHECK SCREEN keylight"
sleep 15
shell panel toggle settings
# The drivers for the laptop, and what a new computer trusts.
[[ ! -e /etc/xdg/autostart/tuxedo-control-center-tray.desktop ]] || problem "TUXEDO's program starts in the tray"
systemctl is-enabled tccd rpm-ostreed-automatic.timer || problem "TUXEDO's service or the updates are off"
modinfo -F signer tuxedo_keyboard | grep 'Avola Starhaven' || problem "the TUXEDO drivers are not signed with our key"
jq -c '.transports.docker' /etc/containers/policy.json
timeout 60 skopeo inspect docker://quay.io/libpod/busybox:latest >/dev/null || problem "other images cannot be read"
[[ $(shell launcher knows org.gnome.SimpleScan) == true ]] || problem "the scanning program is missing"
# Every program in the search has its picture.
plain=$(shell launcher plain)
echo "programs without a picture: $plain"
# Every tab of the settings, and the settings as a window.
for tab in bars glow look power layout; do
    shell settings tab "$tab"
    shell panel toggle settings
    sleep 3
    echo "BOOTCHECK SCREEN tab-$tab"
    sleep 15
    shell panel toggle settings
    sleep 1
done
shell settings window
sleep 4
desk clients | grep -q 'Avola settings' || problem "the settings window does not open"
shell settings window
sleep 2
# Round corners and the shadow, lost in build 3.
desk getoption decoration:rounding | head -n 1
[[ $(desk getoption decoration:rounding -j | grep -o '"int": [0-9]*') != '"int": 0' ]] || problem "windows have no round corners"
shell settings set windowHalo true
sleep 2
desk getoption decoration:shadow:enabled -j
desk getoption decoration:shadow:enabled -j | grep -qE '"(int|bool)": (1|true)' || problem "windows have no halo"
[[ $(desk getoption decoration:rounding -j | grep -o '"int": [0-9]*') != '"int": 0' ]] || problem "the halo takes the round corners away"
shell settings set windowHalo false
# Two pointer shapes must look different on the screen, over the desktop: programs
# such as Swappy draw their own pointer. The first shape again has to look like before.
pkill -x swappy
pkill -x kitty
sleep 3
pointer() {
    shell settings set pointerShape "\"$1\""
    sleep 6
    # The pointer has not moved since the login: it is in the middle of the screen.
    session grim -c -g '638,398 26x26' - | sha256sum
}
first=$(pointer classic)
second=$(pointer wing)
third=$(pointer classic)
echo "pointer pictures: $first $second $third"
[[ $first == "$third" ]] || problem "the pointer test is not reliable"
[[ $first != "$second" ]] || problem "the pointer shape does not change"
# Avola's own programs. PLUG has to recognise the terminal once it is on.
session bash /usr/share/avola/shell/run-app.sh kitty kitty &
sleep 8
desk clients | grep -q 'class: kitty' || problem "the terminal does not open in its own unit"
shell settings place plug p1
shell panel toggle plug
sleep 3
echo "BOOTCHECK SCREEN plug"
sleep 15
systemctl start app-plug.service || problem "PLUG's engine does not start"
sleep 3
session systemd-run --user --scope --quiet --slice=app.slice \
    --unit=app-kitty-curl.scope -- curl -s -m 10 -o /dev/null https://fedoraproject.org || echo "curl was held back"
sleep 5
plug=$(app-plug status --json)    # as administrator: this script is not the person at the screen
echo "$plug" | head -c 3000
echo
grep -q '"id": *"kitty"' <<<"$plug" || problem "PLUG does not recognise the terminal"
echo "BOOTCHECK SCREEN plug-app"
sleep 15
shell panel toggle plug
systemctl stop app-plug.service
look_at() {    # picture, title or class, command
    local name=$1 match=$2
    shift 2
    session "$@" >/dev/null 2>&1 &
    sleep 10
    desk clients | grep -qi "$match" || problem "$name does not open"
    echo "BOOTCHECK SCREEN $name"
    sleep 15
}
look_at plug-window plug app-plug window
pkill -f app-plug/window
look_at slide 'switcher' bootc-image-switcher
pkill -f bootc-image-switcher
look_at ptla ptla ptla
pkill -x ptla
# Title bars on and off.
session kitty >/dev/null 2>&1 &
sleep 5
shell settings set titleBars true
sleep 6
desk plugin list | grep -qi hyprbars || problem "the title bars do not load"
echo "BOOTCHECK SCREEN bars"
sleep 15
errors=$(desk configerrors)
[[ -z ${errors//[[:space:]]/} ]] || problem "the title bars bring errors: $errors"
shell settings set titleBars false
sleep 4
desk plugin list | grep -qi hyprbars && problem "the title bars do not go away"
pgrep -x Hyprland >/dev/null || problem "Hyprland stopped with the title bars"
# After the login: our dark colour, not Hyprland's own picture. And our boot menu.
desk getoption misc:disable_hyprland_logo | grep -qE '(int: 1|true)' || problem "Hyprland's own picture shows after the login"
/usr/libexec/avola-boot-menu | grep -q 'up to date' || problem "our boot menu is not in /boot"
# Screen sharing, dictation, containers, virtual machines, Flathub.
session gdbus introspect --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop \
    | grep -q 'org.freedesktop.portal.ScreenCast' || problem "programs cannot share the screen"
session voxtype --version || problem "dictation does not start"
[[ $(session voxtype config get output.mode) == paste ]] || problem "dictation types instead of pasting"
docker version >/dev/null || problem "Docker does not answer"
virsh -c qemu:///system list >/dev/null || problem "virtual machines do not answer"
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
while read -r app; do
    flatpak remote-info --system flathub "$app" >/dev/null || problem "$app is not on Flathub"
done < /usr/share/avola/flatpaks.txt
# Many choices right after each other: not one may get lost.
for n in {1..15}; do
    shell settings set haloReach $((20 + n))
    shell settings set nightWarmth $((30 + n))
    shell settings set nightFrom $((1200 + n))
    sleep "0.0$((n % 10))"
    shell settings set kbDelay $((500 + n))
    sleep 0.4
    kept=$(jq -c '[.haloReach, .nightWarmth, .nightFrom, .kbDelay]' "$home/.config/avola/shell.json")
    [[ $kept == "[$((20 + n)),$((30 + n)),$((1200 + n)),$((500 + n))]" ]] || problem "a choice got lost in round $n: $kept"
done
shell settings set haloReach 35; shell settings set nightWarmth 40; shell settings set nightFrom 1260; shell settings set kbDelay 600
# Applets move into the side panels and the dock.
shell settings place meters p1
shell settings place clock p3
shell settings place weather dock
shell settings set haloTogether false
shell settings set windowHalo true
shell settings set tiling true
sleep 5
layers=$(desk layers)
grep -q 'avola-side-left' <<<"$layers" || problem "there is no left side panel"
grep -q 'avola-side-right' <<<"$layers" || problem "there is no right side panel"
echo "BOOTCHECK SCREEN panels"
sleep 20
# Tiling off: every window floats, and new ones too.
shell settings set tiling false
sleep 3
session kitty >/dev/null 2>&1 &
sleep 8
tiled=$(desk clients -j | grep -c '"floating": false')
[[ $tiled == 0 ]] || problem "with tiling off $tiled windows are still tiled"
echo "BOOTCHECK SCREEN floating"
sleep 20
shell settings set tiling true
sleep 3
desk clients -j | grep -q '"floating": false' || problem "tiling does not come back"
# A tiled window beside fixed bars: the gaps, and the applet in the dock.
pkill -x swappy
shell settings hide dock always
sleep 5
echo "BOOTCHECK SCREEN tiled"
sleep 20
shell settings hide dock covered
# A pointer resting on an icon must not make the hiding dock flicker.
point() { desk dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })"; }
point 650 798
sleep 2
point 650 771
sleep 1
before=$(shell settings hides)
sleep 4
[[ $(shell settings hides) == "$before" ]] || problem "the dock hides while the pointer is on it"
echo "BOOTCHECK SCREEN dock"
sleep 20
point 400 300
# A shadow instead of the halo, for bars and windows.
shell settings set haloTogether true
for value in -60 60; do
    shell settings halo "$value"
    sleep 3
    if [[ $value == -60 ]]; then echo "BOOTCHECK SCREEN shadow"; else echo "BOOTCHECK SCREEN halo"; fi
    sleep 20
done
shell settings set haloTogether false
# The other arrangement: everything in one panel at the bottom, and back again.
shell settings set arrangement '"bottom"'
sleep 6
echo "BOOTCHECK SCREEN bottom"
sleep 20
shell panel toggle settings
sleep 4
echo "BOOTCHECK SCREEN bottom-settings"
sleep 20
shell panel toggle settings
shell settings set arrangement '"top"'
sleep 5
[[ $(desk layers | grep -c 'avola-dock') == 1 ]] || problem "the dock does not come back"
# The screensaver at home.
shell settings rest saver
sleep 4
desk layers | grep -q 'avola-saver' || problem "the screensaver does not show"
echo "BOOTCHECK SCREEN saver"
sleep 20
shell settings rest ""
sleep 2
# A second screen gets its own bar.
shell settings set screens '"all"'
desk output create headless
sleep 8
bars=$(desk layers | grep -c 'avola-topbar')
[[ $bars == 2 ]] || problem "a second screen has no top bar ($bars found)"
extra=$(desk monitors -j | grep -o 'HEADLESS-[0-9]*' | head -n 1)
desk output remove "$extra"
sleep 5
pgrep -x quickshell >/dev/null || problem "the shell stops when a screen is removed"
shell settings set screens '"main"'
# Caffeine, with the speakers switch.
session avola-speakers-awake on
session avola-caffeine on
sleep 3
[[ $(session avola-caffeine status) == on ]] || problem "Caffeine does not start"
session systemctl --user is-active avola-speakers-awake.service || problem "Speakers awake does not start with Caffeine"
session avola-caffeine off
sleep 3
session systemctl --user is-active --quiet avola-speakers-awake.service && problem "Speakers awake stays on without Caffeine"
# The clipboard is remembered.
session wl-copy "starhaven clipboard"
sleep 3
session cliphist list | grep -q 'starhaven clipboard' || problem "the clipboard history stays empty"
# A copied link reaches JDownloader's port (a small stand-in listens there).
cat > /run/jd.py <<'JD'
import http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        open("/run/jd.txt", "ab").write(self.path.encode() + b" " + self.rfile.read(int(self.headers["Content-Length"])) + b"\n")
        self.send_response(200); self.end_headers()
http.server.HTTPServer(("127.0.0.1", 9666), H).serve_forever()
JD
python3 -I /run/jd.py & jd=$!
sleep 1
session wl-copy "see https://example.org/file.zip, thanks"
sleep 3
kill "$jd"
grep -q '^/flash/add urls=https%3A%2F%2Fexample.org%2Ffile.zip&' /run/jd.txt || problem "a copied link does not reach JDownloader"
# The programs got Supernova's colours and pointer.
home=$(getent passwd test | cut -d: -f6)
grep -q '^background' "$home/.config/avola/kitty.conf" || problem "the terminal got no colours"
ls -d "$home"/.local/share/icons/avola-cursor-* || problem "there is no Supernova pointer"
# Firefox and other programs of the older GTK get the colours part by part.
grep -q '^headerbar.*@headerbar_bg_color' "$home/.config/gtk-3.0/gtk.css" || problem "older GTK programs do not get our colours"
# Only a note: without this switch Firefox goes back to its own greys, and nothing breaks.
grep -qa 'widget.gtk.libadwaita-colors.enabled' /usr/lib64/firefox/libxul.so || echo "NOTE: Firefox no longer knows the switch in avola.js"
# X11 programs, such as Claude Desktop, are told about the same pointer.
session env DISPLAY=:0 timeout 10 xrdb -query | grep -q "^Xcursor.theme:.*$(session gsettings get org.gnome.desktop.interface cursor-theme | tr -d "'")" \
    || problem "X11 programs do not get our pointer"
# Light, another background and another picture.
shell settings set mode '"light"'
shell settings set surface '"glacier"'
shell settings set accent '"ice"'
shell settings set wallpaper '"eclipse"'
sleep 6
dark=$(session gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop \
    --method org.freedesktop.portal.Settings.ReadOne org.freedesktop.appearance color-scheme 2>&1)
[[ $dark == *"uint32 2"* ]] || problem "programs are not told that the desktop is light: $dark"
pkill -x kitty
pkill -f nautilus
sleep 2
echo "BOOTCHECK SCREEN light"
sleep 20
shell panel toggle settings
sleep 3
echo "BOOTCHECK SCREEN light-settings"
sleep 15
shell panel toggle settings
shell settings set mode '"dark"'
shell settings set surface '"black"'
shell settings set accent '"red"'
shell settings set wallpaper '"shockwave"'
sleep 4
# The Screens menu, and a size that is taken back and one that is kept.
width() { desk monitors -j | grep -m1 -o '"width": [0-9]*' | grep -o '[0-9]*'; }
before=$(width)
shell panel toggle screens
sleep 4
desk monitors -j | grep 'availableModes'
echo "BOOTCHECK SCREEN screens"
sleep 20
shell panel toggle screens
shell settings screen 1280 720
sleep 4
[[ $(width) == 1280 ]] || problem "the screen size does not change (width $(width))"
echo "BOOTCHECK SCREEN keep"
sleep 25
[[ $(width) == "$before" ]] || problem "an unanswered size change is not undone (width $(width))"
shell settings screen 1280 720
sleep 3
shell settings screenAnswer true
sleep 18
[[ $(width) == 1280 ]] || problem "a kept screen size does not stay (width $(width))"
shell settings screen "$before" 800
sleep 3
shell settings screenAnswer true
sleep 3
# The keyboard chosen in the installer counts for the login screen and for the desktop.
shell settings set kbLayout ""
shell settings set kbSecond ""
keyboard=/etc/X11/xorg.conf.d/00-keyboard.conf
cp "$keyboard" /tmp/keyboard.before
cp /etc/sddm/avola-weston.ini /tmp/weston.before
sed -i 's/"XkbLayout" "[^"]*"/"XkbLayout" "fr"/' "$keyboard"
/usr/libexec/avola-login-screen --wait
grep -qx 'keymap_layout=fr' /etc/sddm/avola-weston.ini || problem "the login screen does not follow the keyboard of the installer"
desk reload
sleep 2
desk getoption input:kb_layout | grep -qw fr || problem "the desktop does not follow the keyboard of the installer"
cat /tmp/keyboard.before > "$keyboard"
cat /tmp/weston.before > /etc/sddm/avola-weston.ini
desk reload
sleep 2
desk getoption input:kb_layout | grep -qw de || problem "the German keyboard does not come back"
# The language of one person, and of the whole computer.
mkdir -p /run/entries
printf 'title Avola\noptions root=x vconsole.keymap=de\nlinux /x\n' > /run/entries/a.conf
AVOLA_ENTRIES=/run/entries /usr/libexec/avola-start-words pt_BR && AVOLA_ENTRIES=/run/entries /usr/libexec/avola-start-words de_AT
[[ $(grep '^options' /run/entries/a.conf) == 'options root=x vconsole.keymap=de avola.words=de' ]] || problem "the boot entry does not get the language of the disk password"
# Thunderbolt: its service answers, also without such a port.
timeout 20 boltctl domains >/dev/null || problem "the Thunderbolt service does not start"
# The language page opens; its choice is a file that the next login reads.
shell settings tab system
shell system part language
shell panel toggle settings
sleep 3
[[ $(shell panel opened) == *language ]] || problem "the language page does not open: $(shell panel opened)"
picture language-page
shell panel toggle settings
# Touchpad gestures: Hyprland takes them all, also after a change, and three fingers up open the app finder.
[[ $(shell gestures answer) == ok ]] || problem "Hyprland does not take the gestures: $(shell gestures answer)"
shell gestures choose 4 side ws
sleep 2
[[ $(shell gestures answer) == ok ]] || problem "a gesture cannot be changed: $(shell gestures answer)"
shell settings set gestures '{}'
sleep 2
python3 -I /usr/libexec/avola-vm/pretend-touchpad.py &
sleep 7
desk layers | grep -q 'avola-popup' || problem "three fingers up do not open the app finder"
picture gesture
shell panel toggle launcher
shell settings tab system
shell system part gestures
shell panel toggle settings
sleep 2
picture gestures-page
shell panel toggle settings
shell settings set workspaces 10
sleep 2
picture workspaces
shell settings set workspaces 4
# A second screen, which Hyprland pretends to have: it goes to the left, keeps its side with
# another scaling, and is there again after a reload.
desk output create headless bootcheck
sleep 4
shell screens look
sleep 2
place() { desk monitors -j | python3 -I -c 'import json, sys
m = {s["name"]: s for s in json.load(sys.stdin)}["bootcheck"]
print("left" if abs(m["x"] + m["width"] / m["scale"]) < 2 else "elsewhere", m["scale"])'; }
shell screens drag bootcheck -3000 0
sleep 3
shell settings screenAnswer true
sleep 2
[[ $(place) == left* ]] || problem "the second screen does not go to the left: $(shell screens where)"
shell screens scale bootcheck 1.25
sleep 3
shell settings screenAnswer true
sleep 2
desk reload
sleep 6
[[ $(place) == "left 1.25" ]] || problem "the second screen does not keep its place: $(shell screens where)"
shell panel toggle screens
sleep 3
picture arrange
shell panel toggle screens
# Each screen with its own workspaces: the second one counts from 11, and back again.
shell workspaces own true
sleep 4
[[ $(shell workspaces answer) == ok ]] || problem "Hyprland does not take the workspaces: $(shell workspaces answer)"
desk monitors -j | python3 -I -c 'import json, sys
sys.exit(not all((s["activeWorkspace"]["id"] > 10) == (s["name"] == "bootcheck") for s in json.load(sys.stdin)))' \
    || problem "the screens do not have their own workspaces: $(shell workspaces shown)"
shell workspaces own false
sleep 4
desk monitors -j | python3 -I -c 'import json, sys
sys.exit(any(s["activeWorkspace"]["id"] > 10 for s in json.load(sys.stdin)))' \
    || problem "the screens do not share the workspaces again: $(shell workspaces shown)"
desk output remove bootcheck
sleep 4
# The password window for administrator rights.
desk dispatch "hl.dsp.exec_cmd('pkexec true')"
sleep 5
desk layers | grep -q 'avola-password' || problem "there is no password window"
echo "BOOTCHECK SCREEN password"
sleep 20
pkill -x pkexec
sleep 2
# USB devices stay with this computer.
[[ $(session gsettings --schemadir /usr/share/glib-2.0/schemas list-schemas | grep -c virt-manager) == 0 ]] \
    && { grep -q 'auto-redirect=false' /etc/dconf/db/local.d/00-avola || problem "the USB rule for virtual machines is missing"; }
# Caffeine on: after one minute without input the screen rests by itself, also with
# Firefox and a terminal open. A key wakes it.
session firefox about:blank >/dev/null 2>&1 &
sleep 15
shell settings set caffeineAfter 1
session avola-caffeine on
powered() { desk monitors -j | grep -m1 -o '"dpmsStatus": [a-z]*'; }
for how in saver off; do
    shell settings set caffeineScreen "\"$how\""
    session wtype -k Shift_L
    # A window that opens late counts as activity and starts the minute again.
    for (( waited = 0; waited < 170; waited += 5 )); do
        sleep 5
        [[ -n $(shell settings resting) ]] && break
    done
    sleep 5
    echo "rest $how: $(shell settings resting) after $waited s, $(powered)"
    [[ $(shell settings resting) == "$how" ]] || problem "the screen does not rest by itself ($how)"
    if [[ $how == off ]]; then
        [[ $(powered) == *false ]] || problem "the screen is not switched off"
    fi
    session wtype -k Shift_L
    sleep 4
    [[ -z $(shell settings resting) ]] || problem "a key does not wake the screen ($how)"
    [[ $(powered) == *true ]] || problem "the screen stays off after a key"
done
# The minutes are changed while they count, and a video plays: no rest. After its end: rest.
session python3 -I /usr/libexec/avola-vm/hold-screen.py 80 &
sleep 2
shell settings set caffeineAfter 2
sleep 1
shell settings set caffeineAfter 1
sleep 74
[[ -z $(shell settings resting) ]] || problem "the screen rests although a video plays"
for (( waited = 0; waited < 110; waited += 5 )); do
    sleep 5
    [[ -n $(shell settings resting) ]] && break
done
echo "rest after a video: $(shell settings resting) after $waited s"
[[ $(shell settings resting) == off ]] || problem "the screen does not rest after a video has ended"
session wtype -k Shift_L
sleep 4
pkill firefox
session avola-caffeine off
shell settings set caffeineScreen '"on"'
sleep 3
# Minimizing.
session kitty >/dev/null 2>&1 &
sleep 8
desk dispatch "hl.dsp.window.move({ workspace = 'special:minimized', follow = false })"
sleep 3
desk clients -j | grep -q 'special:minimized' || problem "a window cannot be minimized"
# The "-" button inside a program, in the new way (Wayland) and in the old one (X11).
[[ $(session gsettings get org.gnome.desktop.wm.preferences button-layout) == *minimize,maximize,close* ]] \
    || problem "programs do not show all three window buttons"
where() { desk clients -j | jq -r --arg t "$1" '.[] | select(.title == $t) | .workspace.name'; }
desk reload
sleep 3
for way in wayland x11; do
    session env GDK_BACKEND=$way DISPLAY=:0 python3 -I /usr/libexec/avola-vm/minimize.py "mini$way" >/dev/null 2>&1 &
    sleep 7
    [[ $(where "mini$way") == special:minimized ]] || problem "the minimize button of a program does nothing ($way): '$(where "mini$way")'"
done
pkill -f avola-vm/minimize.py
sleep 2
# The right-click menu of the dock.
desk dispatch "hl.dsp.focus({ workspace = '1' })"
session kitty --title menucheck >/dev/null 2>&1 &
sleep 6
lines=$(shell dock menu kitty "")
echo "dock menu: $lines"
[[ $lines == *"New window"*"Maximize"*"Float"*"Minimize"*"Close"*"Force quit"* ]] || problem "the right-click menu of the dock is not complete: $lines"
kitties() { desk clients -j | jq '[.[] | select(.class == "kitty")] | length'; }
before=$(kitties)
shell dock menu kitty "New window"
sleep 6
(( $(kitties) == before + 1 )) || problem "the dock menu opens no new window"
shell dock menu kitty "Close all" >/dev/null
sleep 4
shell dock menu kitty "Close" >/dev/null
sleep 4
(( $(kitties) == 0 )) || problem "the dock menu does not close the windows"
session kitty --title menucheck >/dev/null 2>&1 &
sleep 6
# Super+W closes, Super+Q minimizes; no key is given out twice.
desk binds -j | jq -r '.[] | select(.mouse | not) | "\(.modmask) \(.submap) \(.key) \(.keycode)"' | sort | uniq -d > /tmp/twice
[[ ! -s /tmp/twice ]] || problem "keys with two meanings: $(tr '\n' ',' < /tmp/twice)"
desk binds -j | jq -e 'any(.[]; .modmask == 64 and (.key | ascii_downcase) == "q")' >/dev/null || problem "Super+Q is not set"
# The clock's card: three world clocks in two styles, the pin, the reminder.
shell settings city 'Sydney|Australia|-33.87|151.21|Australia/Sydney'
session avola-remind 45 'Boot check: 100 % $HOME' || problem "a reminder cannot be set"
shell panel toggle calendar
sleep 5
picture clock-orbit
shell settings set worldView 2
shell settings set worldStyle '"glow"'
sleep 2
picture clock-map
shell settings set worldView 3
sleep 2
picture clock-watches
shell settings set worldView 1
session avola-remind list
reminder=$(session avola-remind list | cut -f 1)
session avola-remind list | grep -qF 'Boot check: 100 % $HOME' || problem "the reminder's text is not kept"
session systemctl --user start "avola-remind-$reminder.service"
sleep 3
desk layers | grep -q 'avola-notifications' || problem "the reminder does not show"
[[ -z $(session avola-remind list) ]] || problem "a reminder that came stays in the list"
picture reminder
shell panel toggle calendar
sleep 1
# A pinned card stays when another one opens and closes.
shell panel pin calendar true
shell panel toggle sound
sleep 3
shell panel toggle sound
sleep 2
[[ $(shell panel pinned calendar) == true ]] || problem "the clock's card does not stay pinned"
desk layers | grep -q 'avola-popup' || problem "the pinned clock's card is gone"
# Without the pin it is an ordinary card again: still open, closed by the next click.
shell panel pin calendar false
sleep 2
[[ $(shell panel pinned calendar) == false ]] || problem "the pin does not come off"
shell panel toggle calendar
sleep 2
desk layers | grep -q 'avola-popup' && problem "the clock's card does not close after the pin"
# PULSE: the graphs, the details inside, the pin.
session python3 -B /usr/share/avola/shell/pulse.py < <(echo open; sleep 4) | tail -n 1 | head -c 1500
echo
shell settings place meters p3
shell panel toggle pulse
sleep 40
desk layers | grep -q 'avola-popup' || problem "PULSE does not open"
picture pulse
shell settings set pulseDetail '"cpu"'
sleep 2
picture pulse-cpu
shell settings set pulseDetail '"net"'
sleep 2
picture pulse-net
shell settings set pulseDetail '""'
shell panel toggle pulse
shell panel pin pulse true
sleep 3
desk layers | grep -q 'avola-popup' || problem "PULSE does not stay pinned"
shell panel pin pulse false
shell panel toggle pulse
# Backgrounds: Bing's picture of the day, one own picture, a slideshow by name and shuffled.
shell settings set wallpaper '"bing"'
for (( waited = 0; waited < 60; waited += 5 )); do
    sleep 5
    [[ $(shell settings picture) == */Bing/* ]] && break
done
echo "Bing: $(shell settings picture)"
[[ $(shell settings picture) == */Bing/* ]] || problem "Bing's picture of the day does not come"
sleep 5
picture bing
own=$(getent passwd test | cut -d: -f6)/slides
session mkdir -p "$own"
for name in 1-shockwave 2-eclipse 3-pulsar; do
    file=$(find /usr/share/avola/themes/supernova/wallpapers -path "*supernova-${name#*-}*images_dark*" -name '*.jpg' | head -n 1)
    session cp "$file" "$own/$name #1.jpg" || problem "there is no picture for $name"
done
shell settings set wallpaperFolder "\"$own\""
shell settings set ownShow '"slides"'
shell settings set slideOrder '"name"'
shell settings set wallpaper '"own"'
sleep 4
first=$(shell settings picture)
shell settings nextPicture
second=$(shell settings picture)
shell settings nextPicture
shell settings nextPicture
echo "slideshow: $first, then $second"
[[ $first == *1-shockwave* && $second == *2-eclipse* ]] || problem "the slideshow does not follow the names"
[[ $(shell settings picture) == "$first" ]] || problem "the slideshow does not start again"
shell settings set slideOrder '"shuffle"'
shell settings set slideMinutes 1
before=$(shell settings picture)
sleep 66
[[ $(shell settings picture) != "$before" ]] || problem "the slideshow does not change by itself"
shell settings tab look
shell panel toggle settings
sleep 3
picture slideshow
shell panel toggle settings
shell settings set wallpaper '"shockwave"'
}
programs_part() {
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || problem "Flathub cannot be added"
# --- The Avola menu and the page "System" ---
pkill -x kitty
shell panel toggle menu
sleep 3
desk layers | grep -q 'avola-popup' || problem "the Avola menu does not open"
picture menu
shell menu type "zone"
sleep 1
[[ $(shell menu first) == "Date and time" ]] || problem "the menu does not find the time zone: $(shell menu first)"
picture menu-found
shell menu enter
sleep 3
[[ $(shell menu opened) == "settings system time" ]] || problem "the menu does not lead to the time zone: $(shell menu opened)"
# The way back, with Esc and with the arrow keys.
session wtype -k Escape
sleep 2
[[ $(shell menu where) == *"|Date and time" ]] || problem "Esc does not lead back to the menu: $(shell menu where)"
session wtype -k Escape
sleep 1
session wtype -k Down -k Down -k Right
sleep 1
[[ $(shell menu where) == "Settings|Date and time" ]] || problem "the right arrow does not go into the menu: $(shell menu where)"
session wtype -k Left
sleep 1
[[ $(shell menu where) == "|Settings" ]] || problem "the left arrow does not lead out: $(shell menu where)"
session wtype -k Right -k Return
sleep 2
for page in time users keyboard pointer programs night start about; do
    shell system part "$page"
    sleep 4
    picture "system-$page"
done
shell panel toggle settings
# Every word of the plan finds something.
shell panel toggle menu
for word in user wifi update browser touchpad night printer screenshot install shut bluetooth; do
    shell menu type "$word"
    sleep 1
    found=$(shell menu first)
    echo "menu: $word finds $found"
    [[ -n $found && $found != Apps ]] || problem "the menu finds nothing for $word"
done
shell panel toggle menu
# Completely square, then round again.
shell settings set roundness 0
sleep 2
shell panel toggle menu
sleep 3
picture menu-square
shell panel toggle menu
shell system part users
shell panel toggle settings
sleep 4
picture system-square
shell panel toggle settings
shell settings set roundness 100
# A click on the logo, with the bar at the top and with the panel at the bottom.
shell menu logo
sleep 3
picture menu-logo
shell panel toggle menu
shell settings set arrangement '"bottom"'
sleep 5
shell menu logo
sleep 3
picture menu-logo-bottom
shell panel toggle menu
shell settings set arrangement '"top"'
sleep 4
# The time zone, with the password window.
shell system zone Asia/Tokyo
sleep 5
desk layers | grep -q 'avola-password' || problem "the time zone does not ask for the password"
# Longer than the 25 seconds after which timedatectl itself gives up.
picture ask-zone 35
echo "BOOTCHECK TYPE zone"
sleep 15
echo "time zone: $(shell system said), $(readlink /etc/localtime), $(shell system time), $(TZ=Asia/Tokyo date +%H:%M)"
[[ $(readlink /etc/localtime) == *Asia/Tokyo ]] || problem "the time zone does not change"
[[ $(shell system time) == "$(TZ=Asia/Tokyo date +%H:%M)" ]] || [[ $(shell system time) == "$(TZ=Asia/Tokyo date +%H:%M)" ]] \
    || problem "the shell keeps the old time zone"
timedatectl set-timezone Europe/Vienna
# A second person: made with the password window, and the password works.
shell system newUser anna false
sleep 5
desk layers | grep -q 'avola-password' || problem "a new user does not ask for the password"
picture ask-user 20
echo "BOOTCHECK TYPE user"
sleep 20
echo "new user: $(shell system said), $(id anna 2>&1)"
[[ $(shell system said) == ok ]] || problem "a new user cannot be made: $(shell system said)"
[[ $(runuser -u test -- su anna -c 'id -un' <<<"starhaven-anna" 2>/dev/null) == anna ]] || problem "the new user's password does not work"
id -nG anna | grep -qw wheel && problem "a normal user became an administrator"
# The rules of the helper.
helper=/usr/libexec/avola-admin
"$helper" add ben "Ben Test" admin <<<"starhaven-ben" || problem "an administrator cannot be made"
id -nG ben | grep -qw wheel || problem "the new administrator has no rights"
"$helper" host avola-test && [[ $(hostnamectl hostname) == avola-test ]] || problem "the computer's name does not change"
"$helper" host starhaven
"$helper" internet-time off && [[ $(timedatectl show -P NTP) == no ]] || problem "the internet time cannot be switched off"
right=$(date +%s) since=$SECONDS later=$(date -d '+2 hours' '+%F %H')
"$helper" clock "$later:30:00" && [[ $(date '+%F %H') == "$later" ]] || problem "the time cannot be set"
date -s "@$(( right + SECONDS - since ))" >/dev/null
hwclock --systohc 2>/dev/null
"$helper" internet-time on || problem "the internet time cannot be switched on"
"$helper" zone Mars/Base && problem "a time zone that does not exist is accepted"
"$helper" remove ben delete || problem "a user cannot be removed"
id ben >/dev/null 2>&1 && problem "the removed user is still there"
[[ ! -e /var/home/ben ]] || problem "the removed user's files are still there"
"$helper" remove test keep && problem "the last administrator can be removed"
"$helper" add root2 "x" normal <<<"short" && problem "a short password is accepted"
"$helper" add "Bad Name" "x" normal <<<"starhaven-bad" && problem "a bad login name is accepted"
# Your own password, with the old one.
printf 'test\nWarp-Lantern-2027\nWarp-Lantern-2027\n' | session env LC_ALL=C passwd || problem "your own password cannot be changed"
[[ $(runuser -u anna -- su test -c 'id -un' <<<"Warp-Lantern-2027" 2>/dev/null) == test ]] || problem "your own new password does not work"
echo test:test | chpasswd
# Keyboard, mouse and touchpad.
option() { desk getoption "$1" | head -n 1; }
shell settings set kbSecond '"us"'
shell settings set mouseSpeed 75
shell settings set touchTap false
sleep 3
for name in input:kb_layout input:kb_options input:sensitivity input:touchpad:tap-to-click input:touchpad:natural_scroll; do
    echo "$name: $(option "$name")"
done
[[ $(option input:kb_layout) == *de,us* ]] || problem "the second keyboard layout is not used"
[[ $(option input:sensitivity) == *0.5* ]] || problem "the mouse speed does not change"
[[ $(option input:touchpad:tap-to-click) =~ (false|:\ 0) ]] || problem "tap to click cannot be switched off"
shell settings set kbSecond '""'
shell settings set kbLayout '"de"'
shell settings set mouseSpeed 50
shell settings set touchTap true
sleep 3
[[ $(option input:kb_layout) != *us* ]] || problem "the second keyboard layout does not go away"
"$helper" keyboard at || problem "the login screen's keyboard cannot be changed"
grep -x 'keymap_layout=at' /etc/sddm/avola-weston.ini || problem "the login screen keeps its keyboard"
"$helper" keyboard de
"$helper" keyboard nonsense && problem "a keyboard that does not exist is accepted"
# Night light.
echo "sunrise and sunset: $(shell system night)"
shell settings set night '"always"'
shell settings set nightWarmth 80
sleep 4
option decoration:screen_shader
[[ $(option decoration:screen_shader) == *avola-night-80* ]] || problem "the night light does not start"
picture night
shell settings set night '"off"'
sleep 3
[[ $(option decoration:screen_shader) != *avola-night* ]] || problem "the night light does not stop"
# Default programs, programs at login, the terminal, a colour.
info() { session env HOME="$home" XDG_CURRENT_DESKTOP=Hyprland python3 -B /usr/share/avola/shell/system.py "$@"; }
info programs
info program Text firefox.desktop >/dev/null 2>&1
info program Terminal kitty.desktop | grep -q '"now": "kitty.desktop"' || problem "the terminal cannot be chosen"
browser=$(info programs | python3 -I -c 'import json,sys; print(next(k["now"] for k in json.load(sys.stdin) if k["kind"] == "Browser"))')
info program Browser "$browser" >/dev/null || problem "the browser cannot be chosen"
grep -q "$browser" "$home/.config/mimeapps.list" || problem "the chosen browser is not kept"
info start-add kitty | grep -q '"on": true' || problem "a program cannot be added to the login"
info start-set kitty.desktop off | grep -q '"on": false' || problem "a program at login cannot be switched off"
[[ $(info start-remove kitty.desktop) != *kitty* ]] || problem "a program at login cannot be removed"
info about
session env HOME="$home" bash /usr/share/avola/shell/default-terminal.sh >/dev/null 2>&1 &
sleep 8
desk clients | grep -q 'class: kitty' || problem "Super+Return would open no terminal"
session avola-color "100,100 1x1" || problem "the colour picker fails"
session wl-paste | grep -qE '^#[0-9a-f]{6}$' || problem "the colour picker copies no colour"
errors=$(desk configerrors)
[[ -z ${errors//[[:space:]]/} ]] || problem "the System page brings errors: $errors"
pkill -x kitty
# Both Claudes through PTLA-portal, as a person would: installed, found, opened.
home=$(getent passwd test | cut -d: -f6)
person() { session env HOME="$home" PATH="$home/.local/bin:/usr/bin" "$@"; }
person timeout 600 /usr/libexec/ptla/backend install claude-code || problem "PTLA-portal cannot install Claude Code"
person timeout 60 claude --version || problem "Claude Code does not start"
sleep 2
[[ $(shell launcher knows avola-claude) == true ]] || problem "the search does not find Claude Code"
person bash /usr/share/avola/shell/claude-terminal.sh >/dev/null 2>&1 &
sleep 15
desk clients | grep -q 'class: avola-claude' || problem "Claude Code does not open in a terminal"
echo "BOOTCHECK SCREEN code"
sleep 20
pkill -x claude
# Every other way PTLA-portal installs, with real apps. All home installs, because each has a recipe of its own.
portal() {      # <app> [seconds]
    local out
    out=$(person timeout "${2:-600}" /usr/libexec/ptla/backend install "$1" 2>&1)
    if grep -qE "@@app $1 done" <<<"$out"; then
        echo "PTLA $1: installed"
    elif grep -qE 'GitHub (could not be reached|didn.t answer)|rate limit' <<<"$out"; then
        # GitHub limits how often shared machines such as this one may ask: not our fault.
        echo "PTLA $1: NOT TESTED, GitHub refused to answer"
    else
        problem "PTLA-portal cannot install $1: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
    fi
}
install -d -o test -g test /home/linuxbrew
# A person at the screen may install from Flathub; this script is not at the screen.
timeout 900 flatpak install --system -y --noninteractive flathub it.mijorus.gearlever >/dev/null || problem "Gear Lever cannot be installed"
person timeout 900 avola-brew setup | tail -n 3
for app in claude-desktop visual-studio-code sublime-text chatgpt proton-pass proton-mail proton-authenticator \
    perplexity solidcraft gum tmux borgbackup; do
    portal "$app"
done
sleep 3
# Whatever put an entry into the home folder: the search has to know it.
entries=$(find "$home/.local/share/applications" -name '*.desktop' -printf '%f\n' | sed 's/\.desktop$//' | sort)
echo "--- entries: $(tr '\n' ' ' <<<"$entries")"
for id in $entries; do
    [[ $(shell launcher knows "$id") == true ]] || problem "the search does not find $id"
done
[[ $(shell launcher plain) != *gearlever* ]] || problem "a Flatpak installed later has no picture in the search"
for id in ptla-web-perplexity ptla-tool-gum ptla-tool-tmux ptla-tool-borgbackup; do
    grep -qx "$id" <<<"$entries" || problem "$id has no entry for the search"
done
person bash /usr/share/avola/shell/tool-terminal.sh ptla-tool-borgbackup /home/linuxbrew/.linuxbrew/bin/borg help >/dev/null 2>&1 &
sleep 8
desk clients | grep -q 'class: ptla-tool-borgbackup' || problem "a command-line tool does not open in a terminal"
echo "BOOTCHECK SCREEN tool"
sleep 20
desk dispatch "hl.dsp.window.close()"
# Each home app has to open a window of its own.
# (A window that closes late must not hide a new one, so the windows are compared one by one.)
# The question for a keyring password is not a window of the app. Only this test sees it:
# without a typed password at the login the keyring stays closed.
windows() { desk clients -j | jq -r '.[] | select(.class | test("^gcr-prompter$") | not) | .address' | sort; }
new_window() { [[ -n $(comm -13 <(echo "$before") <(windows)) ]]; }
for app in claude-desktop vscode sublime-text chatgpt proton-pass proton-mail proton-authenticator; do
    entry="$home/.local/share/applications/avola-$app.desktop"
    [[ -f $entry ]] || continue
    if [[ -n $(find "$home/.local/share/avola/apps/$app" -name chrome_100_percent.pak -print -quit) ]]; then
        grep -q '^Exec=.*gnome-libsecret' "$entry" || problem "$app does not use the password store"
    fi
    before=$(windows)
    shell launcher start "avola-$app"
    for (( waited = 0; waited < 60; waited += 5 )); do
        sleep 5
        new_window && break
        pkill -f gcr-prompter
    done
    if new_window; then
        new=$(comm -13 <(echo "$before") <(windows) | head -n 1)
        class=$(desk clients -j | jq -r --arg a "$new" '.[] | select(.address == $a) | .class')
        echo "PTLA $app: opens within $((waited + 5)) s, window of: $class"
    else
        problem "$app does not open"
        find "$home/.cache" "$home/.config" -newer "$entry" -name '*.log' -path '*[Cc]laude*' -exec tail -n 25 {} +
        journalctl -b --no-pager --since -2min | grep -vE 'setroubleshoot|audit|runuser' | tail -n 40
    fi
    if [[ $app == claude-desktop ]]; then sleep 10; echo "BOOTCHECK SCREEN assistant"; sleep 20; fi
    pkill -f "$home/.local/share/avola/apps/$app/"
    sleep 4
done
# Bazaar, the shop for Flatpaks.
timeout 900 flatpak install --system -y --noninteractive flathub io.github.kolunmi.Bazaar >/dev/null || problem "Bazaar cannot be installed"
sleep 3
[[ $(shell launcher knows io.github.kolunmi.Bazaar) == true ]] || problem "the search does not find Bazaar"
person flatpak run io.github.kolunmi.Bazaar >/dev/null 2>&1 &
sleep 40
desk clients | grep -qi 'bazaar' || problem "Bazaar does not open"
echo "BOOTCHECK SCREEN bazaar"
sleep 20
}
part=$(systemd-creds --system cat avola.bootcheck)
echo "BOOTCHECK PART $part"
case $part in
    desktop) desktop_part ;;
    programs) programs_part ;;
    *) problem "unknown part: $part" ;;
esac
echo "--- shell log after the tests"
late=$(find "/run/user/$uid/quickshell" -name '*.log' -type f -exec cat {} + 2>/dev/null)
echo "$late" | tail -n 40
grep "rest: " <<<"$late"
grep -E 'ERROR|TypeError|ReferenceError' <<<"$late" | sort | uniq -c | sort -rn | head -n 20
grep -qE 'ERROR|TypeError|ReferenceError' <<<"$late" && problem "the shell reports errors after the tests"
if [[ $part == programs ]]; then
# The second person logs in and gets a desktop of their own.
rm -f /etc/sddm.conf.d/99-bootcheck.conf
systemctl restart display-manager.service
sleep 20
picture second-login 20
printf '[Autologin]\nUser=anna\nSession=hyprland.desktop\n' > /etc/sddm.conf.d/99-bootcheck.conf
systemctl restart display-manager.service
sleep 60
pgrep -u anna -x quickshell >/dev/null || problem "the second person gets no desktop"
picture second-desktop 20
fi
cat /etc/os-release

trap - EXIT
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

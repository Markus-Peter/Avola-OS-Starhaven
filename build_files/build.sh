#!/usr/bin/bash
# Runs inside the image build. Anything that is expected and missing stops the build.
set -euo pipefail

fail() {
    echo "BUILD CHECK FAILED: $*" >&2
    exit 1
}

# The set ranks above Fedora, only for this one install.
cat > /etc/yum.repos.d/avola-set.repo <<'REPO'
[avola-set]
name=Avola package set
baseurl=file:///run/avola-set
priority=1
gpgcheck=0
REPO

# Some packages install into /opt, a link to this folder.
mkdir -p /var/opt
bash /run/avola-build/repos.sh
bash /run/avola-build/codecs.sh

packages=(
    hyprland
    hyprbars
    sddm
    sddm-wayland-generic
    kitty
    # Without fonts the login screen and the terminal show no text.
    default-fonts-core-sans
    default-fonts-core-mono
    glibc-langpack-en
    # The shell and what its tray shows.
    quickshell
    pipewire
    pipewire-pulseaudio
    wireplumber
    upower
    adwaita-icon-theme
    # The picture while starting.
    plymouth
    plymouth-scripts
    plymouth-plugin-script
    plymouth-plugin-label
    # The file manager, Super+E.
    nautilus
    # Screenshots: take, drag an area, edit and copy without saving.
    grim
    slurp
    swappy
    wl-clipboard
    # Clipboard history.
    cliphist
    # Speakers awake plays its tone with these.
    pipewire-utils
    # Wi-Fi, power modes and the brightness keys.
    NetworkManager-wifi
    tuned-ppd
    brightnessctl
    # Programs learn here that the desktop is dark (Firefox, Files).
    xdg-desktop-portal
    xdg-desktop-portal-gtk
    gsettings-desktop-schemas
    dconf
    # A phone on a cable shows up in Files.
    gvfs-mtp
)
mapfile -t more < <(grep -vE '^(#|$)' /run/avola-build/packages.txt)
packages+=("${more[@]}")
# Ours, copied before; the package brings a file of the same name.
cp -p /usr/bin/dropbox /tmp/our-dropbox
# No kernel packages: the image keeps the kernel of the base.
no_kernel=(--exclude=kernel --exclude=kernel-core '--exclude=kernel-modules*' '--exclude=kernel-devel*' '--exclude=kernel-debug*')
dnf -y install --setopt=install_weak_deps=False "${no_kernel[@]}" "${packages[@]}"
mv /usr/bin/dropbox /usr/libexec/avola-dropbox/dropbox-launcher
mv /tmp/our-dropbox /usr/bin/dropbox
bash /run/avola-build/tuxedo.sh
bash /run/avola-build/extras.sh
bash /run/avola-build/boot.sh
bash /run/avola-build/trust.sh

rm /etc/yum.repos.d/avola-set.repo
dnf clean all
rm -rf /var/lib/dnf /var/log/dnf5.log*

dconf update
# The desktop waits for the graphics card after the login, see /usr/libexec/avola-desktop.
session=/usr/share/wayland-sessions/hyprland.desktop
grep -q '^Exec=/usr/bin/start-hyprland$' "$session" || fail "Hyprland's session file looks different: $(grep ^Exec= "$session")"
sed -i 's|^Exec=.*|Exec=/usr/libexec/avola-desktop|' "$session"
systemctl enable sddm.service
systemctl enable bluetooth.service
# Also on a computer without Bluetooth: a stick plugged in later is then found at once.
# The service only starts where the kernel's part is loaded (see modules-load.d).
systemctl add-wants multi-user.target bluetooth.service
# Disks over the network (iSCSI) come with the virtual machines. At every start the login waited
# about 5 seconds for the network because of them. Who uses them: systemctl enable iscsi.service
# and remove the link below.
systemctl disable iscsi.service iscsi-starter.service iscsi-onboot.service
[[ -e /usr/lib/NetworkManager/dispatcher.d/04-iscsi ]] || fail "the iSCSI script has moved"
ln -s /dev/null /etc/NetworkManager/dispatcher.d/04-iscsi
# Vienna time. An installer can offer a choice later.
ln -sfn ../usr/share/zoneinfo/Europe/Vienna /etc/localtime
systemctl set-default graphical.target

# The name. ID and VERSION_ID stay Fedora's: dnf and bootc rely on them.
os=/usr/lib/os-release
sed -i -E '/^(NAME|PRETTY_NAME|VERSION|VARIANT|VARIANT_ID|IMAGE_ID|IMAGE_VERSION|DEFAULT_HOSTNAME)=/d' "$os"
cat >> "$os" <<OS
NAME="Avola Starhaven"
PRETTY_NAME="Avola Starhaven ${IMAGE_VERSION}"
VERSION="${IMAGE_VERSION} (based on Fedora 45)"
VARIANT="Starhaven"
VARIANT_ID=starhaven
IMAGE_ID=avola-os-starhaven-tuxedo
IMAGE_VERSION=${IMAGE_VERSION}
DEFAULT_HOSTNAME="starhaven"
OS

# --- Checks ---------------------------------------------------------------

for name in "${packages[@]}" weston; do
    rpm -q "$name" >/dev/null || fail "package $name is not installed"
done

kernels=(/usr/lib/modules/*/)
[[ ${#kernels[@]} == 1 ]] || fail "there is more than one kernel: ${kernels[*]}"

# Everything the set provides must come from the set, not from Fedora.
for name in hyprland hyprbars hyprutils hyprlang hyprgraphics hyprcursor aquamarine hyprwire quickshell; do
    release=$(rpm -q --qf '%{RELEASE}' "$name") || fail "$name is not installed"
    [[ $release == *.avola.* ]] || fail "$name is not from the set: $release"
done
[[ ! -e /etc/yum.repos.d/avola-set.repo ]] || fail "the set's repo file is still there"

for file in \
    /usr/bin/Hyprland /usr/bin/start-hyprland /usr/bin/hyprctl /usr/bin/kitty \
    /usr/bin/sddm /usr/bin/weston /usr/libexec/avola-login-screen /usr/libexec/avola-desktop /usr/bin/logger /usr/lib/systemd/system/sddm.service.d/50-avola.conf /usr/bin/bootc /usr/bin/bootupctl \
    /usr/share/wayland-sessions/hyprland.desktop \
    /usr/share/X11/xkb/symbols/de \
    /usr/bin/quickshell /usr/bin/nmcli /usr/bin/pgrep /usr/share/avola/shell/shell.qml \
    /usr/share/avola/shell/{accent,glow,night,motion,particles}.frag.qsb /usr/bin/avola-remind /usr/bin/xdg-user-dir /usr/bin/busctl /usr/share/avola/themes/supernova/theme.json \
    /usr/share/avola/themes/supernova/pointer/pointers.bin \
    /usr/share/sounds/supernova-pulse/stereo/desktop-login.oga \
    /usr/share/avola/themes/{index.json,supernova/theme.json,supernova/preview.jpg,previews/midgard.jpg,previews/avola.jpg} \
    /usr/share/sddm/themes/avola-supernova/background.jpg /usr/bin/python3 /usr/bin/gsettings /usr/bin/pkexec \
    /usr/share/avola/shell/LockScreen.qml /usr/bin/nautilus /usr/bin/grim /usr/bin/slurp /usr/bin/swappy /usr/bin/wl-copy /usr/libexec/avola-clip-to-jdownloader \
    /usr/bin/avola-screenshot /etc/skel/.config/swappy/config /usr/bin/avola-caffeine /usr/bin/avola-speakers-awake \
    /usr/bin/cliphist /usr/bin/pw-play /usr/bin/pw-dump /usr/bin/gdbus /usr/bin/firefox /usr/bin/brightnessctl /etc/pam.d/login \
    /etc/skel/.config/hypr/hyprland.lua /etc/xdg/kitty/kitty.conf \
    /etc/sddm/avola-weston.ini /etc/sddm.conf.d/50-avola.conf \
    /etc/vconsole.conf /etc/X11/xorg.conf.d/00-keyboard.conf /etc/locale.conf; do
    [[ -e $file ]] || fail "$file is missing"
done
find /usr/lib64/weston -name kiosk-shell.so > /tmp/kiosk
[[ -s /tmp/kiosk ]] || fail "weston has no kiosk shell, the login screen needs it"

[[ $(systemctl get-default) == graphical.target ]] || fail "default target is not graphical"
[[ $(readlink /etc/systemd/system/display-manager.service) == */sddm.service ]] \
    || fail "SDDM is not the login manager"

locale -a > /tmp/locales
grep -ix 'en_US.utf8' /tmp/locales >/dev/null || fail "locale en_US.UTF-8 is missing"
grep -ix 'de_AT.utf8' /tmp/locales >/dev/null || fail "locale de_AT.UTF-8 is missing"
[[ $(readlink -e /etc/localtime) == /usr/share/zoneinfo/Europe/Vienna ]] || fail "time zone is not Vienna"

grep -x 'NAME="Avola Starhaven"' /etc/os-release >/dev/null || fail "os-release has the wrong name"
grep -x 'ID=fedora' /etc/os-release >/dev/null || fail "os-release must keep ID=fedora"
grep -x 'VERSION_ID=45' /etc/os-release >/dev/null || fail "os-release must keep VERSION_ID=45"

Hyprland --version

# Let Hyprland itself read the default config (it refuses to run as root).
dir=$(mktemp -d)
printf 'this is not lua (\n' > "$dir/broken.lua"
cp /etc/skel/.config/hypr/hyprland.lua "$dir/default.lua"
chown -R nobody: "$dir"
verify() {
    setpriv --reuid=nobody --regid=nobody --clear-groups \
        env HOME="$dir" XDG_RUNTIME_DIR="$dir" Hyprland --verify-config --config "$1"
}
verify "$dir/default.lua" || fail "Hyprland rejects the default config"
if verify "$dir/broken.lua"; then
    fail "the config check accepts a broken file, so it proves nothing"
fi
rm -rf "$dir" /tmp/kiosk /tmp/locales

# mcelog does not support AMD processors and leaves a failed service behind.
systemctl mask mcelog.service

# For small updates the finished image is split by package. Files that belong to no
# package get a part of their own here, or each change of ours would move the rest too.
component() {
    local name=$1 path
    shift
    for path in "$@"; do
        [[ -e $path ]] || fail "$path is missing"
        find "$path" \( -type f -o -type d \) -exec setfattr -n user.component -v "$name" {} +
    done
}
component avola-shell /usr/share/avola/shell
component avola-themes /usr/share/avola/themes /usr/share/sounds/supernova-pulse /usr/share/sddm/themes/avola-supernova
component avola-apps /usr/bin/{ptla,app-plug,bootc-image-switcher} /usr/libexec/{ptla,app-plug,bootc-image-switcher}
component avola-start /usr/lib/modules/*/initramfs.img /usr/share/plymouth/themes/avola-supernova
component voxtype /usr/lib/voxtype
if [[ -d /usr/lib/opt ]]; then component opt /usr/lib/opt; fi
component tuxedo-control-center /usr/lib/opt/tuxedo-control-center
component tuxedo-drivers /usr/lib/modules/*/extra

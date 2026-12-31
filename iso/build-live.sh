#!/usr/bin/bash
# Turns the image into the live system of the installer stick. Runs inside iso/Containerfile.
# The method is the one of Avola OS KDE's installer.
set -euxo pipefail
: "${TARGET:?}"
label=Avola-Starhaven
live=/tmp/live

mkdir -p /var/tmp /var/opt "$(realpath -m /root)"
# The libblockdev parts by name: without them the installer finds no disks.
dnf -y install --setopt=install_weak_deps=False --exclude=kernel --exclude=kernel-core '--exclude=kernel-modules*' \
    dracut-live anaconda-live anaconda-webui grub2-efi-x64-cdboot shim-x64 efibootmgr mokutil \
    libblockdev-{btrfs,crypto,dm,fs,loop,lvm,mdraid,nvme,part,swap}

# In the image /mnt is a link; the installer stops near its end if it is one here too.
if [[ -L /mnt ]]; then rm /mnt; fi
mkdir -p /mnt

# --- The live session: a user without a password, logged in at once ---------------------
install -Dm755 "$live/live-user" /usr/libexec/avola-live-user
install -Dm644 "$live/avola-live-user.service" /usr/lib/systemd/system/avola-live-user.service
systemctl enable avola-live-user.service
printf '[Autologin]\nUser=liveuser\nSession=hyprland.desktop\n' > /etc/sddm.conf.d/90-live.conf
test -f /usr/share/wayland-sessions/hyprland.desktop
install -Dm644 "$live/50-live.rules" /etc/polkit-1/rules.d/50-live.rules
touch /usr/share/avola/live
# The installer's page takes the keyboard from the chosen language, over every other setting: English
# meant an English keyboard, also for the disk password. German first; the page can still change it.
keyboard=$(python3 -c 'from pyanaconda.modules.localization import localization as l; print(l.__file__)')
sed -i 's/^        layouts = get_locale_keyboards(self.language)$/        layouts = ["de"]/' "$keyboard"
[[ $(grep -c '^        layouts = \["de"\]$' "$keyboard") == 1 ]]
# The boot entry that only shows the login screen.
install -Dm755 "$live/avola-login-test" /usr/libexec/avola-login-test
command -v chvt
for unit in avola-login-test.service avola-login-watch.service; do
    install -Dm644 "$live/$unit" "/usr/lib/systemd/system/$unit"
    systemctl enable "$unit"
done

# Nothing updates or sets itself up in a system that is gone after switching off.
for unit in avola-flathub.timer bootc-fetch-apply-updates.timer rpm-ostreed-automatic.timer rpm-ostree-countme.timer \
    fwupd-refresh.timer avola-gpu-memory.service bootloader-update.service bootc-image-switcher-expire.timer tailscaled.service docker.socket; do
    systemctl disable "$unit" 2>/dev/null || true
done
systemctl --global disable avola-app-update.timer avola-dropbox-download.service

# Installing needs a lot of room in /var/tmp.
rm -rf /var/tmp
mkdir -p /var/tmp
install -Dm644 "$live/var-tmp.mount" /etc/systemd/system/var-tmp.mount
systemctl enable var-tmp.mount

# --- The installer -----------------------------------------------------------------------
base=""
for name in fedora-kinoite fedora-kde fedora; do
    if grep -qsx "profile_id = $name" /etc/anaconda/profile.d/*.conf; then base=$name; break; fi
done
[[ -n $base ]]
sed "s/@BASE@/$base/" "$live/anaconda.conf" > /etc/anaconda/profile.d/avola-starhaven.conf
install -d /usr/share/avola/installer
sed "s|@TARGET@|$TARGET|g" "$live/install.ks" > /usr/share/avola/installer/install.ks
grep -q "signed:docker://$TARGET" /usr/share/avola/installer/install.ks
printf '%%include /usr/share/avola/installer/install.ks\n' > /usr/share/anaconda/interactive-defaults.ks

install -Dm755 "$live/avola-install" /usr/bin/avola-install
install -Dm755 "$live/avola-install-trace" /usr/libexec/avola-install-trace
install -Dm644 "$live/avola-install-trace.service" /usr/lib/systemd/system/avola-install-trace.service
systemctl enable avola-install-trace.service
# A program that does not want to end must not hold up the restart.
install -d /etc/systemd/system.conf.d
printf '[Manager]\nDefaultTimeoutStopSec=10s\n' > /etc/systemd/system.conf.d/50-live.conf
entry=/usr/share/applications/avola-install.desktop
install -Dm644 "$live/avola-install.desktop" "$entry"
desktop-file-validate "$entry"
# Fedora's own entry would be a second one for the same thing.
rm -f /usr/share/applications/{liveinst,anaconda}.desktop /etc/xdg/autostart/liveinst-setup.desktop
install -d /etc/skel/.config/autostart /etc/skel/.config/avola
sed 's|^Exec=.*|& --ask|' "$entry" > /etc/skel/.config/autostart/avola-install.desktop
# "Install Avola" stands first in the dock.
printf '{"pinned": ["avola-install", "kitty", "org.gnome.Nautilus", "org.mozilla.firefox"]}\n' > /etc/skel/.config/avola/shell.json
# PTLA-portal's welcome belongs to the installed system.
install -Dm644 /dev/null /etc/skel/.local/state/avola/ptla-startup.off

# The words below the first user's password (the disk's needs 6 characters and keeps its own).
# The page is packed, so it is opened, changed and packed again.
page=/usr/share/cockpit/anaconda-webui/index.js
new='. With great power comes great responsibility.'
if [[ -f $page.gz ]]; then gunzip "$page.gz"; fi
sed -i -E 's/\("Must be at least \$0 characters"\),([A-Za-z_$]+)\["min-length"\]\.v\)/&+(\1["min-length"].v<6?"'"$new"'":"")/' "$page"
[[ $(grep -o "$new" "$page" | wc -l) == 1 ]]
gzip -9n "$page"

# The installer's window in Supernova's colours.
look=/usr/share/cockpit/branding/fedora-starhaven
test -d /usr/share/cockpit/branding
install -Dm644 "$live/branding.css" "$look/branding.css"
install -Dm644 "$live/logo.svg" "$look/logo.svg"

# --- Starting from the stick ---------------------------------------------------------------
kernels=(/usr/lib/modules/*/)
[[ ${#kernels[@]} == 1 ]]
kernel=$(basename "${kernels[0]}")
DRACUT_NO_XATTR=1 dracut --force --no-hostonly --reproducible --zstd \
    --add "dmsquash-live dmsquash-live-autooverlay" --kver "$kernel" "/usr/lib/modules/$kernel/initramfs.img"
lsinitrd "/usr/lib/modules/$kernel/initramfs.img" > /tmp/initrd.txt
grep -q dmsquash-live-root /tmp/initrd.txt
rm /tmp/initrd.txt

# Fedora keeps the start files under /usr/lib/efi/<package>/<version>/EFI.
rm -rf /boot/efi/EFI
mkdir -p /boot/efi
for folder in /usr/lib/efi/*/*/EFI; do cp -a "$folder" /boot/efi/; done
efi=/boot/efi/EFI
install -m644 "$efi/fedora/grubx64.efi" "$efi/BOOT/grubx64.efi"
install -m644 "$efi/fedora/mmx64.efi" "$efi/BOOT/mmx64.efi"
# This one would write start entries into the computer, from a mere stick.
rm -f "$efi/BOOT/fbx64.efi"
for file in BOOT/BOOTX64.EFI BOOT/grubx64.efi fedora/shimx64.efi fedora/grubx64.efi fedora/gcdx64.efi; do
    test -f "$efi/$file"
done

mkdir -p /usr/lib/bootc-image-builder
common="quiet rhgb root=live:CDLABEL=$label enforcing=0 rd.live.image"
cat > /usr/lib/bootc-image-builder/iso.yaml <<YAML
label: "$label"
grub2:
  default: 0
  timeout: 10
  entries:
    - name: "Try or install Avola"
      linux: "/images/pxeboot/vmlinuz $common"
      initrd: "/images/pxeboot/initrd.img"
    - name: "Try or install (safe graphics)"
      linux: "/images/pxeboot/vmlinuz $common nomodeset"
      initrd: "/images/pxeboot/initrd.img"
    - name: "Test the login screen, password zy-1"
      linux: "/images/pxeboot/vmlinuz $common avola.logintest"
      initrd: "/images/pxeboot/initrd.img"
YAML
dnf clean all
rm -rf /var/lib/dnf /var/log/dnf5.log*

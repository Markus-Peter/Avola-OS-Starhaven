#!/usr/bin/bash
# Handed to the virtual machine by the test: the first start of the installed system.
exec > /dev/ttyS0 2>&1
set -uo pipefail
ok=1
problem() { echo "ISOTEST PROBLEM: $*"; ok=0; }
echo "ISOTEST start"
state=$(timeout 600 systemctl is-system-running --wait)
echo "system state: $state"
systemctl --failed --no-pager --plain
for unit in $(systemctl --failed --no-legend --plain | cut -d' ' -f1); do
    echo "--- $unit"; journalctl -b -u "$unit" --no-pager -o short-precise | tail -n 15
done
systemctl is-active -q tuned-ppd || problem "the power profiles do not work"
echo "--- wrong security labels in /var"
restorecon -RFnv -e /var/home -e /var/lib/flatpak -e /var/lib/containers /var 2>&1 | tail -n 20
[[ $state == running ]] || problem "something did not start"
mokutil --sb-state
[[ $(mokutil --test-key /usr/share/avola/keys/avola-mok.der) == *"already enrolled"* ]] || problem "the computer does not trust our driver key"
# With Secure Boot on, a driver with a key it does not trust would be refused.
modprobe ite_829x || problem "Secure Boot refuses our drivers"
systemctl is-active -q tccd || problem "TUXEDO's service does not run"
systemctl is-enabled -q rpm-ostreed-automatic.timer || problem "updates are not fetched by themselves"
grep -h container-image-reference /ostree/deploy/*/deploy/*.origin
grep -q '=ostree-image-signed:docker://' /ostree/deploy/*/deploy/*.origin || problem "updates would be taken without a signature"
cat /proc/cmdline /etc/vconsole.conf
# The test installs in French. The disk was opened with French keys, or we would not be here.
grep -q 'vconsole.keymap=fr' /proc/cmdline || problem "the disk password is not asked with the chosen keyboard"
grep -q 'avola.words=fr' /proc/cmdline || problem "the disk password is not asked in the chosen language"
localectl status | grep -q 'X11 Layout: fr' || problem "the new system does not have the chosen keyboard"
grep -q '^LANG="\?fr_FR' /etc/locale.conf || problem "the new system does not speak the chosen language"
cat /var/log/avola-install/avola-post-boot.log
journalctl -b --no-pager | grep -E 'Login screen:|start-up picture'
grep -qw rhgb /proc/cmdline || problem "the start-up picture is not switched on"
grep -E '^(PRETTY_NAME|VARIANT_ID)=' /etc/os-release
grep -q '^VARIANT_ID=starhaven' /etc/os-release || problem "this is not Avola Starhaven"
[[ ! -e /usr/share/avola/live ]] || problem "parts of the live system were installed"
journalctl -b -u avola-boot-menu.service --no-pager -o cat
# At the first start there was nothing left to do.
journalctl -b -u avola-boot-menu.service --no-pager -o cat | grep -q 'the boot menu is up to date' || problem "the installer does not set up our boot menu"
systemctl show -p Result --value avola-boot-menu.service | grep -q success || problem "the boot menu is not kept up to date"
/usr/libexec/avola-boot-menu | grep -q 'up to date' || problem "our boot menu is not in /boot"
lsblk -no TYPE | grep -q crypt || problem "the disk is not encrypted"
grep -q "ps axo" /var/log/avola-install/live.log || problem "the log of the installation is not on the disk"
! id liveuser 2>/dev/null || problem "the live user was installed"
readlink -e /etc/localtime
localectl status
bootc status
bootc status | grep -q "$(cat "$CREDENTIALS_DIRECTORY/avola.target")" || problem "updates would not come from our address"
getenforce | grep -q Enforcing || problem "SELinux is not on"
efibootmgr | grep -q 'Avola Starhaven' || problem "the computer's start menu does not show our name"
sleep 30
echo "ISOTEST SCREEN installed-login"
sleep 15
echo "ISOTEST TYPE login"
sleep 60
pgrep -u test -x Hyprland >/dev/null || problem "the new person cannot log in"
pgrep -u test -x quickshell >/dev/null || problem "the new person gets no desktop"
echo "ISOTEST SCREEN installed-desktop"
# Passwords of programs: the store must be there and open, also minutes after the login.
sleep 130
secrets() {
    runuser -u test -- env XDG_RUNTIME_DIR="/run/user/$(id -u test)" busctl --user "$@"
}
secrets call org.freedesktop.secrets /org/freedesktop/secrets org.freedesktop.Secret.Service ReadAlias s default
[[ $(secrets get-property org.freedesktop.secrets /org/freedesktop/secrets/collection/login org.freedesktop.Secret.Collection Locked) == "b false" ]] \
    || problem "the password store is not open after the login"
if [[ $ok == 1 ]]; then echo "ISOTEST INSTALLED OK"; else journalctl -b --no-pager -p err | tail -n 60; fi
systemctl poweroff

#!/usr/bin/bash
# The start-up picture, also behind the disk password. It lives in the start files
# (initramfs), so they are made anew. Runs inside build.sh, after all packages.
set -euo pipefail
fail() { echo "BUILD CHECK FAILED: $*" >&2; exit 1; }

theme=avola-supernova
folder=/usr/share/plymouth/themes/$theme
for file in "$theme.plymouth" "$theme.script" background.png logo.png track.png fill.png field.png dot.png words-{en,de,it,fr,es,pt_BR,hi,zh_CN,ru}.png; do
    [[ -s $folder/$file ]] || fail "the start-up picture lacks $file"
done
plymouth-set-default-theme "$theme"
[[ $(plymouth-set-default-theme) == "$theme" ]] || fail "the start-up picture is not chosen"

# The same arguments as in Fedora's base image.
kernel=$(basename /usr/lib/modules/*/)
start=/usr/lib/modules/$kernel/initramfs.img
before=$(stat -c %s "$start")
DRACUT_NO_XATTR=1 dracut --force --reproducible --no-hostonly --add ostree --kver "$kernel" "$start"
chmod 0644 "$start"
lsinitrd "$start" > /tmp/initrd
for part in "themes/$theme/$theme.script" "themes/$theme/background.png" plymouth/script.so plymouth/label \
    "themes/$theme/words-hi.png" sysinit.target.wants/avola-words.service usr/libexec/avola-words \
    keymaps/xkb/fr-oss.map keymaps/legacy/i386/qwerty/ru.map \
    etc/plymouth/plymouthd.conf ostree-prepare-root cryptsetup; do
    grep -q "$part" /tmp/initrd || fail "the start files lack $part"
done
echo "start files: $((before / 1048576)) MiB before, $(($(stat -c %s "$start") / 1048576)) MiB now"
rm /tmp/initrd
# With a keyboard for the graphical world in here, the one chosen in the installer would not count.
! lsinitrd -f etc/vconsole.conf "$start" | grep -q XKB || fail "the disk password would always be asked with one keyboard"
rm -rf /var/tmp/dracut.* /boot/*

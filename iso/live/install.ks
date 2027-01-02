# What the installer installs: the image from the stick, without internet.
ostreecontainer --url=localhost/avola-install:latest --transport=containers-storage --no-signature-verification
xconfig --startxonboot

%pre-install --erroronfail --log=/tmp/avola-pre-install.log
rm -rf /mnt/sysroot/boot/efi/EFI/fedora
%end

# Later updates come from here, and only with Avola's signature.
%post --nochroot --erroronfail --log=/tmp/avola-post-origin.log
set -eux
ref="ostree-image-signed:docker://@TARGET@"
found=0
for o in /mnt/sysroot/ostree/deploy/*/deploy/*.origin /mnt/sysimage/sysroot/ostree/deploy/*/deploy/*.origin; do
    [ -f "$o" ] || continue
    sed -i "s|^container-image-reference=.*|container-image-reference=$ref|" "$o"
    grep -qx "container-image-reference=$ref" "$o"
    found=1
done
[ "$found" = 1 ]
%end

# The computer's start menu shows our name. The folder stays Fedora's, its signed files need that.
%post --nochroot --log=/tmp/avola-post-name.log
set -x
[ -d /sys/firmware/efi ] || exit 0
esp=$(findmnt -no SOURCE /mnt/sysroot/boot/efi)
[ -n "$esp" ] || esp=$(findmnt -no SOURCE /mnt/sysimage/boot/efi)
[ -n "$esp" ] || exit 0
disk=/dev/$(lsblk -no PKNAME "$esp" | head -1)
part=$(cat "/sys/class/block/$(basename "$esp")/partition")
for n in $(efibootmgr | sed -nE 's/^Boot([0-9A-Fa-f]{4})\*? +([Ff]edora|Avola Starhaven)([[:space:]].*)?$/\1/p'); do
    efibootmgr -q -b "$n" -B
done
efibootmgr -q -c -d "$disk" -p "$part" -L "Avola Starhaven" -l '\EFI\fedora\shimx64.efi'
efibootmgr
%end

%post --erroronfail --log=/tmp/avola-post-target.log
systemctl set-default graphical.target
%end

# Our boot menu from the first start on, and the disk password in the chosen language.
%post --log=/tmp/avola-post-boot.log
/usr/libexec/avola-boot-menu
/usr/libexec/avola-start-words "$(sed -nE 's/^LANG="?([a-z]+_[A-Z]+).*/\1/p' /etc/locale.conf)"
%end

# For avola-install: something was installed, so the request for the driver key stays.
%post --nochroot
touch /run/avola-installed
%end

# The installer's notes stay on the new system, for help later.
%post --nochroot --log=/tmp/avola-post-logs.log
set -x
d=/mnt/sysimage/var/log/avola-install
mkdir -p "$d"
cp /tmp/avola-*.log /tmp/anaconda.log /tmp/storage.log /tmp/program.log /tmp/packaging.log "$d"/ 2>/dev/null
chmod -R go-rwx "$d"
%end

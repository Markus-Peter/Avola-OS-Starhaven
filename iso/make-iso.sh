#!/usr/bin/bash
# Makes the ISO file from the live system. Runs in a Fedora container:
#   /rootfs  the live system    /output  where the ISO goes
# Shortened from build_iso.sh of Titanoboa (github.com/ublue-os/titanoboa, commit
# cb43b4bd9a015fa70dd12a92668fb8d928128416, Apache-2.0, see LICENSE-titanoboa).
set -euxo pipefail
dnf -y install squashfs-tools xorriso yq mtools dosfstools
settings=/rootfs/usr/lib/bootc-image-builder/iso.yaml
label=$(yq '.label' "$settings")
root=/work/iso-root
mkdir -p "$root"/{boot/grub2,images/pxeboot,LiveOS}
mksquashfs /rootfs "$root/LiveOS/squashfs.img" -all-root -noappend -no-progress -e sysroot -e ostree \
    -comp zstd -Xcompression-level 15
cp /rootfs/usr/lib/modules/*/initramfs.img "$root/images/pxeboot/initrd.img"
cp /rootfs/usr/lib/modules/*/vmlinuz "$root/images/pxeboot/vmlinuz"
cp -aT /rootfs/boot/efi/EFI /work/EFI

menu=/work/grub.cfg
cat > "$menu" <<GRUB
set timeout=$(yq '.grub2.timeout' "$settings")
set default=$(yq '.grub2.default' "$settings")
insmod all_video
set gfxpayload=keep
insmod part_gpt
search --no-floppy --set=root -l '$label'
GRUB
for i in $(yq '.grub2.entries | keys | .[]' "$settings"); do
    cat >> "$menu" <<GRUB
menuentry '$(yq ".grub2.entries[$i].name" "$settings")' {
  linux $(yq ".grub2.entries[$i].linux" "$settings")
  initrd $(yq ".grub2.entries[$i].initrd" "$settings")
}
GRUB
done
# The same look as the installed system. More time here, a stick is started by hand.
look=/rootfs/usr/share/avola/boot-menu
cp -r "$look/theme" "$root/boot/grub2/avola"
sed -e 's|\$prefix/avola|/boot/grub2/avola|' -e 's/^set timeout=.*/set timeout=15/' "$look/custom.cfg" >> "$menu"
grep -q '^set avola=/boot/grub2/avola$' "$menu"
cat "$menu"
for folder in /work/EFI/* "$root/boot/grub2"; do cp "$menu" "$folder/grub.cfg"; done
cp -aT /work/EFI "$root/EFI"

cd /work
truncate -s 100M efi.img
mkfs.fat -F32 efi.img
mcopy -i efi.img -s EFI ::
xorriso -as mkisofs -R -V "$label" -partition_offset 16 -appended_part_as_gpt \
    -append_partition 2 C12A7328-F81F-11D2-BA4B-00A0C93EC93B ./efi.img \
    -iso_mbr_part_type EBD0A0A2-B9E5-4433-87C0-68B6B72699C7 \
    -e --interval:appended_partition_2:all:: -no-emul-boot -iso-level 3 \
    -o /output/avola-starhaven.iso "$root"

#!/usr/bin/bash
# Installs from the ISO in a virtual machine with Secure Boot and without internet,
# then starts what was installed.   test.sh <iso> <address of the updates>
set -euo pipefail
iso=$(realpath "$1") target=$2
here=$(dirname "$(realpath "$0")")
work=$(mktemp -d)
qemu-img create -q -f qcow2 "$work/disk.qcow2" 50G
cp /usr/share/OVMF/OVMF_VARS_4M.ms.fd "$work/vars.fd"
monitor() { echo "$1" | sudo socat - "unix-connect:$work/monitor" >/dev/null || true; }
press() { monitor "sendkey $1"; sleep 1; }
word() { local i; for (( i = 0; i < ${#1}; i++ )); do monitor "sendkey ${1:i:1}"; sleep 0.3; done; sleep 0.5; }
# The stick types German until a language is chosen; the installation is French.
# These are the keys that give the letters there.
german() { typing "$1" 'y=z z=y -=slash'; }
french() { typing "$1" 'a=q q=a z=w w=z -=6 1=shift-1'; }
typing() {
    local i key pair
    for (( i = 0; i < ${#1}; i++ )); do
        key=${1:i:1}
        for pair in $2; do if [[ $pair == "$key="* ]]; then key=${pair#*=}; break; fi; done
        monitor "sendkey $key"; sleep 0.3
    done
    sleep 0.5
}
shot() { monitor "screendump $PWD/iso-$1.png -f png"; sleep 1; }

run() {    # <name> <script for the guest> <what it must say> <most seconds> [more for QEMU]
    local name=$1 script=$2 wanted=$3 limit=$4 done_marks="" mark
    shift 4
    # systemd in the guest takes the script and its service from the "firmware".
    cat > "$work/unit" <<UNIT
[Unit]
After=multi-user.target
[Service]
ImportCredential=avola.*
ExecStart=/usr/bin/bash %d/avola.script
UNIT
    printf '[Unit]\nWants=avola-iso-test.service\n' > "$work/wants"
    give() { printf 'io.systemd.credential.binary:%s=%s' "$1" "$(base64 -w0 < "$2")" > "$work/$3"; }
    printf '%s' "$target" > "$work/target"
    give systemd.extra-unit.avola-iso-test.service "$work/unit" c1
    give systemd.unit-dropin.multi-user.target "$work/wants" c2
    give avola.script "$script" c3
    give avola.target "$work/target" c4
    give avola.window "$here/window.py" c5
    sudo timeout "$limit" qemu-system-x86_64 -machine q35,smm=on -accel kvm -cpu host -smp 4 -m 8192 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd \
        -drive if=pflash,format=raw,unit=1,file="$work/vars.fd" \
        -drive if=virtio,format=qcow2,file="$work/disk.qcow2" \
        -device virtio-vga -display none -nic user,model=virtio-net-pci,restrict=on \
        -smbios type=11,path="$work/c1" -smbios type=11,path="$work/c2" \
        -smbios type=11,path="$work/c3" -smbios type=11,path="$work/c4" -smbios type=11,path="$work/c5" \
        -serial "file:$work/$name.log" -monitor "unix:$work/monitor,server,nowait" "$@" &
    local qemu=$!
    sleep 6
    monitor "screendump $PWD/iso-$name-menu.png -f png"
    if [[ $name == live ]]; then
        press down; press up; press ret
        for try in 1 2 3; do shot "stick-$try"; done
    fi
    if [[ $name == logintest ]]; then press down; press down; press ret; fi
    if [[ $name == installed ]]; then
        # The blue screen (MOK Manager) waits 10 seconds for a key. Its lists begin at the top.
        sleep 2
        press down; shot blue-1
        press down; press ret; shot blue-2
        press down; press ret; shot blue-3
        press down; press ret; shot blue-4
        word avolatest12; press ret; shot blue-5
        press ret
        # The computer restarts: our boot menu, the moment after its choice, the start-up picture.
        for try in 1 2 3 4 5 6 7 8 9 10 11 12; do shot "boot-$try"; done
        # The disk is encrypted: the start-up picture asks for its password.
        # Nothing in the guest can tell us when, so look and type until the system starts.
        for try in 1 2 3 4 5 6 7 8; do
            sleep 15
            sudo grep -aq 'ISOTEST start' "$work/$name.log" 2>/dev/null && break
            monitor "screendump $PWD/iso-disk-password-$try.png -f png"
            french zydisk-1
            sleep 1
            monitor "screendump $PWD/iso-disk-typed-$try.png -f png"
            monitor "sendkey ret"
        done
    fi
    while kill -0 "$qemu" 2>/dev/null; do
        for mark in $(sudo grep -aoP 'ISOTEST (SCREEN|TYPE) \K[a-z-]+' "$work/$name.log" 2>/dev/null); do
            [[ " $done_marks " == *" $mark "* ]] && continue
            done_marks+=" $mark"
            sleep 3
            case $mark in
                login) if [[ $name == installed ]]; then french zy-1; else german zy-1; fi; press ret ;;
                disk) french zydisk-1 ;;
                driverkey|driverkey-again) word avolatest12; press ret; word avolatest12; press ret ;;
                enter|enter-again) press ret ;;
                escape) press esc ;;
                *) shot "$mark" ;;
            esac
        done
        sleep 3
    done
    wait "$qemu" || echo "QEMU ended with code $?"
    sudo cat "$work/$name.log" | tr -d '\r' > "iso-$name.log"
    sed -n '/ISOTEST start/,$p' "iso-$name.log"
    if ! grep -q "$wanted" "iso-$name.log" || grep -q 'ISOTEST PROBLEM' "iso-$name.log"; then
        echo "The ISO test failed ($name). End of the serial output:" >&2
        tail -n 60 "iso-$name.log" >&2
        exit 1
    fi
}
run logintest "$here/test-login.sh" 'ISOTEST LOGIN OK' 900 -cdrom "$iso" -boot d -no-reboot
sudo chmod 666 "$work/disk.qcow2" "$work/vars.fd"
run live "$here/test-live.sh" 'ISOTEST RESTART' 4800 -cdrom "$iso" -boot d -no-reboot
sudo chmod 666 "$work/disk.qcow2" "$work/vars.fd"
run installed "$here/test-installed.sh" 'ISOTEST INSTALLED OK' 1500

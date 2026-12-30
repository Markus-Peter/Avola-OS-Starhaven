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
    if [[ $name == installed ]]; then
        # The disk is encrypted: the start-up picture asks for its password.
        # Nothing in the guest can tell us when, so look and type until the system starts.
        for try in 1 2 3 4 5 6 7 8; do
            sleep 15
            sudo grep -aq 'ISOTEST start' "$work/$name.log" 2>/dev/null && break
            monitor "screendump $PWD/iso-disk-password-$try.png -f png"
            for key in t e s t d i s k; do monitor "sendkey $key"; sleep 0.3; done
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
            if [[ $mark == login ]]; then
                for key in t e s t ret; do monitor "sendkey $key"; sleep 0.3; done
            else
                monitor "screendump $PWD/iso-$mark.png -f png"
            fi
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
run live "$here/test-live.sh" 'ISOTEST RESTART' 4800 -cdrom "$iso" -boot d -no-reboot
sudo chmod 666 "$work/disk.qcow2" "$work/vars.fd"
run installed "$here/test-installed.sh" 'ISOTEST INSTALLED OK' 1500

# Avola-OS-Starhaven

The Starhaven system image, installer, tests and release channels.

Part of **Avola Starhaven**, a Hyprland desktop on Fedora Atomic. Status: first test image, for a virtual machine only. It is not signed: **do not put it on a real computer.**

## Start the test disk in virt-manager

1. On GitHub, open the finished build (Actions, "Build system image") and download `avola-starhaven-vm-disk`. Unpack it; inside is `avola-starhaven.qcow2`.
2. In virt-manager: **New virtual machine**, then **Import existing disk image**. Choose the file. As operating system choose Fedora (the newest one offered). Give it 8 GB memory and 4 processors.
3. Tick **Customize configuration before install**, then:
   - **Overview:** Chipset `Q35`. Firmware: a **UEFI** entry **without** `secboot` in its name. This means Secure Boot is off.
   - **Video:** model **Virtio**, tick **3D acceleration**.
   - **Display Spice:** Listen type **None**, tick **OpenGL**.
4. Press **Begin Installation**.

**Log in** with the user `test` and the password `test`. This user exists only in this disk file, for the virtual machine. It is not part of the system image.

**In the desktop:** Super (Windows key) + Return opens the terminal, Super + Q closes it. In the terminal, Ctrl+C copies marked text (otherwise it stops the running program) and Ctrl+V pastes. To switch the machine off, type `systemctl poweroff` in the terminal.

## What is in the repository

- `Containerfile`, `build_files/`, `system_files/`: the system image.
- `vm/`: what is added only to the virtual disk (test user, boot check).
- `.github/workflows/build.yml`: builds and checks. It publishes no image yet: that waits for the signing key.

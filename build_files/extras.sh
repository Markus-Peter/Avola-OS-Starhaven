#!/usr/bin/bash
# After the packages: Avola's own apps, dictation, services. Stops at the first fault.
set -euo pipefail
fail() { echo "BUILD CHECK FAILED: $*" >&2; exit 1; }
libraries() {
    local missing
    missing=$(ldd "$1" | grep 'not found' || true)
    [[ -z $missing ]] || fail "$1 misses libraries: $missing"
}

# --- Proton VPN: its install script needs a running system, so without scripts ---
dnf -y install --setopt=install_weak_deps=False --setopt=tsflags=noscripts proton-vpn-gnome-desktop
systemctl enable me.proton.vpn.split_tunneling.service

# --- Neutral logos: a system made from Fedora does not carry Fedora's -----------
if rpm -q fedora-logos >/dev/null; then
    dnf -y swap fedora-logos generic-logos
fi
rpm -q generic-logos

# --- Dictation: Voxtype, pinned. The speech model comes at the first Super+A -----
version=1.3.2
dir=/usr/lib/voxtype
mkdir -p "$dir"
fetch() {
    curl -fsSL --retry 3 -o "$dir/$2" \
        "https://github.com/peteonrails/voxtype/releases/download/v$version/voxtype-$version-linux-x86_64-$1"
    echo "$3  $dir/$2" | sha256sum -c -
    chmod 0755 "$dir/$2"
    libraries "$dir/$2"
}
fetch avx2 voxtype-avx2 5f06d4236c01f43693db7b4a7e3827677d86d999b8080a1d2427688335e6702c
fetch avx2.gguf-worker voxtype-gguf-worker 15fcb221f0dc517b7bfa36956391b1a7b6c11dd67cc4645d53c210a167083131
fetch vulkan.gguf-worker voxtype-gguf-worker-vulkan 8d9b6e0c930aeefe56c54e0ecdd3a23f5cc738751d4b67364b6dadb4da61a736
mkdir -p /usr/share/licenses/voxtype
curl -fsSL --retry 3 -o /usr/share/licenses/voxtype/LICENSE \
    "https://raw.githubusercontent.com/peteonrails/voxtype/v$version/LICENSE"
home=$(mktemp -d)
settings=$(HOME=$home voxtype config)
[[ $(HOME=$home voxtype config get engine) == parakeet ]] || fail "dictation does not read our settings"
grep -qi 'mode = Paste' <<<"$settings" && grep -qi 'driver_order = \[Hyprland, Wtype, Clipboard\]' <<<"$settings" \
    || { echo "$settings"; fail "dictation would not paste"; }

# --- Dropbox: our starter in front of the package's --------------------------------
box=/usr/libexec/avola-dropbox
mkdir -p "$box/bin"
grep -q 'def update' "$box/dropbox-launcher" || fail "the Dropbox launcher has changed"
for name in xdg-open firefox thunderbird flatpak; do
    ln -sfn ../open-normal "$box/bin/$name"
done
rpm -ql dropbox nautilus-dropbox > /tmp/files
! grep '^/etc/xdg/autostart/' /tmp/files || fail "Dropbox would start for everybody"

# --- PLUG, SLIDE, PTLA-portal -------------------------------------------------------
chmod 0755 /usr/bin/app-plug /usr/bin/ptla /usr/bin/bootc-image-switcher /usr/libexec/app-plug/{plugd,window} \
    /usr/libexec/ptla/backend /usr/libexec/bootc-image-switcher/{backend,helper}
for program in /usr/bin/ptla /usr/bin/bootc-image-switcher /usr/libexec/app-plug/{plugd,window}; do
    libraries "$program"
done
python3 -I - <<'PY'
import tomllib, xml.etree.ElementTree as ET
def rules(name):
    root = ET.parse(f"/usr/share/polkit-1/actions/{name}.policy").getroot()
    return {a.get("id").rsplit(".", 1)[1]: tuple(a.find("defaults/" + k).text for k in ("allow_any", "allow_inactive", "allow_active"))
            for a in root.iter("action")}
ask = ("auth_admin",) * 3
# Cutting an app off is free for the person at the screen; a new app needs the password.
free = ("auth_admin", "auth_admin", "yes")
assert rules("io.github.markuspeter.Plug") == {"cut": free, "plug": free, "status": free, "allow": ask}
assert set(rules("io.github.markuspeter.bootcimageswitcher").values()) == {ask}
assert tomllib.load(open("/usr/share/bootc-image-switcher/config.toml", "rb"))["images"]
PY
HOME=$home XDG_STATE_HOME=$home/state XDG_DATA_HOME=$home/data /usr/libexec/ptla/backend status > /tmp/ptla.json
python3 -I - <<'PY'
import json
pages = json.load(open("/tmp/ptla.json"))["pages"]
apps = [a for p in pages for a in p.get("apps", [])]
print(f"PTLA-portal: {len(pages)} pages, {len(apps)} apps, {sum(1 for a in apps if a.get('can'))} can be installed")
assert len(apps) > 20
for a in apps:
    if not a.get("can") and a.get("whyKind") != "later":
        print("  greyed:", a.get("name"), "-", a.get("why"))
PY
[[ $(systemctl is-enabled app-plug.service || true) == disabled ]] || fail "PLUG must be off until it is switched on"
systemctl enable bootc-image-switcher-expire.timer
gtk-update-icon-cache -q -f /usr/share/icons/hicolor || true

# --- Services -------------------------------------------------------------------------
chmod 0755 /usr/bin/avola-* /usr/bin/brew /usr/bin/dropbox /usr/bin/voxtype /usr/libexec/avola-{admin,flathub,groups,voxtype-daemon,dropbox-places,dropbox-download}
systemctl enable tailscaled.service docker.socket avola-groups.service avola-fstab-reload.service avola-flathub.timer
for name in virtqemud virtnetworkd virtstoraged virtnodedevd virtsecretd virtinterfaced virtnwfilterd virtproxyd virtlogd virtlockd; do
    if [[ -e /usr/lib/systemd/system/$name.socket ]]; then
        systemctl enable "$name.socket"
    fi
done
systemctl --global enable avola-dropbox-download.service avola-dropbox-places.path avola-app-update.timer
# Our own Flathub set-up replaces Fedora's sources.
systemctl mask flatpak-add-fedora-repos.service
# Avola in a virtual machine: this helper reports the size of the screen without its scale, so the
# pointer stood in the wrong place. Without it QEMU's own tablet is used, which is exact.
systemctl mask spice-vdagentd.socket spice-vdagentd.service
[[ -z $(getent group docker | cut -d: -f4) ]] || fail "the docker group must be empty: it is root without a password"
for unit in docker.service cockpit.socket smb.service nmb.service winbind.service autofs.service; do
    state=$(systemctl is-enabled "$unit" 2>/dev/null || true)
    [[ $state != enabled* ]] || fail "$unit must stay off"
done
systemctl --global mask grub-boot-success.service grub-boot-success.timer

# Image updates do not reach /var: programs from /opt move into the image, folders are made at boot.
mkdir -p /usr/lib/tmpfiles.d
if [[ -n $(ls -A /var/opt) ]]; then
    mkdir -p /usr/lib/opt
    echo "d /var/opt 0755 root root -" > /usr/lib/tmpfiles.d/avola-opt.conf
    for path in /var/opt/*; do
        name=${path##*/}
        mv "$path" "/usr/lib/opt/$name"
        echo "L+ /var/opt/$name - - - - /usr/lib/opt/$name" >> /usr/lib/tmpfiles.d/avola-opt.conf
    done
    semanage fcontext -a -e /opt /usr/lib/opt
fi
# The installer and updates leave /var out, so every folder the programs brought along gets a rule.
# Otherwise a program makes its own at the first start, with a wrong security label (tuned: no power
# profiles). Left out: what others look after, and leftovers of the build.
awk '$1 !~ /^#/ { sub(/\/$/, "", $2); print $2 }' /usr/lib/tmpfiles.d/*.conf | sort -u > /tmp/known-folders
find /var -xdev -mindepth 2 \( -path /var/home -o -path /var/roothome -o -path /var/opt -o -path /var/tmp \
        -o -path /var/lib/flatpak -o -path /var/lib/dnf -o -path /var/lib/containers \
        -o -path /var/cache/libdnf5 -o -path /var/cache/dnf -o -path /var/cache/ldconfig \) -prune \
    -o -type d -printf '%p %m %u %g\n' \
    | awk 'NR == FNR { known[$1]; next } !($1 in known) { print "d", $1, $2, $3, $4, "-" }' /tmp/known-folders - \
    | sort > /usr/lib/tmpfiles.d/zz-avola-folders.conf
cat /usr/lib/tmpfiles.d/zz-avola-folders.conf
! grep -vE '^d /var/[^ ]+ [0-7]{3,4} [^ ]+ [^ ]+ -$' /usr/lib/tmpfiles.d/zz-avola-folders.conf || fail "a rule for a folder in /var is not valid"
for folder in /var/log/tuned /var/lib/libvirt/images; do
    grep -qE "^d $folder " /usr/lib/tmpfiles.d/*.conf || fail "$folder would be missing after installing"
done
# Fedora Atomic has links for these; a rule for them only fails at boot.
sed -i -E 's@^([A-Za-z]+[!+^=~-]*[[:space:]]+/(home|srv|root)/?[[:space:]].*)@# \1@' /usr/lib/tmpfiles.d/*.conf

# TUXEDO's service lies in /usr/lib/opt now; with a library's label it would not start.
service=/usr/lib/opt/tuxedo-control-center/resources/dist/tuxedo-control-center/data/service/tccd
[[ -x $service ]] || fail "TUXEDO's service is missing"
[[ $(matchpathcon -n "$service") != *:lib_t:* ]] || fail "TUXEDO's service would not be allowed to start"

# --- Memory for the graphics chip (local AI) ---------------------------------------------
# The start files bring the graphics driver along, so the value has to be a start argument.
echo karg > /usr/share/avola/gpu-memory-method
[[ $(AVOLA_GPU_MEMORY_MEMTOTAL_KIB=97937818 avola-gpu-memory auto --dry-run) == 19587563 ]] || fail "avola-gpu-memory calculates wrongly"
[[ $(AVOLA_GPU_MEMORY_MEMTOTAL_KIB=33554432 avola-gpu-memory auto --dry-run) == default ]] || fail "avola-gpu-memory calculates wrongly"
systemctl enable avola-gpu-memory.service avola-boot-menu.service

# --- Checks ------------------------------------------------------------------------------
cat /usr/share/thumbnailers/*.thumbnailer > /tmp/thumbnailers
for type in image/png image/jpeg video/mp4 application/pdf; do
    grep -q "$type" /tmp/thumbnailers || fail "no preview for $type"
done
for name in io.github.markuspeter.{PTLA,Plug,BootcImageSwitcher} org.gnome.Nautilus org.mozilla.firefox kitty avola-dictation; do
    [[ -f /usr/share/applications/$name.desktop ]] || fail "menu entry $name is missing"
done
for name in nft bluetoothctl pw-dump wpctl flatpak notify-send wtype docker virt-manager distrobox gh protonvpn-app; do
    command -v "$name" >/dev/null || fail "$name is missing"
done
python3 -I -c 'from gi.repository import Gio, GLib' || fail "PLUG's command cannot start"
rpm -qa --qf '%{NAME}\n' > /tmp/names
! grep -E '^(plasma-|kwin|rocm|hip-|steam|incus|clamav|podman-docker)' /tmp/names || fail "these must not be in the image"
rm -rf "$home" /tmp/files /tmp/ptla.json /tmp/thumbnailers /tmp/names /tmp/known-folders

#!/usr/bin/bash
# TUXEDO's drivers and Control Center. The drivers come as source and are compiled here, for exactly
# the kernel of this image, and signed: Secure Boot only loads modules whose key the computer knows.
# Runs inside build.sh, before extras.sh (which moves /opt). The way is Avola OS KDE's.
set -euo pipefail
fail() { echo "BUILD CHECK FAILED: $*" >&2; exit 1; }
work=$(mktemp -d)
export GNUPGHOME=$work

repo=https://rpm.tuxedocomputers.com/fedora/45
curl -fsSL --retry 3 -o "$work/tuxedo" "$repo/0x54840598.pub.asc"
gpg --batch --show-keys --with-colons "$work/tuxedo" > "$work/key"
grep -q '^fpr:::::::::E5D0C320BBCE8D21CDF60DD5120ED28D54840598:' "$work/key" || fail "TUXEDO's key has changed"
install -Dm644 "$work/tuxedo" /etc/pki/rpm-gpg/RPM-GPG-KEY-tuxedo
cat > /etc/yum.repos.d/tuxedo.repo <<REPO
[tuxedo]
name=TUXEDO Computers
baseurl=$repo/x86_64/base
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-tuxedo
REPO

kernel=$(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n')
[[ -d /usr/lib/modules/$kernel ]] || fail "not one kernel: $kernel"
# dkms would like the newest kernel; it gets the headers of ours, from Fedora's archive if need be.
only=(--setopt=install_weak_deps=False --exclude=kernel --exclude=kernel-core '--exclude=kernel-modules*')
if ! dnf -y install "${only[@]}" "kernel-devel-$kernel" "kernel-devel-matched-$kernel"; then
    version=${kernel%%-*} release=${kernel#*-}
    koji=https://kojipkgs.fedoraproject.org/packages/kernel/$version/${release%.x86_64}/x86_64
    dnf -y install "${only[@]}" "$koji/kernel-devel-$kernel.rpm" "$koji/kernel-devel-matched-$kernel.rpm"
fi
dnf -y install "${only[@]}" dkms mokutil openssl
dnf -y install "${only[@]}" --setopt=tsflags=noscripts tuxedo-drivers
[[ $(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n') == "$kernel" ]] || fail "the kernel has changed"

# The signing key. Real builds bring it along as a secret, which never becomes part of the image.
# A test build makes one that is thrown away, and its public half takes the place of ours.
key=/run/secrets/MOK_KEY
cert=/usr/share/avola/keys/avola-mok.der
name="Avola Starhaven driver key"
if [[ ! -s $key ]]; then
    [[ ${REAL_BUILD:-0} == 0 ]] || fail "there is no key to sign the drivers with"
    name="Avola Starhaven TEST driver key"
    key=$work/mok.key
    mkdir -p "$(dirname "$cert")"
    openssl req -new -x509 -newkey rsa:2048 -noenc -days 30 -subj "/CN=$name/" -outform DER \
        -addext 'extendedKeyUsage=codeSigning,1.3.6.1.4.1.311.10.3.6' -keyout "$key" -out "$cert" 2>/dev/null
fi
[[ $(openssl pkey -in "$key" -pubout | sha256sum) == "$(openssl x509 -inform DER -in "$cert" -noout -pubkey | sha256sum)" ]] \
    || fail "the secret key and avola-mok.der do not belong together"
chmod 0644 "$cert"

mkdir -p /etc/dkms
settings=/etc/dkms/framework.conf
if [[ -f $settings ]]; then cp -a "$settings" "$work/framework.conf"; fi
printf 'mok_signing_key="%s"\nmok_certificate="%s"\n' "$key" "$cert" >> "$settings"
source=$(basename /usr/src/tuxedo-drivers-*)
version=${source#tuxedo-drivers-}
dkms add -m tuxedo-drivers -v "$version" || true
dkms build -m tuxedo-drivers -v "$version" -k "$kernel" || { cat "/var/lib/dkms/tuxedo-drivers/$version/build/make.log"; fail "the drivers do not compile"; }
dkms install -m tuxedo-drivers -v "$version" -k "$kernel" --force
depmod -a "$kernel"
if [[ -f $work/framework.conf ]]; then cp -a "$work/framework.conf" "$settings"; else rm -f "$settings"; fi

mapfile -t modules < <(find "/usr/lib/modules/$kernel/extra" -type f -name '*.ko*')
(( ${#modules[@]} > 10 )) || fail "only ${#modules[@]} driver modules"
for module in "${modules[@]}"; do
    [[ $(modinfo -F signer "$module") == "$name" ]] || fail "$module is not signed with our key"
done
for module in tuxedo_keyboard tuxedo_io uniwill_wmi; do
    modinfo -k "$kernel" "$module" >/dev/null || fail "driver $module is missing"
done
echo "TUXEDO drivers $version: ${#modules[@]} modules, signed by: $name"
rm -rf /var/lib/dkms

dnf -y install "${only[@]}" tuxedo-control-center
ln -sfn /opt/tuxedo-control-center/tuxedo-control-center /usr/bin/tuxedo-control-center
systemctl enable tccd.service tccd-sleep.service
# Its window opens from the app finder; it never starts by itself in the tray.
rm /etc/xdg/autostart/tuxedo-control-center-tray.desktop
# Only the headers: a normal removal would take the drivers along.
rpm -e --nodeps "kernel-devel-matched-$kernel" "kernel-devel-$kernel"
systemctl disable dkms.service 2>/dev/null || true
if grep -rlsI -e '-----BEGIN.*PRIVATE KEY-----' /etc /usr/share/avola /var/lib; then fail "a private key was left in the image"; fi
rm -rf "$work"

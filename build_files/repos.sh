#!/usr/bin/bash
# Package sources outside Fedora: RPM Fusion, Docker, Proton VPN. Each key is
# checked against the fingerprint its owner publishes.
set -euo pipefail
work=$(mktemp -d)
export GNUPGHOME=$work

key() {    # address, fingerprint, file
    curl -fsSL --retry 3 -o "$3" "$1"
    gpg --batch --show-keys --with-colons "$3" > "$work/key"
    grep -q "^fpr:::::::::$2:" "$work/key" || { echo "wrong key at $1" >&2; exit 1; }
    rpm --import "$3"
}

# Free and nonfree, not the "tainted" part: no libdvdcss in the image.
dnf -y install \
    https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-45.noarch.rpm \
    https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-45.noarch.rpm

key https://download.docker.com/linux/fedora/gpg 060A61C51B558A7F742B77AAC52FEB6B621E9F35 "$work/docker"
install -Dm644 "$work/docker" /etc/pki/rpm-gpg/RPM-GPG-KEY-docker-ce
cat > /etc/yum.repos.d/docker-ce.repo <<'REPO'
[docker-ce-stable]
name=Docker CE Stable - $basearch
baseurl=https://download.docker.com/linux/fedora/$releasever/$basearch/stable
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-docker-ce
REPO

proton=https://repo.protonvpn.com/fedora-45-stable
key "$proton/public_key.asc" D3AA11B3B1BFB96DF3CA26A2D59CE240EB3EE0B0 "$work/proton"
curl -fsSL --retry 3 -o "$work/proton.rpm" "$proton/protonvpn-stable-release/protonvpn-stable-release-1.0.5-1.noarch.rpm"
rpm -K "$work/proton.rpm" | tee "$work/check"
grep -qiE 'digests signatures OK|pgp.*ok' "$work/check"
dnf -y install "$work/proton.rpm"

# Sublime Text is installed into the home folder by avola-app, which checks it with this key.
key https://download.sublimetext.com/sublimehq-pub.gpg "$(sed -n 's/^SUBLIME_FPR=//p' /usr/bin/avola-app)" "$work/sublime"
mkdir -p /usr/share/avola/keys
gpg --batch --dearmor < "$work/sublime" > /usr/share/avola/keys/sublimehq-pub.gpg
chmod 0644 /usr/share/avola/keys/sublimehq-pub.gpg
rm -rf "$work"

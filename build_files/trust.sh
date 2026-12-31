#!/usr/bin/bash
# Updates: only images signed with Avola's key are taken. Runs inside build.sh.
set -euo pipefail
fail() { echo "BUILD CHECK FAILED: $*" >&2; exit 1; }
image=ghcr.io/markus-peter/avola-os-starhaven-tuxedo
key=/usr/share/avola/keys/avola-image.pub

if [[ ! -s $key ]]; then
    # A test build trusts a key nobody has, so it takes no updates at all.
    [[ ${REAL_BUILD:-0} == 0 ]] || fail "avola-image.pub is missing"
    mkdir -p "$(dirname "$key")"
    openssl ecparam -genkey -name prime256v1 -noout | openssl ec -pubout -out "$key" 2>/dev/null
fi
openssl pkey -pubin -in "$key" -noout || fail "avola-image.pub is not a key"
chmod 0644 "$key"

printf 'docker:\n  %s:\n    use-sigstore-attachments: true\n' "$image" > /etc/containers/registries.d/avola.yaml
# bootc asks for a strict default, so "reject" is the default and everything else is opened by
# name: containers from other places work as usual.
policy=/etc/containers/policy.json
if [[ ! -f $policy ]]; then cp /usr/share/containers/policy.json "$policy"; fi
jq --arg image "$image" --arg key "$key" '
    .default = [{"type": "reject"}]
    | .transports.docker[$image] = [{"type": "sigstoreSigned", "keyPath": $key, "signedIdentity": {"type": "matchRepository"}}]
    | reduce ("docker", "docker-daemon", "containers-storage", "oci", "oci-archive", "docker-archive", "dir", "sif", "tarball") as $t
        (.; .transports[$t] = ({"": [{"type": "insecureAcceptAnything"}]} + (.transports[$t] // {})))' "$policy" > /tmp/policy
install -m 0644 /tmp/policy "$policy"
rm /tmp/policy
jq -e --arg image "$image" '.default[0].type == "reject" and .transports.docker[$image][0].type == "sigstoreSigned"
    and .transports.docker[""][0].type == "insecureAcceptAnything"' "$policy" >/dev/null || fail "the rules for updates are wrong"
# Another public image must still come in.
skopeo copy -q --retry-times 3 docker://quay.io/libpod/busybox:latest dir:/tmp/other-image
rm -rf /tmp/other-image

# Updates are fetched in the background and wait for the next start you choose; nothing restarts by itself.
sed -i -E 's/^#?AutomaticUpdatePolicy=.*/AutomaticUpdatePolicy=stage/' /etc/rpm-ostreed.conf
grep -qx 'AutomaticUpdatePolicy=stage' /etc/rpm-ostreed.conf || fail "automatic updates are not set up"
systemctl enable rpm-ostreed-automatic.timer
systemctl disable bootc-fetch-apply-updates.timer 2>/dev/null || true

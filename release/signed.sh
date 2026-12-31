# Used by build.yml and promote.yml: copies images with their signatures, and only takes
# Avola's own when they carry a signature that fits system_files/usr/share/avola/keys/avola-image.pub.
: "${IMAGE:?}"
work=$(mktemp -d)
mkdir "$work/registries.d"
printf 'docker:\n  %s:\n    use-sigstore-attachments: true\n' "$IMAGE" > "$work/registries.d/avola.yaml"
jq -n --arg image "$IMAGE" --arg key "$PWD/system_files/usr/share/avola/keys/avola-image.pub" '{
    default: [{type: "reject"}],
    transports: {
        docker: {($image): [{type: "sigstoreSigned", keyPath: $key, signedIdentity: {type: "matchRepository"}}]},
        "oci-archive": {"": [{type: "insecureAcceptAnything"}]}}}' > "$work/policy.json"

signed() { local verb=$1; shift; skopeo --registries.d "$work/registries.d" --policy "$work/policy.json" "$verb" -q --preserve-digests "$@"; }
move() {    # <digest> <channel>
    signed copy --retry-times 5 "docker://$IMAGE@$1" "docker://$IMAGE:$2"
    [[ $(skopeo inspect --format '{{.Digest}}' "docker://$IMAGE:$2") == "$1" ]] || { echo "::error::$2 is another image"; return 1; }
}

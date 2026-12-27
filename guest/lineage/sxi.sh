#!/bin/sh
set -eu
usage() {
    echo "usage: sxi.sh IMAGES VERSION SEQUENCE OUT --launcher FILE --root ROOT.pub --key SIGNING.key --certs CERTS [--part-size BYTES]" >&2
    exit 2
}
[ $# -ge 4 ] || usage
images=$1
version=$2
sequence=$3
out=$4
shift 4
launcher=
root=
key=
certs=
part_size=2000000000
while [ $# -gt 0 ]; do
    case $1 in
        --launcher) [ $# -ge 2 ] || usage; launcher=$2; shift 2 ;;
        --root) [ $# -ge 2 ] || usage; root=$2; shift 2 ;;
        --key) [ $# -ge 2 ] || usage; key=$2; shift 2 ;;
        --certs) [ $# -ge 2 ] || usage; certs=$2; shift 2 ;;
        --part-size) [ $# -ge 2 ] || usage; part_size=$2; shift 2 ;;
        *) usage ;;
    esac
done
[ -n "$launcher" ] && [ -n "$root" ] && [ -n "$key" ] && [ -n "$certs" ] || usage
id=dev.sinty.android
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/var/tmp}/android-sxi.XXXXXX")
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT
payload=$work/payload
mkdir -p "$out"
sh "$here/payload.sh" "$images" "$payload" "$launcher"
cat > "$work/spec.json" <<EOF
{
  "id": "$id",
  "name": "Android",
  "version": "$version",
  "sequence": $sequence,
  "entries": [{"arch": "amd64", "image": "Images/amd64/main", "personality": "linux"}],
  "state_schema": 1
}
EOF

sxi build -spec "$work/spec.json" -payload "$payload" -root "$root" -key "$key" -certs "$certs" -o "$work/Android.sxi"
rm -rf "$payload"
image=$out/$id-$sequence.sxi
sxi pack -roots "$(dirname "$root")" -o "$image" "$work/Android.sxi" > "$out/$id-$sequence.json"
if [ "$(stat -c %s "$image")" -gt "$part_size" ]; then
    split -b "$part_size" -d -a 1 "$image" "$image.part"
    rm "$image"
fi
ls "$image"*

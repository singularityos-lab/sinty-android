#!/bin/sh
set -eu
usage() {
    echo "usage: sxi.sh IMAGES VERSION SEQUENCE OUT --root ROOT.pub --key SIGNING.key --certs CERTS [--part-size BYTES]" >&2
    exit 2
}
[ $# -ge 4 ] || usage
images=$1
version=$2
sequence=$3
out=$4
shift 4
root=
key=
certs=
part_size=2000000000
while [ $# -gt 0 ]; do
    case $1 in
        --root) [ $# -ge 2 ] || usage; root=$2; shift 2 ;;
        --key) [ $# -ge 2 ] || usage; key=$2; shift 2 ;;
        --certs) [ $# -ge 2 ] || usage; certs=$2; shift 2 ;;
        --part-size) [ $# -ge 2 ] || usage; part_size=$2; shift 2 ;;
        *) usage ;;
    esac
done
[ -n "$root" ] && [ -n "$key" ] && [ -n "$certs" ] || usage
for file in kernel initrd.img system.disk; do
    [ -f "$images/$file" ] || { echo "$images/$file is missing" >&2; exit 1; }
done

id=dev.sinty.android
work=$(mktemp -d "${TMPDIR:-/var/tmp}/android-sxi.XXXXXX")
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT
payload=$work/payload
machines=$payload/share/singularity/machines
mkdir -p "$machines/android" "$payload/Images/amd64" "$out"
cp --sparse=always "$images/kernel" "$images/initrd.img" "$images/system.disk" "$machines/android/"
cat > "$machines/android.machine" <<EOF
[Machine]
Kernel=android/kernel
Initrd=android/initrd.img
Disk=android/system.disk
Memory=4096
Width=1280
Height=800
PixelOrder=xbgr
Input=true
CommandLine=console=ttyS0 printk.devkmsg=on loop.max_part=7 androidboot.hardware=virtio androidboot.fstab_suffix=sinty androidboot.boot_devices=any androidboot.gpu=vkms androidboot.graphics=swiftshader androidboot.verifiedbootstate=orange androidboot.hypervisor.version=1 androidboot.hypervisor.vm.supported=1 androidboot.hypervisor.protected_vm.supported=0 androidboot.lcd_density=160
EOF
cat > "$payload/Images/amd64/main" <<'EOF'
#!/bin/sh
exec sinty-windows --start
EOF
chmod 0755 "$payload/Images/amd64/main"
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

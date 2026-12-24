#!/bin/sh
set -eu
if [ $# -ne 2 ]; then
    echo "usage: payload.sh IMAGES PAYLOAD" >&2
    exit 2
fi
images=$1
payload=$2
for file in kernel initrd.img system.disk; do
    [ -f "$images/$file" ] || { echo "$images/$file is missing" >&2; exit 1; }
done

machines=$payload/share/singularity/machines
mkdir -p "$machines/android" "$payload/Images/amd64"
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
Gpu=true
GpuCommandLine=androidboot.gpu=virtio_gpu androidboot.graphics=mesa
SoftwareCommandLine=androidboot.gpu=vkms androidboot.graphics=swiftshader
CommandLine=quiet loglevel=1 loop.max_part=7 androidboot.hardware=virtio androidboot.fstab_suffix=sinty androidboot.boot_devices=any androidboot.verifiedbootstate=orange androidboot.hypervisor.version=1 androidboot.hypervisor.vm.supported=1 androidboot.hypervisor.protected_vm.supported=0 androidboot.lcd_density=160
EOF
cat > "$payload/Images/amd64/main" <<'EOF'
#!/bin/sh
[ $# -eq 0 ] || exec sinty-windows --install "$1"
exec sinty-windows --start
EOF
chmod 0755 "$payload/Images/amd64/main"
mkdir -p "$payload/share/applications"
cat > "$payload/share/applications/dev.sinty.android.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Android
Comment=Run Android apps in their own windows
Exec=main %f
MimeType=application/vnd.android.package-archive;
Terminal=false
EOF

# Sinty Android

Android apps on Sinty OS. A LineageOS guest runs in a microVM of
[Sinty Virtualization](https://github.com/singularityos-lab/sinty-virtualization),
and each app it shows becomes a window of the desktop.

## Contents

- `sinty-windows`: the desktop side. Opens a window for each display the
  guest gives an app, installs APK files, lists the guest's apps.
- `sinty-apk`: reads the name, label and icon of an APK.
- `sinty-tasks`: runs in the guest. Puts each app on its own display, follows
  the host's theme and pointer, installs packages, answers state dumps.
- `sinty-composer`: the guest's graphics composer HAL.
- `sinty-gpu`: carries the guest's Vulkan clients to the host renderer.
- `sinty-overlay`: builds the resource overlays the guest image needs.
- `androidpackage`, `apksign`: APK reading and v2 signing.
- `guest/lineage`: adapts a LineageOS image to the microVM.

## Guests

### Android-x86

Extract `kernel`, `initrd.img`, `ramdisk.img` and `system.sfs` from the
Android-x86 9.0-r2 x86_64 ISO into a directory. APK files in its `apps/`
subdirectory are copied to `/data/local/tmp` in the guest at boot, ready for
`pm install`. `system.sfs` is the first disk; DATA is the second, formatted as
ext4 on first boot and mounted as `/data` with discard.

```sh
guest/android-x86/run.sh sinty-virtualization IMAGES DATA
```

### LineageOS

IMAGES holds `kernel` (a guest kernel built with `board/vm` of the OS
repository), `initrd.img` and `system.disk`, the partitioned disk with the
system, system_ext, product, vendor, odm, vendor_dlkm and system_dlkm
partitions. `guest/lineage/adapt.sh IMAGES` labels the microVM's NVMe block
devices in the vendor file contexts, stops the vendor module loader, since
the guest kernel has no modules, and withdraws the Bluetooth features the
microVM does not provide. Run it once. DATA is the second disk, holding
metadata and userdata.

`sinty-composer` is the guest's display composer, an
`android.hardware.graphics.composer3` service. It puts each layer that fits
on a plane of the Sinty display device, which the monitor blends, and leaves
the rest to SurfaceFlinger. Given its binary with `--composer`, `adapt.sh`
installs it in place of the vendor composer.

`sinty-tasks` connects Android's tasks to host windows. It reports each task
that opens, comes forward or closes over the display's task channel, and
launches each app the monitor asks for on a display of its own. Given its
binary with `--tasks`, `adapt.sh` installs it in system_ext with its SELinux
policy. The Sinty display has a head for every app: the composer shows head n
as Android display n, plugged in when the app opens and unplugged when its
last task closes, and each head has its own touchscreen. With `--window` the
monitor opens a window for each head; with `--heads` it passes the heads to
`sinty-windows`. Both guest binaries are linked statically, since the guest
has no glibc.

`--graphics SOCKET` adds the Sinty pipe, a PCI device whose sixteen channels
reach the Vulkan renderer listening on the Unix socket SOCKET, such as
virglrenderer's `virgl_test_server --venus`. Memory the renderer hands out is
placed in the device's second BAR and reaches guest programs as dma-bufs, so
it is never copied. The guest kernel needs `CONFIG_SINTY_PIPE`. `sinty-gpu`
is the guest's end: it listens on `/dev/socket/sinty_gpu`, where Mesa's
Venus driver connects with its vtest transport, and carries each client over
a channel of its own. Given its binary with `--gpu`, `adapt.sh` installs it
with its SELinux policy and points Mesa at the socket. `sinty-gpu --probe`
checks the whole path from inside the guest: it creates a renderer, a Venus
context and a mappable blob, then writes the blob and reads it back.

An app's head shows that app alone, without the status bar or the taskbar.
The composer reports every head as a built-in panel, and Android keeps a
built-in panel to its own content once the framework is told that local
displays do not mirror the screen. Android's desktop mode, which the product
overlay of LineageOS turns on, draws a title bar of its own on every window.
Given `sinty-overlay` with `--overlay`, `adapt.sh` builds a static overlay that
settles both and installs it in the product partition, above the one from
LineageOS. `sinty-overlay` signs it
with the key in the file given with `--key`, making one there the first
time; keep that file private and reuse it, since Android takes an update of
a preinstalled package only when the same key signs it. `SintyHeads.apk` is
that overlay already signed; `--heads` installs it without the key.

```sh
guest/lineage/adapt.sh IMAGES [--composer COMPOSER] [--tasks TASKS]
    [--overlay build/sinty-overlay --key KEY | --heads SintyHeads.apk]
guest/lineage/run.sh sinty-virtualization IMAGES DATA
```

### App windows


`sinty-windows SOCKET` connects to a monitor started with `--heads SOCKET` and
opens a Sinty window for every app; the records are described in the
Sinty Virtualization README.

When the host has `/dev/udmabuf`, the window shows the app's own buffers:
the monitor turns each guest buffer into a dma-buf, sends it once with an id,
and for every commit sends the planes of the head, bottom first, by id and
position. The window answers when it shows a commit and no longer reads the
buffers of the one before; only then does the guest's commit complete, so the
guest never draws into a buffer the window still shows. Without
`/dev/udmabuf` the monitor draws each head into a memory file with two
frames and says which frame to show.

The window sends back pointer, wheel and key input, and asks to close the app
when it is closed.

The guest's task bridge watches the apps the user installs and sends each
one's package, label and icon; the monitor passes the list to `sinty-windows`
in a memory file. `sinty-windows` keeps a desktop entry and an icon for every
app in the user's data directory, removing them when the app goes, so the
apps start from the launcher like any other. `sinty-windows --launch PACKAGE`
asks the running instance to start an app in a window of its own.

When no guest is running, `--launch`, `--install` and `--start` start the
machine described as `android` with libsingularity's `GuestMachine`, wait for
its heads and then do what was asked. Without such a description they tell the
user that Android is not installed, and drop the app entries.

Once no Android window, install dialog or recording has been open for five
minutes, `sinty-windows` asks the guest to turn itself off. `sinty-tasks`
restarts Android through its power manager, so apps close and the disks are
unmounted the way a phone does it, and the monitor ends when the guest
restarts. A guest still running a minute later is stopped. Opening an app
starts it again.

`sinty-windows --install FILE`, which Android packages open with, reads the
package's name and icon with `sinty-apk` and asks the user to confirm. The
monitor copies the package into the partition `sinty_inbox` of a third NVMe
namespace that the guest can only read, backed by a memory file whose pages
are given back once the install ends, and the task bridge installs it from there through the package
manager. The dialog shows Android's error when the install fails.

Resizing a window resizes the guest's display behind it: the guest's display
driver reads the new size and Android reconnects the display with the new
mode, keeping the app on it.

The guest hears the host's microphone only after the user allows it. When an
app starts recording, `sinty-windows` asks once and keeps the answer in the
permission store, where the Privacy page of Settings shows it and can change
it at any time; until then, and whenever the program is not running, the
guest records silence.

### Distribution

Android reaches users as the SXI application `dev.sinty.android`.
`guest/lineage/sxi.sh IMAGES VERSION SEQUENCE OUT` puts an adapted image in
`share/singularity/machines/android/`, describes the machine in
`share/singularity/machines/android.machine`, signs the bundle and packs it.
The bundle starts with the program given by `--launcher`, the build of
`sinty-guest`, which hands over to `sinty-windows`.
An image larger than `--part-size` is split, and its pieces are listed in the
index as the release's `parts`. The machine keeps its data disk in
`sinty-virtualization/android` of the user's data directory; the monitor makes
it on first start with empty metadata and userdata partitions, which Android
formats.

## Building

Build a workspace member with `foundation build <member>`. The desktop client
uses SIT and `sinty.remote`. Its previous Meson project is available in
`legacy/sinty-windows`.

## License

GPL-3.0-only. See [LICENSE](LICENSE).

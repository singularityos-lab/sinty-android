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

## Building

The Foundation members build with `foundation build <member>`; `sinty-windows`
builds with Meson against libsingularity.

## License

GPL-3.0-only. See [LICENSE](LICENSE).

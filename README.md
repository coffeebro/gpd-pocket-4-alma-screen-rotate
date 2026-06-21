# GPD Pocket 4 AlmaLinux Screen Rotation

Setup notes and helper scripts for getting the GPD Pocket 4 display orientation
working cleanly on AlmaLinux.

This covers two separate problems:

- The built-in portrait-native panel can boot sideways before the desktop starts.
- GNOME auto-rotation needs the Pocket 4's `MXC6655` accelerometer exposed as an
  IIO sensor.

Tested on:

- GPD Pocket 4 / `G1628-04`
- AlmaLinux 10.2
- Linux `6.12.0-211.22.1.el10_2.x86_64`
- GNOME on Wayland
- GDM login screen

## What The Scripts Do

```text
scripts/
├── gpd-pocket4-landscape-boot.sh  # boot, console, Plymouth, and GDM rotation
├── gpd-pocket4-auto-rotate.sh     # MXC6655 accelerometer support through DKMS
├── gpd-pocket4-resume-rotate-guard.sh
│                                   # refresh sensor stack and display transform
│                                   # after resume
├── check.sh                       # repository sanity checks
└── bootstrap.sh                   # placeholder for future setup
```

## Boot In Landscape

First, log into GNOME and set the internal display the way you want it. On the
Pocket 4 tested here, the internal panel is portrait-native `1600x2560`, and the
working GNOME layout uses:

- connector: `eDP-1`
- rotation: `right`
- scale: `2`

Then run:

```sh
sudo ./scripts/gpd-pocket4-landscape-boot.sh
```

The script:

- adds `fbcon=rotate:1`
- adds `video=eDP-1:panel_orientation=right_side_up`
- updates existing kernel entries with `grubby`
- updates `/etc/kernel/cmdline` for future kernels
- updates `/etc/default/grub`
- copies your current GNOME `monitors.xml` into GDM's config so the login screen
  matches your session
- normalizes stale `1600x2560` plus `right` rotation monitor configs to the
  post-kernel-hint `2560x1600` landscape mode

Reboot after running it:

```sh
sudo reboot
```

You can verify the kernel argument after reboot with:

```sh
cat /proc/cmdline
```

Look for:

```text
fbcon=rotate:1 video=eDP-1:panel_orientation=right_side_up
```

## Enable Auto-Rotation

The Pocket 4 tested here exposes its accelerometer as ACPI device `MXC6655:00`.
AlmaLinux 10.2's current kernel sees the device, but the kernel config has
`CONFIG_MXC4005` disabled. Without that driver, no `/sys/bus/iio/devices/*`
accelerometer appears, and `iio-sensor-proxy` cannot report orientation to GNOME.

Install the build/runtime prerequisites:

```sh
sudo dnf install dkms kernel-devel-matched gcc make curl iio-sensor-proxy
```

Then run:

```sh
sudo ./scripts/gpd-pocket4-auto-rotate.sh
```

The script:

- fetches the upstream Linux `mxc4005` driver source matching the running
  kernel's major/minor release
- registers it as DKMS module `mxc4005/0.1`
- builds and installs it for the running kernel
- adds `mxc4005` to `/etc/modules-load.d/gpd-pocket4-auto-rotate.conf`
- reloads the module
- restarts `iio-sensor-proxy`

DKMS installs a kernel-install hook, so future AlmaLinux kernel installs should
automatically rebuild the module as long as matching kernel development files are
available.

## Refresh Rotation After Resume

If rotation stops working after suspend/resume, install the resume guard:

```sh
sudo ./scripts/gpd-pocket4-resume-rotate-guard.sh
```

By default, the installer configures the desktop user that invoked `sudo`. To
install it for another user:

```sh
sudo ./scripts/gpd-pocket4-resume-rotate-guard.sh --user your-user
```

The root hook is installed at `/usr/lib/systemd/system-sleep/gpd-pocket4-rotation`,
which is the systemd sleep hook path used by AlmaLinux 10. It runs after resume
and refreshes the sensor side of the stack:

- ensures `mxc4005` is loaded
- retriggers IIO udev devices
- restarts `iio-sensor-proxy`

The installer also enables a per-user systemd service,
`gpd-pocket4-rotation-resume.service`. That service listens for logind's
resume signal after the GNOME session is awake, then runs a small Mutter helper.
The helper:

- reads the current `iio-sensor-proxy` accelerometer orientation
- honors the `screen-rotate@shyzus.github.io` extension's invert and offset
  settings when that extension is installed
- reads Mutter's current monitor serial and mode dynamically
- applies the matching transform only if the built-in display is stale

This avoids toggling GNOME Shell extensions and avoids talking to the GNOME
session from a root sleep hook while the user session is frozen.

Check the user service:

```sh
systemctl --user status gpd-pocket4-rotation-resume.service
```

Check recent logs:

```sh
journalctl --user -u gpd-pocket4-rotation-resume.service -b --no-pager
journalctl -t gpd-pocket4-rotation -b --no-pager
```

## Verify Auto-Rotation

Check DKMS:

```sh
dkms status -m mxc4005 -v 0.1
```

Expected shape:

```text
mxc4005/0.1, <kernel>, x86_64: installed
```

Check the IIO device:

```sh
cat /sys/bus/iio/devices/iio:device*/name
```

Expected:

```text
mxc4005
```

Check `iio-sensor-proxy`:

```sh
monitor-sensor --accel
```

Expected shape:

```text
=== Has accelerometer (orientation: normal)
```

If you use the GNOME extension `screen-rotate@shyzus.github.io`, disable and
re-enable it after the first driver install, or log out and back in.

## Notes

- The module is out-of-tree until AlmaLinux enables `CONFIG_MXC4005` or ships the
  driver in a package.
- Secure Boot was disabled on the tested machine. DKMS signs the module with its
  generated key, but Secure Boot systems may require enrolling that key.
- The helper intentionally prefers the distro kernel driver if it becomes
  available later.
- `iio-sensor-proxy` may log `Could not find trigger name associated with ...`.
  On the tested machine, polling still worked and GNOME received orientation.

## Repository Checks

Run:

```sh
./scripts/check.sh
```

This verifies the expected files exist and all shell scripts parse with `sh -n`.

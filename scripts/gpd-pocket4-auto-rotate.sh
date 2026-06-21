#!/usr/bin/env sh
set -eu

driver=mxc4005
module_version=0.1
kernel_release=${KERNEL_RELEASE:-$(uname -r)}
kernel_build_dir=${KERNEL_BUILD_DIR:-/usr/src/kernels/$kernel_release}
modules_load_file=/etc/modules-load.d/gpd-pocket4-auto-rotate.conf
linux_tag=${LINUX_TAG:-v$(printf '%s\n' "$kernel_release" | awk -F. '{ print $1 "." $2 }')}
source_url=${MXC4005_SOURCE_URL:-https://raw.githubusercontent.com/torvalds/linux/$linux_tag/drivers/iio/accel/mxc4005.c}
source_dir=${SOURCE_DIR:-/usr/src/$driver-$module_version}

usage() {
  cat <<'EOF'
Usage: sudo ./scripts/gpd-pocket4-auto-rotate.sh

Registers the Linux mxc4005 IIO accelerometer driver with DKMS when the running
kernel does not ship it, then loads it for the GPD Pocket 4 MXC6655 sensor.
DKMS rebuilds the module automatically when new kernels are installed.

Environment overrides:
  KERNEL_RELEASE=...       Kernel release to build for; defaults to uname -r.
  KERNEL_BUILD_DIR=...     Kernel build directory.
  LINUX_TAG=...            Upstream Linux tag to fetch; defaults to v<major>.<minor>.
  MXC4005_SOURCE_URL=...   Full URL for mxc4005.c.
  SOURCE_DIR=...           DKMS source directory.
  FORCE_BUILD=1            Re-register and rebuild the DKMS module.
EOF
}

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    printf '%s\n' "Missing required command: $1" >&2
    exit 1
  fi
}

require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    printf '%s\n' "This script installs a kernel module; run it with sudo." >&2
    exit 1
  fi
}

module_available() {
  modinfo -k "$kernel_release" "$driver" >/dev/null 2>&1
}

kernel_ships_driver() {
  config=/boot/config-$kernel_release
  [ -f "$config" ] && grep -Eq '^CONFIG_MXC4005=[my]$' "$config"
}

dkms_installed_for_kernel() {
  dkms status -m "$driver" -v "$module_version" -k "$kernel_release" 2>/dev/null |
    grep -q "$kernel_release.*installed"
}

install_dkms_source() {
  [ -d "$kernel_build_dir" ] || {
    printf '%s\n' "Kernel build directory not found: $kernel_build_dir" >&2
    printf '%s\n' "Install kernel-devel for $kernel_release, then rerun this script." >&2
    exit 1
  }

  if [ "${FORCE_BUILD:-0}" = 1 ]; then
    dkms remove -m "$driver" -v "$module_version" --all >/dev/null 2>&1 || true
    rm -rf "$source_dir"
  fi

  mkdir -p "$source_dir"
  printf '%s\n' "Fetching $source_url"
  curl -fL "$source_url" -o "$source_dir/mxc4005.c"
  printf 'obj-m += mxc4005.o\n' > "$source_dir/Makefile"
  cat > "$source_dir/dkms.conf" <<EOF
PACKAGE_NAME="$driver"
PACKAGE_VERSION="$module_version"
BUILT_MODULE_NAME[0]="$driver"
DEST_MODULE_LOCATION[0]="/extra"
AUTOINSTALL="yes"
MAKE[0]="make -C /lib/modules/\${kernelver}/build M=\${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/build modules"
EOF
}

register_dkms_module() {
  if [ ! -e "/var/lib/dkms/$driver/$module_version/source" ]; then
    dkms add -m "$driver" -v "$module_version"
  fi

  dkms build -m "$driver" -v "$module_version" -k "$kernel_release" --force
  dkms install -m "$driver" -v "$module_version" -k "$kernel_release" --force
}

install_modules_load_entry() {
  printf '%s\n' "$driver" > "$modules_load_file"
}

load_current_kernel_module() {
  if [ "$kernel_release" != "$(uname -r)" ]; then
    printf '%s\n' "Installed for $kernel_release; not loading because running kernel is $(uname -r)."
    return 0
  fi

  modprobe -r "$driver" >/dev/null 2>&1 || true
  modprobe "$driver"

  udevadm trigger --subsystem-match=iio >/dev/null 2>&1 || true
  systemctl restart iio-sensor-proxy.service >/dev/null 2>&1 || true
}

verify_current_kernel() {
  if [ "$kernel_release" != "$(uname -r)" ]; then
    return 0
  fi

  printf '%s\n' "Installed module:"
  modinfo "$driver" | sed -n '1,20p'

  printf '%s\n' "IIO devices:"
  for device in /sys/bus/iio/devices/iio:device*; do
    [ -e "$device" ] || continue
    printf '%s: ' "$device"
    cat "$device/name" 2>/dev/null || printf '%s\n' "unknown"
  done

  if command -v gdbus >/dev/null 2>&1; then
    printf '%s\n' "Sensor proxy:"
    gdbus call --system \
      --dest net.hadess.SensorProxy \
      --object-path /net/hadess/SensorProxy \
      --method org.freedesktop.DBus.Properties.GetAll \
      net.hadess.SensorProxy 2>/dev/null || true
  fi
}

main() {
  case "${1:-}" in
    -h|--help)
      usage
      exit 0
      ;;
    "")
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac

  require_root
  require_command curl
  require_command dkms
  require_command make
  require_command modinfo
  require_command modprobe
  require_command udevadm

  if kernel_ships_driver && module_available && [ "${FORCE_BUILD:-0}" != 1 ]; then
    printf '%s\n' "The distro kernel already provides mxc4005 for $kernel_release."
  elif dkms_installed_for_kernel && module_available && [ "${FORCE_BUILD:-0}" != 1 ]; then
    printf '%s\n' "DKMS already provides mxc4005 for $kernel_release."
  else
    install_dkms_source
    register_dkms_module
  fi

  install_modules_load_entry
  load_current_kernel_module
  verify_current_kernel

  printf '%s\n' "GPD Pocket 4 auto-rotation sensor support is configured."
}

main "$@"

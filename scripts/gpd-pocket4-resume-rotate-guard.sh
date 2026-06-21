#!/usr/bin/env sh
set -eu

hook_path=/etc/systemd/system-sleep/gpd-pocket4-rotation

usage() {
  cat <<'EOF'
Usage: sudo ./scripts/gpd-pocket4-resume-rotate-guard.sh

Installs a conservative systemd sleep hook for the GPD Pocket 4 rotation stack.
On resume, the hook reloads the mxc4005 sensor module if needed, retriggers IIO
udev devices, and restarts iio-sensor-proxy.

It intentionally does not call GNOME Shell, Mutter, or any display-changing API.
EOF
}

require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    printf '%s\n' "This script installs a systemd sleep hook; run it with sudo." >&2
    exit 1
  fi
}

install_hook() {
  install -d -m 0755 /etc/systemd/system-sleep
  cat > "$hook_path" <<'EOF'
#!/usr/bin/env sh

case "$1/$2" in
  post/suspend|post/hibernate|post/hybrid-sleep|post/suspend-then-hibernate)
    /usr/bin/logger -t gpd-pocket4-rotation "refreshing rotation sensor stack after $2"
    /usr/sbin/modprobe mxc4005 >/dev/null 2>&1 || true
    /usr/bin/udevadm trigger --subsystem-match=iio >/dev/null 2>&1 || true
    /usr/bin/systemctl restart iio-sensor-proxy.service >/dev/null 2>&1 || true
    ;;
esac
EOF
  chmod 0755 "$hook_path"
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
  install_hook
  printf '%s\n' "Installed $hook_path"
}

main "$@"

#!/usr/bin/env sh
set -eu

system_hook_path=/usr/lib/systemd/system-sleep/gpd-pocket4-rotation
legacy_hook_path=/etc/systemd/system-sleep/gpd-pocket4-rotation
restore_path=/usr/local/libexec/gpd-pocket4-rotation-restore
watch_path=/usr/local/libexec/gpd-pocket4-rotation-watch
unit_name=gpd-pocket4-rotation-resume.service
target_user=${SUDO_USER:-}
target_home=
target_uid=
target_group=

usage() {
  cat <<'EOF'
Usage: sudo ./scripts/gpd-pocket4-resume-rotate-guard.sh [--user USER]

Installs the GPD Pocket 4 resume rotation guard.

The root systemd sleep hook refreshes the sensor stack after resume. A per-user
systemd service then waits for logind's resume signal and asks Mutter to reapply
the current sensor-derived transform only when the session display is stale.
EOF
}

require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    printf '%s\n' "This script installs a systemd sleep hook; run it with sudo." >&2
    exit 1
  fi
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      --user)
        if [ "$#" -lt 2 ]; then
          usage >&2
          exit 2
        fi
        target_user=$2
        shift 2
        ;;
      *)
        usage >&2
        exit 2
        ;;
    esac
  done
}

resolve_target_user() {
  if [ -z "$target_user" ] || [ "$target_user" = root ]; then
    target_user=$(logname 2>/dev/null || true)
  fi

  if [ -z "$target_user" ] || [ "$target_user" = root ]; then
    printf '%s\n' "Could not determine the desktop user; rerun with --user USER." >&2
    exit 1
  fi

  target_home=$(getent passwd "$target_user" | awk -F: '{print $6}')
  if [ -z "$target_home" ] || [ ! -d "$target_home" ]; then
    printf '%s\n' "Could not find a home directory for user '$target_user'." >&2
    exit 1
  fi

  target_uid=$(id -u "$target_user")
  target_group=$(id -gn "$target_user")
}

run_user_systemctl() {
  runuser -u "$target_user" -- env \
    XDG_RUNTIME_DIR="/run/user/$target_uid" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$target_uid/bus" \
    systemctl --user "$@"
}

install_sensor_hook() {
  install -d -m 0755 /usr/lib/systemd/system-sleep
  cat > "$system_hook_path" <<'EOF'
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
  chmod 0755 "$system_hook_path"

  if [ -f "$legacy_hook_path" ] &&
     grep -q "refreshing rotation sensor stack after" "$legacy_hook_path"; then
    rm -f "$legacy_hook_path"
  fi
}

install_restore_helper() {
  install -d -m 0755 /usr/local/libexec
  cat > "$restore_path" <<'EOF'
#!/usr/bin/gjs

const { Gio, GLib } = imports.gi;

const SENSOR_DEST = 'net.hadess.SensorProxy';
const SENSOR_PATH = '/net/hadess/SensorProxy';
const SENSOR_IFACE = 'net.hadess.SensorProxy';
const MUTTER_DEST = 'org.gnome.Mutter.DisplayConfig';
const MUTTER_PATH = '/org/gnome/Mutter/DisplayConfig';
const MUTTER_IFACE = 'org.gnome.Mutter.DisplayConfig';
const SETTINGS_SCHEMA = 'org.gnome.shell.extensions.screen-rotate';
const EXTENSION_UUID = 'screen-rotate@shyzus.github.io';
const APPLY_TEMPORARY = 1;

const ORIENTATION = Object.freeze({
  'normal': 0,
  'left-up': 1,
  'bottom-up': 2,
  'right-up': 3,
});

function call(bus, dest, path, iface, method, params, returnType, timeoutMs = 5000) {
  return bus.call_sync(
    dest,
    path,
    iface,
    method,
    params,
    returnType ? new GLib.VariantType(returnType) : null,
    Gio.DBusCallFlags.NONE,
    timeoutMs,
    null
  );
}

function readSensorOrientationValue() {
  try {
    call(Gio.DBus.system, SENSOR_DEST, SENSOR_PATH, SENSOR_IFACE,
      'ClaimAccelerometer', null, null, 1000);
  } catch (_err) {
    // The extension may already own the claim; reading the property is enough.
  }

  const reply = call(
    Gio.DBus.system,
    SENSOR_DEST,
    SENSOR_PATH,
    'org.freedesktop.DBus.Properties',
    'Get',
    new GLib.Variant('(ss)', [SENSOR_IFACE, 'AccelerometerOrientation']),
    '(v)',
    2000
  );
  const orientation = reply.deep_unpack()[0].deep_unpack();

  return orientation;
}

function readSensorOrientation() {
  let lastValue = 'unknown';

  for (let attempt = 0; attempt < 20; attempt++) {
    try {
      const orientation = readSensorOrientationValue();
      if (orientation in ORIENTATION)
        return orientation;
      lastValue = orientation;
    } catch (err) {
      lastValue = err.message;
    }

    GLib.usleep(500000);
  }

  throw new Error(`accelerometer orientation did not settle; last value: ${lastValue}`);
}

function schemaDirs() {
  const dirs = [
    GLib.build_filenamev([
      GLib.get_home_dir(),
      '.local',
      'share',
      'gnome-shell',
      'extensions',
      EXTENSION_UUID,
      'schemas',
    ]),
    GLib.build_filenamev([
      '/usr',
      'share',
      'gnome-shell',
      'extensions',
      EXTENSION_UUID,
      'schemas',
    ]),
  ];

  const dataDirs = (GLib.getenv('XDG_DATA_DIRS') || '').split(':').filter(Boolean);
  for (const dataDir of dataDirs) {
    dirs.push(GLib.build_filenamev([
      dataDir,
      'gnome-shell',
      'extensions',
      EXTENSION_UUID,
      'schemas',
    ]));
  }

  return dirs;
}

function loadSettings() {
  const defaultSource = Gio.SettingsSchemaSource.get_default();

  for (const dir of schemaDirs()) {
    if (!GLib.file_test(dir, GLib.FileTest.IS_DIR))
      continue;

    try {
      const source = Gio.SettingsSchemaSource.new_from_directory(dir, defaultSource, false);
      const schema = source.lookup(SETTINGS_SCHEMA, true);
      if (schema)
        return new Gio.Settings({ settings_schema: schema });
    } catch (_err) {
      continue;
    }
  }

  const schema = defaultSource ? defaultSource.lookup(SETTINGS_SCHEMA, true) : null;
  return schema ? new Gio.Settings({ settings_schema: schema }) : null;
}

function getBoolean(settings, key, fallback) {
  if (!settings)
    return fallback;
  try {
    return settings.get_boolean(key);
  } catch (_err) {
    return fallback;
  }
}

function getInt(settings, key, fallback) {
  if (!settings)
    return fallback;
  try {
    return settings.get_int(key);
  } catch (_err) {
    return fallback;
  }
}

function targetTransform(orientation, settings) {
  let target = ORIENTATION[orientation];

  if ((target === 0 || target === 2) &&
      getBoolean(settings, 'invert-horizontal-rotation-direction', false)) {
    target = target === 0 ? 2 : 0;
  }

  if ((target === 1 || target === 3) &&
      getBoolean(settings, 'invert-vertical-rotation-direction', false)) {
    target = target === 1 ? 3 : 1;
  }

  target = (target + getInt(settings, 'orientation-offset', 0)) % 4;
  return target < 0 ? target + 4 : target;
}

function connectorName(monitor) {
  return monitor[0][0];
}

function isBuiltin(monitor) {
  return Boolean(monitor[2]['is-builtin'] && monitor[2]['is-builtin'].deep_unpack());
}

function isUnderscanning(monitor) {
  return Boolean(monitor[2]['is-underscanning'] &&
    monitor[2]['is-underscanning'].deep_unpack());
}

function currentModeId(monitor) {
  for (const mode of monitor[1]) {
    if (mode[6]['is-current'] && mode[6]['is-current'].deep_unpack())
      return mode[0];
  }
  throw new Error(`could not find current mode for ${connectorName(monitor)}`);
}

function monitorForConnector(monitors, connector) {
  const monitor = monitors.find(candidate => connectorName(candidate) === connector);
  if (!monitor)
    throw new Error(`could not find monitor for connector ${connector}`);
  return monitor;
}

function targetConnector(monitors) {
  const builtin = monitors.find(isBuiltin);
  return connectorName(builtin || monitors[0]);
}

function logicalForConnector(logicalMonitors, connector) {
  return logicalMonitors.find(logical =>
    logical[5].some(monitorRef => monitorRef[0] === connector));
}

function restoreDisplay() {
  const orientation = readSensorOrientation();
  const settings = loadSettings();
  const target = targetTransform(orientation, settings);
  const state = call(
    Gio.DBus.session,
    MUTTER_DEST,
    MUTTER_PATH,
    MUTTER_IFACE,
    'GetCurrentState',
    null,
    null,
    5000
  ).deep_unpack();

  const [serial, monitors, logicalMonitors] = state;
  const connector = targetConnector(monitors);
  const logical = logicalForConnector(logicalMonitors, connector);
  if (!logical)
    throw new Error(`could not find logical monitor for connector ${connector}`);

  const current = logical[3];
  if (current === target) {
    print(`gpd-pocket4-rotation: ${connector} already at transform ${target} for ${orientation}`);
    return;
  }

  const logicalConfigs = logicalMonitors.map(logicalMonitor => {
    const containsTarget = logicalMonitor[5].some(monitorRef => monitorRef[0] === connector);
    const transform = containsTarget ? target : logicalMonitor[3];
    const monitorConfigs = logicalMonitor[5].map(monitorRef => {
      const monitor = monitorForConnector(monitors, monitorRef[0]);
      return [
        monitorRef[0],
        currentModeId(monitor),
        { 'enable_underscanning': new GLib.Variant('b', isUnderscanning(monitor)) },
      ];
    });

    return [
      logicalMonitor[0],
      logicalMonitor[1],
      logicalMonitor[2],
      transform,
      logicalMonitor[4],
      monitorConfigs,
    ];
  });

  const params = new GLib.Variant(
    '(uua(iiduba(ssa{sv}))a{sv})',
    [serial, APPLY_TEMPORARY, logicalConfigs, {}]
  );

  print(`gpd-pocket4-rotation: applying ${connector} transform ${target} for ${orientation}; previous ${current}`);
  call(
    Gio.DBus.session,
    MUTTER_DEST,
    MUTTER_PATH,
    MUTTER_IFACE,
    'ApplyMonitorsConfig',
    params,
    null,
    5000
  );
}

try {
  restoreDisplay();
} catch (err) {
  printerr(`gpd-pocket4-rotation: ${err.message}`);
  imports.system.exit(1);
}
EOF
  chmod 0755 "$restore_path"
}

install_watch_helper() {
  cat > "$watch_path" <<EOF
#!/usr/bin/env sh
set -eu

restore_path=$restore_path

restore_after_delay() {
  delay=\${1:-2}
  (
    sleep "\$delay"
    "\$restore_path" || true
  ) &
}

restore_after_delay 3

gdbus monitor --system --dest org.freedesktop.login1 --object-path /org/freedesktop/login1 |
while IFS= read -r line; do
  case "\$line" in
    *PrepareForSleep*false*)
      restore_after_delay 2
      ;;
  esac
done
EOF
  chmod 0755 "$watch_path"
}

install_user_service() {
  service_dir=$target_home/.config/systemd/user
  service_path=$service_dir/$unit_name

  install -d -o "$target_user" -g "$target_group" -m 0755 "$service_dir"
  cat > "$service_path" <<EOF
[Unit]
Description=GPD Pocket 4 rotation guard after resume
Documentation=https://github.com/coffeebro/gpd-pocket-4-alma-screen-rotate
After=graphical-session.target
PartOf=graphical-session.target

[Service]
Type=simple
ExecStart=$watch_path
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=default.target
EOF
  chown "$target_user:$target_group" "$service_path"
  chmod 0644 "$service_path"

  if [ -S "/run/user/$target_uid/bus" ]; then
    run_user_systemctl daemon-reload
    run_user_systemctl enable "$unit_name"
    run_user_systemctl restart "$unit_name"
  else
    printf '%s\n' "Installed $service_path"
    printf '%s\n' "User bus /run/user/$target_uid/bus is not available; enable it after login with:"
    printf '  %s\n' "systemctl --user enable --now $unit_name"
  fi
}

main() {
  parse_args "$@"
  require_root
  resolve_target_user
  install_sensor_hook
  install_restore_helper
  install_watch_helper
  install_user_service

  printf '%s\n' "Installed $system_hook_path"
  printf '%s\n' "Installed $restore_path"
  printf '%s\n' "Installed $watch_path"
  printf '%s\n' "Enabled $unit_name for $target_user"
}

main "$@"

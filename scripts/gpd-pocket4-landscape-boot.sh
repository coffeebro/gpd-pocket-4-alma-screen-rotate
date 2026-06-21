#!/usr/bin/env sh
set -eu

kernel_args='fbcon=rotate:1 video=eDP-1:panel_orientation=right_side_up'

usage() {
  cat <<'EOF'
Usage: sudo ./scripts/gpd-pocket4-landscape-boot.sh

Configures a GPD Pocket 4 on AlmaLinux/RHEL-style systems to use landscape
orientation before login:

- adds kernel args for framebuffer console and KMS panel orientation
- copies the current user's GNOME monitors.xml into GDM's config

Set MONITORS_XML=/path/to/monitors.xml to override the source monitor config.
EOF
}

backup_file() {
  path=$1
  [ -e "$path" ] || return 0

  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  cp -a "$path" "$path.bak.$stamp"
}

normalize_monitors_xml() {
  path=$1
  [ -f "$path" ] || return 0

  backup_file "$path"

  # After video=eDP-1:panel_orientation=right_side_up is active, Mutter exposes
  # the internal panel as 2560x1600. Older configs saved before that kernel
  # hint used 1600x2560 plus a right rotation transform, which Mutter can reject
  # after resume. Normalize those stale entries to the post-hint mode shape.
  perl -0pi -e '
    s/\n      <transform>\n        <rotation>right<\/rotation>\n        <flipped>no<\/flipped>\n      <\/transform>//g;
    s/<width>1600<\/width>\n          <height>2560<\/height>/<width>2560<\/width>\n          <height>1600<\/height>/g;
  ' "$path"
}

append_args_to_cmdline_file() {
  path=$1
  [ -f "$path" ] || return 0

  backup_file "$path"
  cmdline=$(tr '\n' ' ' < "$path" | sed 's/[[:space:]]*$//')

  for arg in $kernel_args; do
    case " $cmdline " in
      *" $arg "*) ;;
      *) cmdline="${cmdline:+$cmdline }$arg" ;;
    esac
  done

  printf '%s\n' "$cmdline" > "$path"
}

append_args_to_grub_default() {
  path=/etc/default/grub
  [ -f "$path" ] || return 0

  backup_file "$path"
  tmp=$(mktemp)

  while IFS= read -r line; do
    case "$line" in
      GRUB_CMDLINE_LINUX=*)
        value=${line#GRUB_CMDLINE_LINUX=}
        value=${value#\"}
        value=${value%\"}

        for arg in $kernel_args; do
          case " $value " in
            *" $arg "*) ;;
            *) value="${value:+$value }$arg" ;;
          esac
        done

        printf 'GRUB_CMDLINE_LINUX="%s"\n' "$value"
        ;;
      *)
        printf '%s\n' "$line"
        ;;
    esac
  done < "$path" > "$tmp"

  cat "$tmp" > "$path"
  rm -f "$tmp"
}

source_monitors_xml() {
  if [ -n "${MONITORS_XML:-}" ]; then
    printf '%s\n' "$MONITORS_XML"
    return 0
  fi

  source_user=${SUDO_USER:-}
  if [ -z "$source_user" ] || [ "$source_user" = root ]; then
    source_user=${USER:-}
  fi

  if [ -n "$source_user" ]; then
    user_home=$(getent passwd "$source_user" | awk -F: '{ print $6 }')
    if [ -n "$user_home" ]; then
      printf '%s\n' "$user_home/.config/monitors.xml"
      return 0
    fi
  fi

  printf '%s\n' "$HOME/.config/monitors.xml"
}

configure_kernel_args() {
  if command -v grubby >/dev/null 2>&1; then
    grubby --update-kernel=ALL --remove-args="$kernel_args"
    grubby --update-kernel=ALL --args="$kernel_args"
  else
    printf '%s\n' "Missing grubby; cannot update existing kernel entries." >&2
    exit 1
  fi

  append_args_to_cmdline_file /etc/kernel/cmdline
  append_args_to_grub_default
}

configure_gdm_monitor_layout() {
  monitors_xml=$(source_monitors_xml)

  if [ ! -f "$monitors_xml" ]; then
    printf '%s\n' "Monitor config not found: $monitors_xml" >&2
    printf '%s\n' "Log into GNOME, set the display rotation, then rerun this script." >&2
    exit 1
  fi

  if ! getent passwd gdm >/dev/null; then
    printf '%s\n' "No static gdm user found; skipping GDM monitor config." >&2
    return 0
  fi

  install -d -o gdm -g gdm -m 0700 /var/lib/gdm/.config
  normalize_monitors_xml "$monitors_xml"
  backup_file /var/lib/gdm/.config/monitors.xml
  install -o gdm -g gdm -m 0644 "$monitors_xml" /var/lib/gdm/.config/monitors.xml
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

  if [ "$(id -u)" -ne 0 ]; then
    printf '%s\n' "This script modifies bootloader and GDM system files; run it with sudo." >&2
    exit 1
  fi

  configure_kernel_args
  configure_gdm_monitor_layout

  printf '%s\n' "Configured GPD Pocket 4 landscape boot orientation."
  printf '%s\n' "Reboot to verify the kernel splash, console, and GDM login screen."
}

main "$@"

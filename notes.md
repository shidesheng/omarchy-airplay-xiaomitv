# Maintainer notes

This document is for Omarchy Plugin Marketplace reviewers, packagers, and
anyone maintaining this fork. It covers installation, privilege boundaries,
dependencies, and the parts of the implementation that deserve a closer look.

## What this plugin is

- An Omarchy shell **bar widget** (`kinds: ["bar-widget"]`) that discovers
  AirPlay receivers on the local network and mirrors the Wayland desktop
  through [DoubleTake](https://github.com/omarroth/doubletake).
- A fork of <https://github.com/ETroll/omarchy-airplay>, maintained at
  <https://github.com/shidesheng/omarchy-airplay-xiaomitv>.
- The plugin ID is intentionally unique:
  `io.github.shidesheng.omarchy-airplay-xiaomitv`. It no longer shares the
  upstream `io.github.etroll.*` namespace.
- There is no background service, systemd unit, network listener, or
  telemetry. Runtime work is done by the QML widget plus two small Python 3
  helper scripts in `bin/`.

## Installation

The plugin is installed per user. It does not need root, a package manager,
or any files outside the user's config directory.

```sh
omarchy plugin add https://github.com/shidesheng/omarchy-airplay-xiaomitv.git --enable
omarchy bar move io.github.shidesheng.omarchy-airplay-xiaomitv --section right
```

- `omarchy plugin add` copies the repository into
  `~/.config/omarchy/plugins/io.github.shidesheng.omarchy-airplay-xiaomitv/`.
- `manifest.json` declares `BarWidget.qml` as the only entry point.
  `Panel.qml` is loaded lazily by the widget and is not a separate kind.
- There are no install hooks, post-install scripts, or generated files.
- The installed folder must not contain symlinks. This is enforced by
  `omarchy plugin validate`.
- After an update that changes the manifest, run
  `omarchy-shell shell rescanPlugins` or restart the shell.

### Upgrading from the upstream/old ID

Older builds used `io.github.etroll.omarchy-airplay`. The ID change is
breaking because Omarchy stores the bar placement by plugin ID. Existing
users must re-add the plugin and move the widget:

```sh
omarchy plugin remove io.github.etroll.omarchy-airplay
omarchy plugin add https://github.com/shidesheng/omarchy-airplay-xiaomitv.git --enable
omarchy bar move io.github.shidesheng.omarchy-airplay-xiaomitv --section right
```

The audio preference in `~/.config/omarchy-airplay/audio.state` is not keyed
by plugin ID and survives the migration. The selected receiver should be
chosen again from the panel.

## Dependencies

### Required at runtime

| Dependency | Why it is needed | Notes |
| --- | --- | --- |
| Omarchy shell with plugin support | Hosts the bar widget and panel | Target: Omarchy 4.5 / 4.6+ (Qt 6.12). Also verified on the current installed shell. |
| `doubletake` | AirPlay sender that performs capture, encode, and streaming | Tested with `0.7.0-1`. Do not install `doubletake` and `doubletake-git` at the same time. |
| `avahi-daemon` + `avahi-browse` | mDNS discovery of `_airplay._tcp` receivers | The plugin calls `avahi-browse`; it does not run its own mDNS stack. |
| Python 3 | Runs `bin/omarchy-airplay-ctl` and `bin/omarchy-airplay-run` | Standard on Omarchy/Arch. |
| GStreamer runtime plugins | Used by DoubleTake for H.264/HEVC encoding and RTP | `gst-plugins-base`, `-good`, `-bad`, `-ugly`, `gst-libav`. |
| PipeWire + `xdg-desktop-portal` + a portal backend | Screen/window/region capture consent | On Hyprland: `xdg-desktop-portal-hyprland`. |

### Optional

| Dependency | Why it is optional |
| --- | --- |
| `ufw` at `/usr/bin/ufw` and Polkit `pkexec` | Enables the **Allow selected receiver** / **Forget** firewall helper. Without them, users must configure their own firewall. |
| `jq` | Used only by CLI examples in the README (for example `omarchy plugin list --json`). The plugin itself never invokes `jq`. |
| AUR helper (for example `yay`) | Only for installing DoubleTake; the plugin is installed through `omarchy plugin`. |

The README also lists the Arch package names needed for a typical install.

## Permissions and privilege boundaries

- The widget runs inside the user's `omarchy-shell` process with normal user
  privileges. It never runs as root.
- Screen capture is mediated by the Wayland portal. The user explicitly
  selects a screen, window, or region; the plugin does not capture silently.
- The plugin never executes a shell. All child processes are started with
  argument arrays through `Quickshell`/Python `subprocess`.
- The only elevated operation is optional UFW management:
  - Allow: `pkexec /usr/bin/ufw allow from <receiver-ipv4> to any port <udp-range> proto udp`
  - Remove: `pkexec /usr/bin/ufw --force delete allow from <receiver-ipv4> to any port <udp-range> proto udp`
  - Polkit shows the normal administrator authentication prompt. If the user
    cancels, the plugin reports an error and changes nothing.
- The plugin opens the UDP range only for the selected receiver's current
  IPv4 address. It records only rules it created and removes them when the
  user chooses **Forget** for that receiver.
- DoubleTake pairing data lives in
  `~/.config/doubletake/credentials.json`, owned by DoubleTake. The plugin
  reads it to show paired state and can remove a single device entry, but it
  does not copy credentials elsewhere.
- AirPlay pairing codes are not passed on command-line arguments. The widget
  sends the 4-digit code to the runner over stdin; the runner validates it
  and passes it to DoubleTake via the `DOUBLETAKE_CODE` environment variable
  (DoubleTake's recommended mechanism), so local process listings and
  command-line telemetry do not expose the code.
- No credentials, screen content, or device list are sent to any server
  controlled by the plugin author.

## Network and ports

- Discovery: mDNS/DNS-SD via `avahi-browse --resolve --terminate --parsable
  _airplay._tcp`, with an 8-second timeout and a 64 KiB output cap.
- AirPlay control/media connection: outbound TCP to the port advertised in
  the receiver's SRV record. DoubleTake's default is `7000`; Xiaomi TVs in
  testing advertise `47000`. The plugin passes the advertised port with
  `-port`.
- Local media: UDP ports from the configurable `portRange` (default
  `60000-60010`). At least three local UDP ports are needed.
- Firewall helper: opens the configured UDP range **inbound** from the
  selected receiver address only. It does not expose the range to the whole
  LAN.
- There is no inbound control port and no listening service in this plugin.

## State and files

All plugin state is per user and stored under
`${XDG_CONFIG_HOME:-~/.config}/`:

| Path | Contents |
| --- | --- |
| `omarchy-airplay/target.tsv` | Last selected receiver: name, IPv4 address, device ID, advertised port. |
| `omarchy-airplay/audio.state` | `0` or `1` for the **Send audio** preference. |
| `omarchy-airplay/firewall.tsv` | Rules created by the plugin: device ID, receiver IPv4, UDP range. |
| `doubletake/credentials.json` | Owned and written by DoubleTake. The plugin reads it and removes only its own per-device key when forgetting a receiver. |

State handling is deliberately defensive:

- Config and state directories are opened with `O_NOFOLLOW`; directories must
  be owned by the current user and not group/world-writable.
- State files must be regular files, owned by the user, not
  group/world-writable, and within size limits.
- Writes are atomic (`O_EXCL` temp file + `fsync` + `os.replace`).
- The plugin never follows symlinks in its state directory.

## Input validation and process hardening

Reviewers may want to confirm these points:

- Receiver IPv4 addresses are parsed with Python's `ipaddress` module.
- Device IDs must match `^[0-9A-Fa-f:]{2,64}$`.
- Ports must be numeric and in `1..65535`; port ranges must be
  `start-end` within valid UDP bounds.
- Receiver names are sanitized (control characters removed, length capped)
  and mDNS `\DDD` escapes are decoded as UTF-8.
- Discovery is capped at 32 IPv4 receivers and 64 KiB of output.
- `avahi-browse` and DoubleTake run in their own process groups. The helper
  kills the whole group on timeout or when the helper is terminated.
- DoubleTake output is capped at 64 KiB and the deadline is enforced for the
  whole process group, including after the direct child exits while descendant
  processes still hold the output pipes open. In that case the runner drains
  briefly, then terminates the group on timeout or output-cap violation and
  escalates to SIGKILL if descendants remain after the direct child exits.
- `omarchy-airplay-ctl` refuses unsafe ownership/type for `~/.config/doubletake`
  and `~/.config/omarchy-airplay` state, and it also hardens legacy
  group/other-readable state files/directories (chmod back to 0600/0700) when
  reading them, so routine pairing checks do not leave stale readable
  credentials behind.
- Firewall authorization captures the receiver address/device ID/port range at
  the time authorization starts and saves that exact rule on success, so later
  UI selection changes cannot mis-record or mis-target the rule. While an
  authorization/save operation is in flight, the UI rejects/blocks additional
  requests, preventing a second request from overwriting the in-flight target.
- The streaming process is launched with `stdin=DEVNULL` and no artificial
  session timeout (`--timeout 0`).
- The DoubleTake executable setting must be either `doubletake` or an
  absolute path ending in `/doubletake`; it cannot be an arbitrary command.
- The capture codec, hardware encoder, FPS, latency, and port range are
  validated against fixed enums/ranges before building the command line.

## Behavior reviewers may notice

- **PIN is requested only after a failed direct connection.** Xiaomi TVs and
  some other receivers accept a direct connection, so the plugin does not
  show a PIN prompt up front.
- **No 120-second mirror timeout.** The upstream `--timeout 120` was removed
  so a mirror session stays up until the user stops it.
- **Toggling Send audio restarts an active stream.** DoubleTake reads
  `-no-audio` only at startup, so the plugin stops and relaunches the stream
  to apply the change. The portal picker may reappear if the user enabled
  “choose capture source every time”.
- **The firewall helper supports UFW only.** Users of nftables, firewalld, or
  another firewall must manage the UDP range themselves.
- **Receiver names can differ between runs.** Names come from mDNS and are
  sanitized; the address and device ID are the stable identifiers.

## Omarchy 4.5 / 4.6+ compatibility

- `Panel.qml` imports `qs.Commons as Commons` and uses `Commons.Color.*`.
  This avoids the Qt 6.12 `QtQuick.Color` type shadowing bare `Color`.
- `BarWidget.qml` reads `root.vertical`, `root.barSize`, and
  `root.fixedEdge` from `qs.Ui.BarWidget`, so the widget renders as a square
  slot on left/right bars and keeps the original horizontal layout on
  top/bottom bars.
- Both fixes were checked against the installed
  `$OMARCHY_PATH/shell/Ui/BarWidget.qml`, `PluginBarApi.qml`, and built-in
  bar widgets.

## Validation commands

```sh
# Manifest/schema validation
omarchy plugin validate "$PWD"

# QML static check (on Arch the binary may not be on PATH)
/usr/lib/qt6/bin/qmllint -I "$OMARCHY_PATH/shell" "$PWD"/*.qml

# Reload and confirm the plugin is installed
omarchy-shell shell rescanPlugins
omarchy plugin list --json | jq '.[] | select(.id == "io.github.shidesheng.omarchy-airplay-xiaomitv")'
```

`qmllint` reports zero errors. It may print non-fatal warnings because the
plain `-I "$OMARCHY_PATH/shell"` import root does not resolve the `qs.*`
module prefix the same way the running shell does; an import alias such as
`qs -> $OMARCHY_PATH/shell` removes most of that noise.

Manual smoke test:

1. Open the panel and confirm the receiver list appears.
2. Select a receiver and start mirroring; confirm the portal picker and the
   stream.
3. Toggle **Send audio** during a session and confirm the stream restarts.
4. Stop the stream.
5. Forget the receiver and, if UFW is in use, confirm the rule is removed.
6. Repeat on a left/right vertical bar to check the square icon slot.

## Known limitations

- The plugin depends on DoubleTake for protocol support, codecs, and AirPlay
  pairing; receiver compatibility is therefore bounded by DoubleTake.
- Only UFW is automated for firewall changes.
- Audio changes require a stream restart.
- There is no automated test suite; validation is static checks plus the
  manual smoke test above.
- The README is maintained in Chinese for this fork; this file is the
  English maintainer reference.

## License and provenance

- License: MIT. See `LICENSE`.
- Upstream project: <https://github.com/ETroll/omarchy-airplay>.
- This fork adds the Xiaomi TV port handling, direct-connect/PIN fallback,
  removal of the mirror timeout, the independent audio toggle, the unique
  plugin ID, and the Omarchy 4.5 / 4.6+ compatibility fixes.

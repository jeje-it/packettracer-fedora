# Cisco Packet Tracer on Fedora

Easily install Cisco Packet Tracer on Fedora Linux, including **Fedora Atomic**
distributions such as **Bazzite**, Silverblue and Kinoite.

This script automatically detects the `.deb` installer provided by Cisco,
handles system dependencies, and creates a working launcher — no manual
configuration required.

## Supported Fedora releases

- [x] Fedora 40
- [x] Fedora 41
- [x] Fedora 42
- [x] Fedora 43

## Supported Packet Tracer versions

- [x] Packet Tracer 9.x (AppImage — recommended)
- [x] Packet Tracer 7.x / 8.x (standard Fedora only)

## Bazzite / Fedora Atomic support

On immutable systems (Bazzite, Silverblue, Kinoite), the script automatically:

- Uses `rpm-ostree` instead of `dnf` to layer dependencies
- Fixes the OSTree `min-free-space` protection that can block installs
- Creates a launcher with `APPIMAGE_EXTRACT_AND_RUN=1` to avoid FUSE mount issues on Wayland
- Prompts for a reboot after staging dependencies (required by rpm-ostree)

## Install

1. Download the Packet Tracer `.deb` from [Cisco NetAcad](https://www.netacad.com/portal/resources/packet-tracer)
   or [Skills for All](https://skillsforall.com/resources/lab-downloads) (login required)
   and save it anywhere under `/home`.

2. Clone this repo and run the script:

```bash
git clone https://github.com/jeje-it/packettracer-fedora
cd packettracer-fedora
chmod +x setup.sh
./setup.sh
```

## Options

| Option | Description |
|---|---|
| *(none)* | Auto-search for installer in `/home` |
| `-d <path>` | Specify the directory containing the `.deb` |
| `--uninstall` | Uninstall Cisco Packet Tracer |
| `-h` / `--help` | Show help message |

## Known issues

### Login via external browser doesn't open (Bazzite / Wayland)

On Bazzite and other Wayland-based Atomic systems, Packet Tracer may fail
to open the system browser for the Cisco NetAcad login flow.

**Workaround:** use the built-in browser instead:

1. On the login screen, click **Advanced Settings**
2. In **Preferences → Miscellaneous → Login Settings**, check
   **"Use internal web browser for Cisco Networking Academy login"**
3. Log in with your Cisco NetAcad or Skills for All credentials

## Credits

Based on [packettracer-fedora](https://github.com/thiagoojack/packettracer-fedora)
by [thiagoojack](https://github.com/thiagoojack) (GPL v3),
with PT 9 / Fedora 43 improvements from [Mu-Gee's fork](https://github.com/Mu-Gee/packettracer-fedora).

### Changes in this fork

- Auto-detection of Fedora Atomic / Bazzite systems
- `rpm-ostree` support with OSTree `min-free-space` workaround
- `APPIMAGE_EXTRACT_AND_RUN=1` launcher for Wayland/FUSE compatibility
- Reboot prompt and post-reboot instructions for Atomic systems
- Safe extraction via `mktemp` with automatic cleanup
- Version detection: PT 9.x vs PT 7.x/8.x install different dependencies
- PT 7.x/8.x blocked on Atomic with clear error message
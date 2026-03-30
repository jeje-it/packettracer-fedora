#!/bin/bash

set -euo pipefail

# ─── Colors ───────────────────────────────────────────────────────────────────
Red="\033[0;31m"
Bold="\033[1m"
Color_Off="\033[0m"
Cyan="\033[0;36m"
Green="\033[0;32m"
Yellow="\033[0;33m"

# ─── Variables ────────────────────────────────────────────────────────────────
user_name=$(who | cut -d ' ' -f 1 | head -1)
installer_search_path="/home/$user_name"
selected_installer=""
NEEDS_REBOOT=false

USAGE_MESSAGE="Usage: $0 [OPTIONS]... [DIRECTORY]...
Install Cisco Packet Tracer on Fedora Linux (including Bazzite/Atomic)
using the official .deb provided by Cisco.

Download the installer from:
  https://www.netacad.com/portal/resources/packet-tracer
  https://skillsforall.com/resources/lab-downloads (login required)

Options:
  -d, --directory   Directory to search for the installer
  -h, --help        Show this help message and exit
  --uninstall       Uninstall Cisco Packet Tracer"

# ─── Detect Atomic/Bazzite (rpm-ostree) vs standard Fedora (dnf) ─────────────
is_atomic() {
    command -v rpm-ostree &>/dev/null && [ -f /run/ostree-booted ]
}

# ─── Install system dependencies (PT 9 — AppImage) ───────────────────────────
install_deps() {
    echo -e "${Cyan}${Bold}Installing dependencies...${Color_Off}"
    local packages="binutils fuse fuse-libs qt5-qttools"

    if is_atomic; then
        echo -e "${Yellow}${Bold}Detected Fedora Atomic / Bazzite — using rpm-ostree${Color_Off}"
        sudo ostree config set core.min-free-space-percent 0
        local ostree_output
        ostree_output=$(sudo rpm-ostree install --idempotent -y $packages 2>&1)
        sudo ostree config set core.min-free-space-percent 3
        echo "$ostree_output"
        if echo "$ostree_output" | grep -q "^Added:"; then
            NEEDS_REBOOT=true
            echo -e "\n${Yellow}${Bold}⚠ Dependencies staged — a reboot will be required.${Color_Off}"
        else
            echo -e "${Green}All dependencies already active — no reboot needed.${Color_Off}"
        fi
    else
        echo -e "${Green}Detected standard Fedora — using dnf${Color_Off}"
        sudo dnf install -y $packages
    fi
}

# ─── Create /usr/local/bin/packettracer launcher ──────────────────────────────
create_launcher() {
    sudo rm -f /usr/local/bin/packettracer
    sudo mkdir -p /usr/local/bin

    if is_atomic; then
        sudo tee /usr/local/bin/packettracer > /dev/null <<'WRAPPER'
#!/bin/bash
APPIMAGE_EXTRACT_AND_RUN=1 exec /opt/pt/packettracer.AppImage "$@"
WRAPPER
    else
        sudo tee /usr/local/bin/packettracer > /dev/null <<'WRAPPER'
#!/bin/bash
exec /opt/pt/packettracer.AppImage "$@"
WRAPPER
    fi

    sudo chmod +x /usr/local/bin/packettracer
}

# ─── Install PT 9 (AppImage-based) ───────────────────────────────────────────
install() {
    echo -e "${Cyan}${Bold}Extracting files...${Color_Off}"

    install_deps

    local tmpdir
    tmpdir=$(mktemp -d)
    trap "rm -rf '$tmpdir'" EXIT

    ar -x "$selected_installer" --output="$tmpdir"
    tar -xf "$tmpdir/control.tar.xz" --directory="$tmpdir"
    tar -xf "$tmpdir/data.tar.xz"    --directory="$tmpdir"

    # /opt is a symlink on Bazzite (OSTree) — copy contents, not the directory itself
    sudo cp -r "$tmpdir/opt/pt" /opt/
    mkdir -p "/home/$user_name/.local/share/applications"
    create_launcher

    # Run postinst non-interactively (answer "1" = activate this version)
    echo "1" | sudo bash "$tmpdir/postinst" 2>/dev/null || true

    # Fix Exec= in all .desktop files regardless of where postinst wrote them
    # (Atomic/Bazzite → ~/.local/share/applications/, standard Fedora → /usr/share/applications/)
    local desktop_dirs=(
        "/home/$user_name/.local/share/applications"
        "/usr/share/applications"
    )
    for dir in "${desktop_dirs[@]}"; do
        find "$dir" \( -name "CiscoPacketTracer*.desktop" -o -name "cisco-pt*.desktop" \) \
            2>/dev/null | while read -r f; do
            sed -i "s|Exec=[^ ]*packettracer[^ ]*|Exec=/usr/local/bin/packettracer|g" "$f" 2>/dev/null || true
            # Hide PTSA companion entry from app menu (keep it for MIME associations)
            if [[ "$f" == *[Pp]tsa* ]] || [[ "$f" == *pt9sa* ]]; then
                grep -q "^NoDisplay=" "$f" || echo "NoDisplay=true" >> "$f"
            fi
        done
    done

    update-desktop-database "/home/$user_name/.local/share/applications" 2>/dev/null || true
    sudo update-desktop-database /usr/share/applications 2>/dev/null || true
    sudo update-mime-database /usr/share/mime            2>/dev/null || true
    sudo gtk-update-icon-cache -t --force /usr/share/icons 2>/dev/null || true

    echo -e "\n${Green}${Bold}✓ Cisco Packet Tracer installed successfully!${Color_Off}"

    if [ "$NEEDS_REBOOT" = true ]; then
        echo -e "\n${Yellow}${Bold}⚠ A reboot is required to apply rpm-ostree changes.${Color_Off}"
        echo -e "Then launch with:"
        echo -e "  ${Bold}packettracer${Color_Off}\n"
        read -rp "Reboot now? [y/N] " choice
        [[ "$choice" =~ ^[Yy]$ ]] && sudo systemctl reboot
    fi
}

# ─── Install old PT (7.x / 8.x — requires system Qt5 libs) ──────────────────
install_old_pt() {
    echo -e "${Cyan}${Bold}Installing dependencies for PT 7.x/8.x...${Color_Off}"

    if is_atomic; then
        echo -e "${Red}${Bold}⚠ Old PT versions (7.x/8.x) are not supported on Fedora Atomic/Bazzite.${Color_Off}"
        echo -e "Please use Packet Tracer 9.x on this system."
        exit 1
    fi

    sudo dnf -y install binutils \
        qt5-qt{multimedia,webengine,networkauth,websockets,webchannel,script,location,svg,speech}

    echo -e "${Cyan}${Bold}Extracting files...${Color_Off}"

    local tmpdir
    tmpdir=$(mktemp -d)
    trap "rm -rf '$tmpdir'" EXIT

    ar -x "$selected_installer" --output="$tmpdir"
    tar -xf "$tmpdir/control.tar.xz" --directory="$tmpdir"
    tar -xf "$tmpdir/data.tar.xz"    --directory="$tmpdir"

    sudo cp -r "$tmpdir/usr/." /usr/ 2>/dev/null || true
    sudo cp -r "$tmpdir/opt/pt" /opt/

    sudo sed -i 's/sudo xdg-mime/sudo -u $SUDO_USER xdg-mime/'                               "$tmpdir/postinst"
    sudo sed -i 's/sudo gtk-update-icon-cache --force/sudo gtk-update-icon-cache -t --force/' "$tmpdir/postinst"
    sudo bash "$tmpdir/postinst"
    sudo sed -i 's/packettracer/packettracer --no-sandbox/' /usr/share/applications/cisco-pt*.desktop

    echo -e "\n${Green}${Bold}✓ Cisco Packet Tracer installed successfully!${Color_Off}"
}

# ─── Uninstall ────────────────────────────────────────────────────────────────
uninstall() {
    if [ -e /opt/pt ]; then
        echo -e "${Cyan}Uninstalling Cisco Packet Tracer...${Color_Off}"
        /usr/local/bin/packettracer --pt-deactivate 2>/dev/null || true
        sudo rm -rf \
            /opt/pt \
            /usr/local/share/applications/CiscoPacketTracer*.desktop \
            "/home/$user_name/.local/share/applications/CiscoPacketTracer*.desktop" \
            "/home/$user_name/.local/share/mime/packages/cisco-pk*.xml"
        sudo rm -f /usr/share/applications/cisco-pt*.desktop
        sudo update-desktop-database /usr/share/applications 2>/dev/null || true
        sudo update-mime-database /usr/share/mime   2>/dev/null || true
        sudo gtk-update-icon-cache -t --force /usr/share/icons 2>/dev/null || true
        sudo rm -f /usr/local/bin/packettracer
    fi
    echo -e "${Green}Cisco Packet Tracer was uninstalled.${Color_Off}"
    sleep 2
}

# ─── Find and select installer ────────────────────────────────────────────────
locate_installers() {
    declare -a localized_installers=()

    echo -e "${Green}${Bold}Searching for installers in ${installer_search_path}...${Color_Off}\n"

    local c=1
    while IFS= read -r installer; do
        localized_installers[$c]="$installer"
        ((c++))
    done < <(find "$installer_search_path" -type f \
        \( -name "Cisco*Packet*.deb" -o -name "Packet*Tracer*.deb" \) 2>/dev/null | sort)

    clear

    if [[ ${#localized_installers[@]} -eq 0 ]]; then
        echo -e "\n${Red}${Bold}No Packet Tracer installer found in ${installer_search_path}.${Color_Off}"
        echo -e "Expected filename: ${Bold}CiscoPacketTracer_<version>_Ubuntu_64bit.deb${Color_Off}"
        echo -e "Download from: ${Cyan}https://www.netacad.com/portal/resources/packet-tracer${Color_Off}"
        exit 1
    elif [[ ${#localized_installers[@]} -eq 1 ]]; then
        selected_installer="${localized_installers[1]}"
        echo -e "${Bold}Found installer: ${Green}$selected_installer${Color_Off}\n"
        sleep 2
    else
        echo -e "${Red}${Bold}Press CTRL + C to cancel.${Color_Off}\n"
        echo -e "${Cyan}${Bold}${#localized_installers[@]} installers found:${Color_Off}\n"
        PS3=$'\nSelect an installer to use: '
        select installer in "${localized_installers[@]}"; do
            selected_installer="$installer"
            break
        done
    fi

    echo -e "\n${Bold}Selected installer: ${Red}$selected_installer${Color_Off}\n"
    sleep 2

    echo "Removing old version of Packet Tracer from /opt/pt"
    uninstall

    if [[ $selected_installer =~ _9[0-9][0-9]_ ]] || [[ $selected_installer =~ 900 ]]; then
        install        # PT 9.x — AppImage, supports Atomic/Bazzite
    else
        install_old_pt # PT 7.x/8.x — requires system Qt5 libs
    fi
}

# ─── Entry point ──────────────────────────────────────────────────────────────
case "${1:-}" in
    -h | --help)
        echo "$USAGE_MESSAGE"
        exit 0
        ;;
    -d | --directory)
        installer_search_path="${2:?'--directory requires a path argument'}"
        echo -e "Searching in: ${Bold}${installer_search_path}${Color_Off}"
        sleep 2
        locate_installers
        ;;
    --uninstall)
        uninstall
        ;;
    *)
        locate_installers
        ;;
esac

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
user_home="/home/$user_name"
installer_search_path="$user_home"
selected_installer=""
NEEDS_REBOOT=false

PT_DIR="/opt/pt"
PT_LAUNCHER="/usr/local/bin/packettracer"
PT_DESKTOP="$user_home/.local/share/applications/CiscoPacketTracer.desktop"
PT_ICON="$PT_DIR/cisco-pt.png"

USAGE_MESSAGE="Usage: $0 [OPTIONS]... [DIRECTORY]...
Install Cisco Packet Tracer on Fedora Linux (including Bazzite/Atomic).

Download from:
  https://www.netacad.com/portal/resources/packet-tracer
  https://skillsforall.com/resources/lab-downloads (login required)

Options:
  -d, --directory   Directory to search for the installer
  -h, --help        Show this help message and exit
  --uninstall       Uninstall Cisco Packet Tracer (full, removes activation)"

# ─── Detect Atomic/Bazzite ────────────────────────────────────────────────────
is_atomic() {
    command -v rpm-ostree &>/dev/null && [ -f /run/ostree-booted ]
}

# ─── Install system dependencies ─────────────────────────────────────────────
install_deps() {
    echo -e "${Cyan}${Bold}Installing dependencies...${Color_Off}"
    local packages="binutils fuse fuse-libs"

    if is_atomic; then
        echo -e "${Yellow}${Bold}Detected Fedora Atomic / Bazzite — using rpm-ostree${Color_Off}"
        sudo ostree config set core.min-free-space-percent 0
        local out
        out=$(sudo rpm-ostree install --idempotent -y $packages 2>&1)
        sudo ostree config set core.min-free-space-percent 3
        echo "$out"
        if echo "$out" | grep -q "^Added:"; then
            NEEDS_REBOOT=true
            echo -e "\n${Yellow}${Bold}Warning: Dependencies staged — a reboot will be required.${Color_Off}"
        else
            echo -e "${Green}All dependencies already active — no reboot needed.${Color_Off}"
        fi
    else
        echo -e "${Green}Detected standard Fedora — using dnf${Color_Off}"
        sudo dnf install -y $packages
    fi
}

# ─── Create /usr/local/bin/packettracer launcher ─────────────────────────────
create_launcher() {
    sudo rm -f "$PT_LAUNCHER"
    sudo mkdir -p /usr/local/bin

    if is_atomic; then
        printf '#!/bin/bash\nAPPIMAGE_EXTRACT_AND_RUN=1 exec /opt/pt/packettracer.AppImage "$@"\n' \
            | sudo tee "$PT_LAUNCHER" > /dev/null
    else
        printf '#!/bin/bash\nexec /opt/pt/packettracer.AppImage "$@"\n' \
            | sudo tee "$PT_LAUNCHER" > /dev/null
    fi

    sudo chmod +x "$PT_LAUNCHER"
}

# ─── Extract icon from AppImage and store in /opt/pt ─────────────────────────
install_icon() {
    local tmp
    tmp=$(mktemp -d)
    pushd "$tmp" > /dev/null
    APPIMAGE_EXTRACT_AND_RUN=1 "$PT_DIR/packettracer.AppImage" --appimage-extract app.png 2>/dev/null || true
    if [ -f squashfs-root/app.png ]; then
        sudo cp squashfs-root/app.png "$PT_ICON"
    fi
    popd > /dev/null
    rm -rf "$tmp"
}

# ─── Create .desktop entry ────────────────────────────────────────────────────
create_desktop() {
    mkdir -p "$(dirname "$PT_DESKTOP")"
    printf '[Desktop Entry]\nName=Cisco Packet Tracer\nExec=%s %%f\nIcon=%s\nType=Application\nTerminal=false\nCategories=Education;Network;\nMimeType=application/x-pkt;application/x-pka;application/x-pkz;\nStartupNotify=true\n' \
        "$PT_LAUNCHER" "$PT_ICON" > "$PT_DESKTOP"
    update-desktop-database "$(dirname "$PT_DESKTOP")" 2>/dev/null || true
    sudo update-mime-database /usr/share/mime 2>/dev/null || true
}

# ─── Extract .deb contents into tmpdir ───────────────────────────────────────
extract_deb() {
    local tmpdir="$1"
    ar -x "$selected_installer" --output="$tmpdir"
    tar -xf "$tmpdir/control.tar.xz" --directory="$tmpdir"
    tar -xf "$tmpdir/data.tar.xz"    --directory="$tmpdir"
}

# ─── Reboot prompt ────────────────────────────────────────────────────────────
reboot_prompt() {
    if [ "$NEEDS_REBOOT" = true ]; then
        echo -e "\n${Yellow}${Bold}Warning: A reboot is required to apply rpm-ostree changes.${Color_Off}"
        read -rp "Reboot now? [y/N] " choice
        [[ "$choice" =~ ^[Yy]$ ]] && sudo systemctl reboot
    fi
}

# ─── Fresh install ────────────────────────────────────────────────────────────
install() {
    install_deps

    local tmpdir
    tmpdir=$(mktemp -d)
    trap "rm -rf '$tmpdir'" EXIT

    echo -e "${Cyan}${Bold}Extracting files...${Color_Off}"
    extract_deb "$tmpdir"

    sudo cp -r "$tmpdir/opt/pt" /opt/
    create_launcher
    install_icon
    create_desktop

    # Activate (answer "1" = activate this version)
    echo "1" | sudo bash "$tmpdir/postinst" 2>/dev/null || true

    echo -e "\n${Green}${Bold}Cisco Packet Tracer installed successfully!${Color_Off}"
    reboot_prompt
}

# ─── Update — preserve activation + settings ─────────────────────────────────
update() {
    echo -e "${Cyan}${Bold}Updating Cisco Packet Tracer (activation preserved)...${Color_Off}"
    install_deps

    local tmpdir
    tmpdir=$(mktemp -d)
    trap "rm -rf '$tmpdir'" EXIT

    echo -e "${Cyan}${Bold}Extracting files...${Color_Off}"
    extract_deb "$tmpdir"

    # Replace PT files only — /var/opt/pt/ (activation) is untouched
    sudo rm -rf "$PT_DIR"
    sudo cp -r "$tmpdir/opt/pt" /opt/
    create_launcher
    install_icon
    create_desktop

    echo -e "\n${Green}${Bold}Cisco Packet Tracer updated successfully!${Color_Off}"
    reboot_prompt
}

# ─── Full uninstall — removes activation + all residue ───────────────────────
uninstall() {
    echo -e "${Cyan}Uninstalling Cisco Packet Tracer...${Color_Off}"
    "$PT_LAUNCHER" --pt-deactivate 2>/dev/null || true
    sudo rm -rf \
        "$PT_DIR" \
        /var/opt/pt \
        "$PT_LAUNCHER" \
        /usr/share/applications/cisco-pt*.desktop \
        "$PT_DESKTOP"
    update-desktop-database "$user_home/.local/share/applications" 2>/dev/null || true
    sudo update-desktop-database /usr/share/applications 2>/dev/null || true
    sudo update-mime-database /usr/share/mime 2>/dev/null || true
    echo -e "${Green}Cisco Packet Tracer uninstalled.${Color_Off}"
}

# ─── Install old PT 7.x / 8.x ────────────────────────────────────────────────
install_old_pt() {
    if is_atomic; then
        echo -e "${Red}${Bold}Warning: PT 7.x/8.x is not supported on Fedora Atomic/Bazzite.${Color_Off}"
        echo -e "Please use Packet Tracer 9.x."
        exit 1
    fi

    echo -e "${Cyan}${Bold}Installing dependencies for PT 7.x/8.x...${Color_Off}"
    sudo dnf -y install binutils \
        qt5-qt{multimedia,webengine,networkauth,websockets,webchannel,script,location,svg,speech}

    local tmpdir
    tmpdir=$(mktemp -d)
    trap "rm -rf '$tmpdir'" EXIT

    echo -e "${Cyan}${Bold}Extracting files...${Color_Off}"
    extract_deb "$tmpdir"

    sudo cp -r "$tmpdir/usr/." /usr/ 2>/dev/null || true
    sudo cp -r "$tmpdir/opt/pt" /opt/
    sudo sed -i 's/sudo xdg-mime/sudo -u $SUDO_USER xdg-mime/'                               "$tmpdir/postinst"
    sudo sed -i 's/sudo gtk-update-icon-cache --force/sudo gtk-update-icon-cache -t --force/' "$tmpdir/postinst"
    sudo bash "$tmpdir/postinst"
    sudo sed -i 's/packettracer/packettracer --no-sandbox/' /usr/share/applications/cisco-pt*.desktop

    echo -e "\n${Green}${Bold}Cisco Packet Tracer installed successfully!${Color_Off}"
}

# ─── Find and select installer ────────────────────────────────────────────────
locate_installers() {
    declare -a installers=()
    local c=1
    while IFS= read -r f; do
        installers[$c]="$f"
        ((c++))
    done < <(find "$installer_search_path" -type f \
        \( -name "Cisco*Packet*.deb" -o -name "Packet*Tracer*.deb" \) 2>/dev/null | sort)

    clear

    if [[ ${#installers[@]} -eq 0 ]]; then
        echo -e "\n${Red}${Bold}No installer found in ${installer_search_path}.${Color_Off}"
        echo -e "Expected: ${Bold}CiscoPacketTracer_<version>_Ubuntu_64bit.deb${Color_Off}"
        echo -e "Download: ${Cyan}https://www.netacad.com/portal/resources/packet-tracer${Color_Off}"
        exit 1
    elif [[ ${#installers[@]} -eq 1 ]]; then
        selected_installer="${installers[1]}"
        echo -e "${Bold}Found: ${Green}$selected_installer${Color_Off}\n"
        sleep 1
    else
        echo -e "${Red}${Bold}Press CTRL+C to cancel.${Color_Off}\n"
        echo -e "${Cyan}${Bold}${#installers[@]} installers found:${Color_Off}\n"
        PS3=$'\nSelect an installer: '
        select f in "${installers[@]}"; do
            selected_installer="$f"; break
        done
    fi

    echo -e "\n${Bold}Selected: ${Red}$selected_installer${Color_Off}\n"
    sleep 1

    if [ -d "$PT_DIR" ]; then
        echo -e "${Yellow}${Bold}Packet Tracer is already installed.${Color_Off}"
        echo "  1) Update only (keeps activation and settings)"
        echo "  2) Full reinstall (loses activation)"
        echo "  3) Uninstall"
        echo "  4) Exit"
        read -rp "Choice [1/2/3/4]: " choice
        case "$choice" in
            2) uninstall; install ;;
            3) uninstall ;;
            4) exit 0 ;;
            *) update ;;
        esac
    elif [[ "$selected_installer" =~ _9[0-9][0-9]_ ]] || [[ "$selected_installer" =~ 900 ]]; then
        install
    else
        install_old_pt
    fi
}

# ─── Entry point ──────────────────────────────────────────────────────────────
case "${1:-}" in
    -h|--help)
        echo "$USAGE_MESSAGE"; exit 0 ;;
    -d|--directory)
        installer_search_path="${2:?'--directory requires a path argument'}"
        locate_installers ;;
    --uninstall)
        uninstall ;;
    *)
        locate_installers ;;
esac

#!/usr/bin/env bash
set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat << EOF
Használat: $0 [--server | --desktop] [--extras | --extras-only]
  -s, --server       Szerver profil (CLI csomagok, ufw)
  -d, --desktop      Asztali profil (CLI + asztali + Wayland/X11 csomagok)
  -e, --extras       Nagyobb, ritkán használt csomagok telepítése is (pandoc, LaTeX, pdfpc, czkawka-cli)
      --extras-only  Csak az extra csomagok telepítése (a többi lépés kihagyásával)
  -h, --help         Súgó megjelenítése
EOF
}

# --- 1. PROFIL ÉS KAPCSOLÓK KIVÁLASZTÁSA (--server | --desktop | --extras | auto) ---
PROFILE=""
INSTALL_EXTRAS=0
EXTRAS_ONLY=0
while (( $# > 0 )); do
  case "$1" in
    --server|-s)   PROFILE="server" ;;
    --desktop|-d)  PROFILE="desktop" ;;
    --extras|-e)   INSTALL_EXTRAS=1 ;;
    --extras-only) INSTALL_EXTRAS=1; EXTRAS_ONLY=1 ;;
    --help|-h)     usage; exit 0 ;;
    *)
      usage >&2
      exit 1
      ;;
  esac
  shift
done

if (( ! EXTRAS_ONLY )); then
  if [[ -z "$PROFILE" ]]; then
    if [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] || grep -qi "raspberry pi" /proc/device-tree/model 2>/dev/null; then
      DEFAULT_PROFILE="server"
    else
      DEFAULT_PROFILE="desktop"
    fi
    if [[ -t 0 ]]; then
      read -rp "Profil kiválasztása [server/desktop] (alap: $DEFAULT_PROFILE): " INPUT
      PROFILE="${INPUT:-$DEFAULT_PROFILE}"
    else
      PROFILE="$DEFAULT_PROFILE"
    fi
  fi

  if [[ "$PROFILE" != "server" && "$PROFILE" != "desktop" ]]; then
    echo "Hiba: Érvénytelen profil ($PROFILE). Használd: server vagy desktop." >&2
    exit 1
  fi
  echo "==> Kiválasztott profil: $PROFILE"
else
  echo "==> Mód: csak extra csomagok telepítése (--extras-only)"
fi

detect_display_protocol() {
  local session="${XDG_SESSION_TYPE:-}"
  session="${session,,}"
  if [[ "$session" == "wayland" || "$session" == "x11" ]]; then
    echo "$session"
    return 0
  fi
  if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    echo "wayland"
  elif [[ -n "${DISPLAY:-}" ]]; then
    echo "x11"
  else
    echo "unknown"
  fi
}

DISPLAY_PROTOCOL="$(detect_display_protocol)"
if [[ "$PROFILE" == "desktop" ]]; then
  echo "==> Megjelenítő protokoll: $DISPLAY_PROTOCOL"
fi

# --- 2. CSOMAGLISTÁK ---
# Mindkettőre megy (RPi szerver + laptop)
BASE_PKGS=(
  mc zsh git gh curl fzf tree htop btop tmux ranger
  micro unzip zip inxi speedtest-cli hexedit
  eza fastfetch tealdeer sl gcc clang make valgrind
  ripgrep ncdu duf jq trash-cli rsync nmap
  expect bats cifs-utils btrfs-progs sysstat zoxide cmatrix
)

# Csak szerverre (pl. RPi)
SERVER_PKGS=(
  ufw
)

# Csak asztali gépre (laptop)
DESKTOP_PKGS=(
  gdb cowsay lolcat w3m bat
  terminator wine git-cola gufw mplayer vlc flatpak
  flameshot copyq meld syncthing fontconfig
  feh fdupes beef f3 nodejs
  tlp powertop geeqie solaar
)

# Csak asztali + X11
X11_PKGS=(
  numlockx guake xclip
)

# Csak asztali + Wayland
WAYLAND_PKGS=(
  wl-clipboard waypipe
)

# Csak asztali (Flatpak)
FLATPAK_APPS=(
  org.gimp.GIMP
  org.remmina.Remmina
  com.github.qarmin.czkawka
  com.xnview.XnViewMP
)

# --- 3. CSOMAGKEZELŐ FELISMERÉSE ---
detect_pm() {
  if command -v apt &>/dev/null; then echo "apt"
  elif command -v dnf &>/dev/null; then echo "dnf"
  elif command -v pacman &>/dev/null; then echo "pacman"
  elif command -v zypper &>/dev/null; then echo "zypper"
  else echo "unknown"
  fi
}

PM="$(detect_pm)"
[[ "$PM" == "unknown" ]] && { echo "Nem támogatott csomagkezelő." >&2; exit 1; }

DISTRO_BASE=()
DISTRO_DESKTOP=()
DISTRO_EXTRA=()
case "$PM" in
  apt)
    DISTRO_BASE=(g++ openssh-server fd-find mtr-tiny iproute2 netcat-openbsd 7zip python-is-python3 python3-pip python3-venv pipx shellcheck smbclient libimage-exiftool-perl)
    DISTRO_DESKTOP=(w3m-img fonts-powerline default-jre xz-utils lm-sensors unrar npm docker.io ddterm gnome-shell-extension-manager ubuntu-restricted-addons systemd-zram-generator logiops hollywood)
    DISTRO_EXTRA=(pandoc latexmk texlive-latex-recommended texlive-latex-extra texlive-fonts-recommended texlive-lang-european pdf-presenter-console czkawka-cli)
    if (( EXTRAS_ONLY )); then
      sudo apt update
    else
      sudo apt update && sudo DEBIAN_FRONTEND=noninteractive apt upgrade -y
    fi
    ;;
  dnf)
    DISTRO_BASE=(gcc-c++ openssh-server fd-find mtr iproute nmap-ncat p7zip python3-pip pipx ShellCheck samba-client perl-Image-ExifTool)
    DISTRO_DESKTOP=(powerline-fonts java-latest-openjdk xz lm_sensors npm docker zram-generator logiops)
    DISTRO_EXTRA=(pandoc latexmk texlive-scheme-medium texlive-collection-langeuropean pdfpc)
    (( EXTRAS_ONLY )) || sudo dnf upgrade -y
    ;;
  pacman)
    DISTRO_BASE=(openssh fd mtr lazygit iproute2 openbsd-netcat 7zip python-pip python-pipx shellcheck smbclient perl-image-exiftool)
    DISTRO_DESKTOP=(powerline-fonts jre-openjdk xz lm_sensors unrar npm docker zram-generator)
    DISTRO_EXTRA=(pandoc-cli texlive-latexrecommended texlive-latexextra texlive-fontsrecommended texlive-langeuropean pdfpc)
    (( EXTRAS_ONLY )) || sudo pacman -Syu --noconfirm
    ;;
  zypper)
    DISTRO_BASE=(gcc-c++ openssh fd mtr lazygit iproute2 netcat-openbsd 7zip python3-pip python3-pipx ShellCheck samba-client exiftool)
    DISTRO_DESKTOP=(powerline-fonts java-21-openjdk xz sensors unrar npm docker systemd-zram-generator logiops)
    DISTRO_EXTRA=(pandoc texlive-latexmk texlive-collection-latexrecommended texlive-collection-latexextra texlive-collection-fontsrecommended texlive-collection-langeuropean pdfpc)
    if (( EXTRAS_ONLY )); then
      sudo zypper --gpg-auto-import-keys -n refresh
    else
      sudo zypper --gpg-auto-import-keys -n refresh && sudo zypper -n update -y
    fi
    ;;
esac

# --- 4. TELEPÍTÉS ---
FAILED_PKGS=()
install_pkg() {
  local pkg="$1"
  echo "==> Telepítés: $pkg"
  case "$PM" in
    apt)    sudo apt install -y "$pkg" || FAILED_PKGS+=("$pkg") ;;
    dnf)    sudo dnf install -y "$pkg" || FAILED_PKGS+=("$pkg") ;;
    pacman) sudo pacman -S --noconfirm --needed "$pkg" || FAILED_PKGS+=("$pkg") ;;
    zypper) sudo zypper -n install -y "$pkg" || FAILED_PKGS+=("$pkg") ;;
  esac
}

install_espanso() {
  command -v espanso &>/dev/null && return
  echo "==> Espanso telepítése..."

  local session="$DISPLAY_PROTOCOL"
  local tmp_deb="/tmp/espanso.deb"

  if [[ "$PM" == "apt" ]]; then
    if [[ "$session" == "wayland" ]]; then
      curl -fSL "https://github.com/espanso/espanso/releases/latest/download/espanso-debian-wayland-amd64.deb" -o "$tmp_deb"
    elif [[ "$session" == "x11" ]]; then
      curl -fSL "https://github.com/espanso/espanso/releases/latest/download/espanso-debian-x11-amd64.deb" -o "$tmp_deb"
    else
      echo "Figyelem: Nem sikerült megállapítani a megjelenítő protokollt (X11/Wayland), Espanso kihagyva." >&2
      return
    fi
    sudo apt install -y "$tmp_deb"
    rm -f "$tmp_deb"
  elif [[ "$PM" == "pacman" ]] && command -v yay &>/dev/null; then
    if [[ "$session" == "wayland" || "$session" == "x11" ]]; then
      yay -S --noconfirm "espanso-${session}"
    else
      echo "Figyelem: Nem sikerült megállapítani a megjelenítő protokollt (X11/Wayland), Espanso kihagyva." >&2
      return
    fi
  elif [[ "$session" == "x11" ]]; then
    # Disztrófüggetlen X11 fallback (AppImage)
    mkdir -p "$HOME/bin"
    curl -fSL "https://github.com/espanso/espanso/releases/latest/download/Espanso-X11.AppImage" -o "$HOME/bin/espanso"
    chmod +x "$HOME/bin/espanso"
  else
    echo "Figyelem: Espanso ($session) ezen a disztrón manuális telepítést igényel." >&2
    return
  fi

  espanso service register
  espanso start
}

install_uex() {
  command -v uex &>/dev/null && return
  echo "==> UltraEdit (uex) telepítése..."

  case "$PM" in
    apt)
      local tmp="/tmp/uex.deb"
      curl -fSL "https://downloads.ultraedit.com/main/ue/linux/uex_amd64.deb" -o "$tmp"
      sudo apt install -y "$tmp"
      rm -f "$tmp"
      ;;
    dnf)
      local tmp="/tmp/uex.rpm"
      curl -fSL "https://downloads.ultraedit.com/main/ue/linux/uex_x86_64.rpm" -o "$tmp"
      sudo dnf install -y "$tmp"
      rm -f "$tmp"
      ;;
    pacman)
      command -v yay &>/dev/null && yay -S --noconfirm uex
      ;;
  esac
}

install_lazygit() {
  command -v lazygit &>/dev/null && return 0
  local ver arch
  ver=$(curl -fsSL "https://api.github.com/repos/jesseduffield/lazygit/releases/latest" | jq -r '.tag_name | ltrimstr("v")')
  case "$(uname -m)" in
    x86_64)  arch="x86_64" ;;
    aarch64) arch="arm64" ;;
    *) echo "lazygit: nem támogatott architektúra"; return 0 ;;
  esac
  curl -fsSL "https://github.com/jesseduffield/lazygit/releases/download/v${ver}/lazygit_${ver}_Linux_${arch}.tar.gz" \
    | sudo tar -xz -C /usr/local/bin lazygit
}

install_nerd_font() {
  local font_name="JetBrainsMono"
  local font_dir="$HOME/.local/share/fonts/$font_name"

  if [[ -d "$font_dir" ]] && [[ -n "$(ls -A "$font_dir" 2>/dev/null)" ]]; then
    echo "==> $font_name Nerd Font már telepítve van."
    return 0
  fi

  echo "==> $font_name Nerd Font telepítése..."
  mkdir -p "$font_dir"
  local tmp_file="/tmp/${font_name}.tar.xz"

  if curl -fLsS -o "$tmp_file" "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/${font_name}.tar.xz"; then
    tar -xf "$tmp_file" -C "$font_dir"
    rm -f "$tmp_file"
    command -v fc-cache &>/dev/null && fc-cache -f "$font_dir"
  else
    echo "Figyelmeztetés: $font_name Nerd Font letöltése sikertelen."
    rm -f "$tmp_file"
  fi
}

install_asus_numberpad() {
  local dmi_vendor_file="${DMI_VENDOR_FILE:-/sys/class/dmi/id/sys_vendor}"
  local input_devices_file="${INPUT_DEVICES_FILE:-/proc/bus/input/devices}"
  local numberpad_dir="${NUMBERPAD_INSTALL_DIR:-/usr/share/asus-numberpad-driver}"
  local numberpad_repo="${NUMBERPAD_REPO_URL:-https://github.com/asus-linux-drivers/asus-numberpad-driver.git}"

  [[ -d "$numberpad_dir" ]] && return 0
  [[ -r "$dmi_vendor_file" && -r "$input_devices_file" ]] || return 0

  grep -qi "asus" "$dmi_vendor_file" 2>/dev/null || return 0
  grep -qiE 'Name=".*(ASUE|ASCE|ASUP|ASCP|ASUF|ASCF|ELAN|FTE|GDX|Elan Touchpad).*Touchpad"' "$input_devices_file" 2>/dev/null || return 0

  if ! command -v git &>/dev/null; then
    echo "Figyelem: git hiányzik az asus-numberpad-driver telepítéséhez." >&2
    return 0
  fi

  if [[ -t 0 || "${NUMBERPAD_FORCE_INSTALL:-0}" == "1" ]]; then
    echo "==> ASUS NumberPad touchpad észlelve, driver telepítése..."
    local tmp_dir
    tmp_dir="$(mktemp -d)"
    if git clone --depth 1 "$numberpad_repo" "$tmp_dir"; then
      (cd "$tmp_dir" && bash install.sh) || echo "Figyelem: asus-numberpad-driver telepítése megszakadt vagy sikertelen." >&2
    else
      echo "Figyelem: asus-numberpad-driver letöltése sikertelen." >&2
    fi
    rm -rf "$tmp_dir"
  else
    echo "==> ASUS NumberPad touchpad észlelve, de nem-interaktív módban a driver telepítése kihagyva."
    echo "    Kézi telepítéshez futtasd: git clone $numberpad_repo /tmp/asus-numberpad-driver && cd /tmp/asus-numberpad-driver && bash install.sh"
  fi
}

if (( EXTRAS_ONLY )); then
  echo "==> Extra csomagok telepítése..."
  for pkg in "${DISTRO_EXTRA[@]}"; do
    install_pkg "$pkg"
  done

  echo "========================================"
  echo "Kész (extra csomagok)!"
  if (( ${#FAILED_PKGS[@]} > 0 )); then
    echo "Nem települt: ${FAILED_PKGS[*]}"
  fi
  exit 0
fi

# Alap csomagok (mindig)
for pkg in "${BASE_PKGS[@]}" "${DISTRO_BASE[@]}"; do
  install_pkg "$pkg"
done

# Profilfüggő csomagok
if [[ "$PROFILE" == "server" ]]; then
  for pkg in "${SERVER_PKGS[@]}"; do
    install_pkg "$pkg"
  done
else
  for pkg in "${DESKTOP_PKGS[@]}" "${DISTRO_DESKTOP[@]}"; do
    install_pkg "$pkg"
  done

  case "$DISPLAY_PROTOCOL" in
    wayland)
      echo "==> Wayland detektálva, Wayland-specifikus csomagok telepítése..."
      for pkg in "${WAYLAND_PKGS[@]}"; do
        install_pkg "$pkg"
      done
      ;;
    x11)
      echo "==> X11 detektálva, X11-specifikus csomagok telepítése..."
      for pkg in "${X11_PKGS[@]}"; do
        install_pkg "$pkg"
      done
      ;;
    *)
      echo "==> Megjelenítő protokoll nem azonosítható, X11/Wayland-specifikus csomagok kihagyva."
      ;;
  esac

  if command -v flatpak &>/dev/null; then
    flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    flatpak install -y flathub "${FLATPAK_APPS[@]}"
  fi

  install_espanso
  install_uex
  install_lazygit
  install_nerd_font
  install_asus_numberpad
  if command -v pipx &>/dev/null && ! command -v gallery-dl &>/dev/null; then
    pipx install gallery-dl || echo "Figyelmeztetés: gallery-dl telepítése sikertelen." >&2
  fi
fi

# Opcionális nagy csomagok (--extras)
if (( INSTALL_EXTRAS )); then
  echo "==> Extra csomagok telepítése (--extras)..."
  for pkg in "${DISTRO_EXTRA[@]}"; do
    install_pkg "$pkg"
  done
fi

# --- 5. ZSH ÉS KONFIGOK ---
bash "$REPO_DIR/scripts/setup_zsh.sh"
bash "$REPO_DIR/scripts/link_configs.sh" "$PROFILE"
bash "$REPO_DIR/scripts/build_bin.sh"

command -v tldr &>/dev/null && tldr --update || true

echo "========================================"
echo "Kész ($PROFILE profil)!"
if (( ${#FAILED_PKGS[@]} > 0 )); then
  echo "Nem települt: ${FAILED_PKGS[*]}"
fi

set -eE
trap 'echo "Sikertelen parancs (${BASH_SOURCE[0]}:$LINENO): $BASH_COMMAND" >&2' ERR
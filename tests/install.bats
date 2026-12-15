#!/usr/bin/env bats

setup() {
    export HOME="$BATS_TEST_TMPDIR/home"
    unset ZSH ZSH_CUSTOM
    mkdir -p "$HOME" "$BATS_TEST_TMPDIR/bin"
    export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

create_temp_repo() {
    local dest="$BATS_TEST_TMPDIR/repo"
    mkdir -p "$dest/os" "$dest/scripts" "$dest/config/micro" "$dest/zsh/themes" "$dest/src" "$dest/bin"
    cp "$REPO_ROOT/install.sh" "$REPO_ROOT/bootstrap.sh" "$dest/"
    cp "$REPO_ROOT/os/"*.sh "$dest/os/"
    cp "$REPO_ROOT/scripts/"*.sh "$dest/scripts/"
    cp "$REPO_ROOT/config/fastfetch.jsonc" "$REPO_ROOT/config/neofetch.conf" "$REPO_ROOT/config/tmux.conf" "$REPO_ROOT/config/terminator.conf" "$REPO_ROOT/config/ddterm.dconf" "$dest/config/"
    cp "$REPO_ROOT/zsh/zshrc" "$REPO_ROOT/zsh/aliases.zsh" "$REPO_ROOT/zsh/aliases.wayland.zsh" "$REPO_ROOT/zsh/aliases.x11.zsh" "$dest/zsh/"
    cp "$REPO_ROOT/zsh/themes/my.zsh-theme" "$dest/zsh/themes/"
    cp "$REPO_ROOT/src/error_teszt.c" "$dest/src/"
    cp "$REPO_ROOT/bin/unzip.sh" "$dest/bin/"
    chmod +x "$dest/install.sh" "$dest/bootstrap.sh" "$dest/os/"*.sh "$dest/scripts/"*.sh "$dest/bin/unzip.sh"
    echo "$dest"
}

@test "install.sh hibával áll le ismeretlen OS esetén" {
    printf '#!/bin/sh\necho "UnknownOS"\n' > "$BATS_TEST_TMPDIR/bin/uname"
    chmod +x "$BATS_TEST_TMPDIR/bin/uname"

    run "$REPO_ROOT/install.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"Nem támogatott rendszer"* ]]
}

@test "install.sh Darwin esetén az os/macos.sh szkriptet futtatja" {
    printf '#!/bin/sh\necho "Darwin"\n' > "$BATS_TEST_TMPDIR/bin/uname"
    chmod +x "$BATS_TEST_TMPDIR/bin/uname"

    run "$REPO_ROOT/install.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"Darwin telepítő még nincs implementálva"* ]]
}

@test "install.sh FreeBSD esetén az os/freebsd.sh szkriptet futtatja" {
    printf '#!/bin/sh\necho "FreeBSD"\n' > "$BATS_TEST_TMPDIR/bin/uname"
    chmod +x "$BATS_TEST_TMPDIR/bin/uname"

    run "$REPO_ROOT/install.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"FreeBSD telepítő még nincs implementálva"* ]]
}

@test "install.sh hibával áll le, ha a cél szkript hiányzik" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    rm -f "$tmp_repo/os/freebsd.sh"

    printf '#!/bin/sh\necho "FreeBSD"\n' > "$BATS_TEST_TMPDIR/bin/uname"
    chmod +x "$BATS_TEST_TMPDIR/bin/uname"

    run "$tmp_repo/install.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"Hiányzó szkript"* ]]
}

@test "install.sh akkor is futtatja a cél szkriptet, ha nincs +x jogosultsága" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    chmod -x "$tmp_repo/os/freebsd.sh"

    printf '#!/bin/sh\necho "FreeBSD"\n' > "$BATS_TEST_TMPDIR/bin/uname"
    chmod +x "$BATS_TEST_TMPDIR/bin/uname"

    run "$tmp_repo/install.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"FreeBSD telepítő még nincs implementálva"* ]]
}

@test "install.sh Linux esetén továbbadja az argumentumokat az os/linux.sh-nak" {
    if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
        skip "WSL hoston a /proc/version mindig WSL-t jelez"
    fi

    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    printf '#!/usr/bin/env bash\necho "ARGS:$*"\n' > "$tmp_repo/os/linux.sh"
    chmod +x "$tmp_repo/os/linux.sh"

    printf '#!/bin/sh\necho "Linux"\n' > "$BATS_TEST_TMPDIR/bin/uname"
    chmod +x "$BATS_TEST_TMPDIR/bin/uname"

    unset WSL_DISTRO_NAME WSL_INTEROP
    run "$tmp_repo/install.sh" --server

    [ "$status" -eq 0 ]
    [ "$output" = "ARGS:--server" ]
}

@test "install.sh WSL környezetben az os/wsl.sh szkriptet futtatja" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    printf '#!/usr/bin/env bash\necho "WSL_ARGS:$*"\n' > "$tmp_repo/os/wsl.sh"
    chmod +x "$tmp_repo/os/wsl.sh"

    printf '#!/bin/sh\necho "Linux"\n' > "$BATS_TEST_TMPDIR/bin/uname"
    chmod +x "$BATS_TEST_TMPDIR/bin/uname"

    WSL_DISTRO_NAME="Ubuntu" run "$tmp_repo/install.sh" --wsl

    [ "$status" -eq 0 ]
    [ "$output" = "WSL_ARGS:--wsl" ]
}

@test "os/wsl.sh hibával áll le érvénytelen kapcsoló esetén" {
    run "$REPO_ROOT/os/wsl.sh" --invalid

    [ "$status" -eq 1 ]
    [[ "$output" == *"Használat:"* ]]
}

@test "os/linux.sh hibával áll le érvénytelen profil kapcsoló esetén" {
    run "$REPO_ROOT/os/linux.sh" --invalid

    [ "$status" -eq 1 ]
    [[ "$output" == *"Használat:"* ]]
}

@test "os/linux.sh hibával áll le ismeretlen csomagkezelő esetén" {
    local isolated_bin="$BATS_TEST_TMPDIR/isolated_bin"
    mkdir -p "$isolated_bin"
    for cmd in bash dirname cd pwd cat echo grep rm mkdir chmod; do
        local p
        p="$(command -v "$cmd")"
        ln -sf "$p" "$isolated_bin/$cmd"
    done

    PATH="$isolated_bin" run /bin/bash "$REPO_ROOT/os/linux.sh" --server

    [ "$status" -eq 1 ]
    [[ "$output" == *"Nem támogatott csomagkezelő"* ]]
}

@test "os/linux.sh nem-interaktív módban DISPLAY nélkül server profilt választ és lefuttatja a teljes folyamatot" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    local log_file="$BATS_TEST_TMPDIR/calls.log"

    # Mock parancsok a teljes telepítéshez hálózat és root nélkül
    cat << EOF > "$BATS_TEST_TMPDIR/bin/sudo"
#!/usr/bin/env bash
echo "sudo \$*" >> "$log_file"
exec env "\$@"
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/apt"
#!/usr/bin/env bash
echo "apt \$*" >> "$log_file"
exit 0
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/curl"
#!/usr/bin/env bash
echo "curl \$*" >> "$log_file"
echo "echo OMZ_INSTALLER"
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/git"
#!/usr/bin/env bash
echo "git \$*" >> "$log_file"
# A legutolsó argumentum a célmappa
dest="\${@: -1}"
mkdir -p "\$dest"
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/chsh"
#!/usr/bin/env bash
echo "chsh \$*" >> "$log_file"
exit 0
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/tldr"
#!/usr/bin/env bash
echo "tldr \$*" >> "$log_file"
exit 0
EOF
    chmod +x "$BATS_TEST_TMPDIR/bin/"*

    DISPLAY="" WAYLAND_DISPLAY="" run "$tmp_repo/os/linux.sh" < /dev/null

    [ "$status" -eq 0 ]
    [[ "$output" == *"Kiválasztott profil: server"* ]]
    [[ "$output" == *"Kész (server profil)!"* ]]
    # Oh My Zsh telepítő lefutott (mert link_configs.sh nem hozta létre előtte a ~/.oh-my-zsh-t!)
    grep -q "curl .*ohmyzsh" "$log_file"
    # Server csomag (ufw) telepítve, desktop csomag (gimp/terminator) nem
    grep -q "apt install -y ufw" "$log_file"
    ! grep -q "apt install -y terminator" "$log_file"
    # Symlinkek és binárisok elkészültek
    [ -L "$HOME/.zshrc" ]
    [ -x "$HOME/bin/error_teszt" ]
    grep -q 'export MY_SETTINGS_PROFILE="server"' "$HOME/.my_settings_env"
}

@test "os/linux.sh jelentést ad a sikertelen csomagokról és 0-val lép ki" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash sh env dirname basename cd pwd ls mkdir rm mv ln cp cat grep echo id; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done

    printf '#!/usr/bin/env bash\nexec env "$@"\n' > "$BATS_TEST_TMPDIR/bin/sudo"
    # Minden apt install hibázik (kivéve update/upgrade)
    cat << 'EOF' > "$BATS_TEST_TMPDIR/bin/apt"
#!/usr/bin/env bash
if [[ "$1" == "install" ]]; then
  exit 1
fi
exit 0
EOF
    printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/chsh"
    # Előre létrehozott OMZ és pluginok, hogy ne hívjon hálózatot
    mkdir -p "$HOME/.oh-my-zsh/custom/themes" "$HOME/.oh-my-zsh/custom/plugins"
    for p in zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search zsh-z you-should-use fzf-tab zsh-completions zsh-autopair; do
        mkdir -p "$HOME/.oh-my-zsh/custom/plugins/$p"
    done
    mkdir -p "$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
    chmod +x "$BATS_TEST_TMPDIR/bin/"*

    DISPLAY="" WAYLAND_DISPLAY="" PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" \
        run "$tmp_repo/os/linux.sh" --server < /dev/null

    [ "$status" -eq 0 ]
    [[ "$output" == *"Nem települt:"* ]]
    [[ "$output" == *"ufw"* ]]
}

@test "os/linux.sh --desktop X11-gyel telepíti az asztali, X11, flatpak és extra csomagokat" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    local log_file="$BATS_TEST_TMPDIR/desktop.log"
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash sh env dirname basename cd pwd ls mkdir rm mv ln cp cat grep echo id uname jq chmod; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done

    cat << EOF > "$BATS_TEST_TMPDIR/bin/sudo"
#!/usr/bin/env bash
exec env "\$@"
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/apt"
#!/usr/bin/env bash
echo "apt \$*" >> "$log_file"
if [[ "\$*" == *"espanso.deb"* ]]; then
  printf '#!/usr/bin/env bash\necho "espanso %s" >> "%s"\n' '\$*' "$log_file" > "$BATS_TEST_TMPDIR/bin/espanso"
  chmod +x "$BATS_TEST_TMPDIR/bin/espanso"
fi
exit 0
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/flatpak"
#!/usr/bin/env bash
echo "flatpak \$*" >> "$log_file"
exit 0
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/curl"
#!/usr/bin/env bash
echo "curl \$*" >> "$log_file"
out=""
prev=""
for arg in "\$@"; do
  if [[ "\$prev" == "-o" ]]; then
    out="\$arg"
  fi
  prev="\$arg"
done
if [[ -n "\$out" ]]; then
  printf 'dummy' > "\$out"
elif [[ "\$*" == *"api.github.com/repos/jesseduffield/lazygit"* ]]; then
  echo '{"tag_name":"v0.44.1"}'
fi
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/tar"
#!/usr/bin/env bash
echo "tar \$*" >> "$log_file"
if [[ "\$*" == *"-xf"* ]]; then
  prev=""
  for arg in "\$@"; do
    if [[ "\$prev" == "-C" ]]; then
      touch "\$arg/JetBrainsMono.ttf"
    fi
    prev="\$arg"
  done
fi
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/fc-cache"
#!/usr/bin/env bash
echo "fc-cache \$*" >> "$log_file"
EOF
    for extra in chsh tldr; do
        printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/$extra"
    done
    mkdir -p "$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
    for p in zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search zsh-z you-should-use fzf-tab zsh-completions zsh-autopair; do
        mkdir -p "$HOME/.oh-my-zsh/custom/plugins/$p"
    done
    chmod +x "$BATS_TEST_TMPDIR/bin/"*

    XDG_SESSION_TYPE="x11" WAYLAND_DISPLAY="" DISPLAY=":0" PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" \
        run "$tmp_repo/os/linux.sh" --desktop < /dev/null

    [ "$status" -eq 0 ]
    [[ "$output" == *"Kiválasztott profil: desktop"* ]]
    [[ "$output" == *"Megjelenítő protokoll: x11"* ]]
    grep -q "apt install -y terminator" "$log_file"
    grep -q "apt install -y numlockx" "$log_file"
    grep -q "apt install -y guake" "$log_file"
    grep -q "apt install -y xclip" "$log_file"
    ! grep -q "apt install -y wl-clipboard" "$log_file"
    grep -q "flatpak install -y flathub org.gimp.GIMP org.remmina.Remmina" "$log_file"
    grep -q "espanso-debian-x11-amd64.deb" "$log_file"
    grep -q "espanso service register" "$log_file"
    grep -q "espanso start" "$log_file"
    grep -q "uex_amd64.deb" "$log_file"
    grep -q "lazygit_0.44.1_Linux_" "$log_file"
    grep -q "tar -xz -C /usr/local/bin lazygit" "$log_file"
    grep -q "JetBrainsMono.tar.xz" "$log_file"
    grep -q "fc-cache -f $HOME/.local/share/fonts/JetBrainsMono" "$log_file"
    [ -L "$HOME/.config/terminator/config" ]
    grep -q 'export MY_SETTINGS_PROFILE="desktop"' "$HOME/.my_settings_env"
}

@test "os/linux.sh --desktop Wayland-del csak Wayland csomagokat telepít, X11 csomagokat nem" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    local log_file="$BATS_TEST_TMPDIR/wayland_desktop.log"
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash sh env dirname basename cd pwd ls mkdir rm mv ln cp cat grep echo id uname jq chmod; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done

    cat << EOF > "$BATS_TEST_TMPDIR/bin/sudo"
#!/usr/bin/env bash
exec env "\$@"
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/apt"
#!/usr/bin/env bash
echo "apt \$*" >> "$log_file"
if [[ "\$*" == *"espanso.deb"* ]]; then
  printf '#!/usr/bin/env bash\necho "espanso %s" >> "%s"\n' '\$*' "$log_file" > "$BATS_TEST_TMPDIR/bin/espanso"
  chmod +x "$BATS_TEST_TMPDIR/bin/espanso"
fi
exit 0
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/curl"
#!/usr/bin/env bash
echo "curl \$*" >> "$log_file"
out=""
prev=""
for arg in "\$@"; do
  if [[ "\$prev" == "-o" ]]; then
    out="\$arg"
  fi
  prev="\$arg"
done
if [[ -n "\$out" ]]; then
  printf 'dummy' > "\$out"
elif [[ "\$*" == *"api.github.com/repos/jesseduffield/lazygit"* ]]; then
  echo '{"tag_name":"v0.44.1"}'
fi
EOF
    for extra in flatpak tar fc-cache chsh tldr; do
        printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/$extra"
    done
    mkdir -p "$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
    for p in zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search zsh-z you-should-use fzf-tab zsh-completions zsh-autopair; do
        mkdir -p "$HOME/.oh-my-zsh/custom/plugins/$p"
    done
    chmod +x "$BATS_TEST_TMPDIR/bin/"*

    # XWayland esetet is szimulálunk: XDG_SESSION_TYPE üres, WAYLAND_DISPLAY és DISPLAY is beállítva
    XDG_SESSION_TYPE="" WAYLAND_DISPLAY="wayland-0" DISPLAY=":0" PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" \
        run "$tmp_repo/os/linux.sh" --desktop < /dev/null

    [ "$status" -eq 0 ]
    [[ "$output" == *"Megjelenítő protokoll: wayland"* ]]
    grep -q "apt install -y wl-clipboard" "$log_file"
    grep -q "apt install -y waypipe" "$log_file"
    grep -q "apt install -y expect" "$log_file"
    grep -q "apt install -y tlp" "$log_file"
    grep -q "espanso-debian-wayland-amd64.deb" "$log_file"
    ! grep -q "apt install -y numlockx" "$log_file"
    ! grep -q "apt install -y guake" "$log_file"
    ! grep -q "apt install -y xclip" "$log_file"
    ! grep -q "apt install -y pandoc" "$log_file"
    ! grep -q "apt install -y texlive-latex-extra" "$log_file"
    ! grep -q "espanso-debian-x11-amd64.deb" "$log_file"
}

@test "os/linux.sh --help kiírja a súgót, --extras és --extras-only telepíti a nagy csomagokat" {
    run "$REPO_ROOT/os/linux.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--extras"* ]]
    [[ "$output" == *"--extras-only"* ]]

    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    local log_file="$BATS_TEST_TMPDIR/extras.log"
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash sh env dirname basename cd pwd ls mkdir rm mv ln cp cat grep echo id uname chmod; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done

    printf '#!/usr/bin/env bash\nexec env "$@"\n' > "$BATS_TEST_TMPDIR/bin/sudo"
    cat << EOF > "$BATS_TEST_TMPDIR/bin/apt"
#!/usr/bin/env bash
echo "apt \$*" >> "$log_file"
exit 0
EOF
    chmod +x "$BATS_TEST_TMPDIR/bin/"*

    # --extras-only: csak a nagy extra csomagokat telepíti, az alap csomagokat és a zsh/config lépéseket kihagyja
    PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" run "$tmp_repo/os/linux.sh" --extras-only

    [ "$status" -eq 0 ]
    [[ "$output" == *"Kész (extra csomagok)!"* ]]
    grep -q "apt install -y pandoc" "$log_file"
    grep -q "apt install -y texlive-latex-extra" "$log_file"
    grep -q "apt install -y czkawka-cli" "$log_file"
    ! grep -q "apt install -y terminator" "$log_file"
    ! grep -q "apt install -y zsh" "$log_file"

    # --server --extras: a server csomagok mellé telepíti az extra csomagokat is
    : > "$log_file"
    printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/chsh"
    chmod +x "$BATS_TEST_TMPDIR/bin/chsh"
    mkdir -p "$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
    for p in zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search zsh-z you-should-use fzf-tab zsh-completions zsh-autopair; do
        mkdir -p "$HOME/.oh-my-zsh/custom/plugins/$p"
    done

    DISPLAY="" WAYLAND_DISPLAY="" PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" \
        run "$tmp_repo/os/linux.sh" --server --extras < /dev/null

    [ "$status" -eq 0 ]
    grep -q "apt install -y ufw" "$log_file"
    grep -q "apt install -y pandoc" "$log_file"
    grep -q "apt install -y texlive-latex-extra" "$log_file"
}

@test "os/wsl.sh --wsl telepíti a csomagokat, lazygit-et, zsh-t, konfigokat és binárisokat" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    local log_file="$BATS_TEST_TMPDIR/wsl.log"
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash sh env dirname basename cd pwd ls mkdir rm mv ln cp cat grep echo id uname jq chmod; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done

    cat << EOF > "$BATS_TEST_TMPDIR/bin/sudo"
#!/usr/bin/env bash
echo "sudo \$*" >> "$log_file"
if [[ "\${1:-}" == "-v" ]]; then
  exit 0
fi
exec "\$@"
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/apt-get"
#!/usr/bin/env bash
echo "apt-get \$*" >> "$log_file"
exit 0
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/curl"
#!/usr/bin/env bash
echo "curl \$*" >> "$log_file"
if [[ "\$*" == *"api.github.com/repos/jesseduffield/lazygit"* ]]; then
  echo '{"tag_name":"v0.44.1"}'
fi
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/tar"
#!/usr/bin/env bash
echo "tar \$*" >> "$log_file"
exit 0
EOF
    for extra in chsh tldr; do
        printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/$extra"
    done
    mkdir -p "$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
    for p in zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search zsh-z you-should-use fzf-tab zsh-completions zsh-autopair; do
        mkdir -p "$HOME/.oh-my-zsh/custom/plugins/$p"
    done
    chmod +x "$BATS_TEST_TMPDIR/bin/"*

    WSL_DISTRO_NAME="Ubuntu" PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" \
        run "$tmp_repo/os/wsl.sh" --wsl

    [ "$status" -eq 0 ]
    [[ "$output" == *"Kiválasztott profil: wsl (WSL környezet)"* ]]
    [[ "$output" == *"WSL disztribúció: Ubuntu"* ]]
    grep -q "apt-get update" "$log_file"
    grep -q "apt-get upgrade -y" "$log_file"
    grep -q "apt-get install -y ca-certificates tar mc zsh" "$log_file"
    grep -q "tar -xz -C /usr/local/bin lazygit" "$log_file"
    [ -L "$HOME/.zshrc" ]
    grep -q 'export MY_SETTINGS_PROFILE="wsl"' "$HOME/.my_settings_env"
}

@test "os/wsl.sh --server csoportos hiba esetén egyenként telepít és jelenti a kihagyott csomagokat" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    local log_file="$BATS_TEST_TMPDIR/wsl_fallback.log"
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash sh env dirname basename cd pwd ls mkdir rm mv ln cp cat grep echo id uname chmod; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done

    cat << EOF > "$BATS_TEST_TMPDIR/bin/sudo"
#!/usr/bin/env bash
if [[ "\${1:-}" == "-v" ]]; then exit 0; fi
exec "\$@"
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/apt-get"
#!/usr/bin/env bash
echo "apt-get \$*" >> "$log_file"
if [[ "\$1" == "install" ]]; then
  # Csoportos telepítésnél elbukik, egyenként csak a 'sl' bukik el
  if [[ "\$#" -gt 3 ]] || [[ "\$3" == "sl" ]]; then
    exit 1
  fi
fi
exit 0
EOF
    printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/chsh"
    mkdir -p "$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
    for p in zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search zsh-z you-should-use fzf-tab zsh-completions zsh-autopair; do
        mkdir -p "$HOME/.oh-my-zsh/custom/plugins/$p"
    done
    chmod +x "$BATS_TEST_TMPDIR/bin/"*

    PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" run "$tmp_repo/os/wsl.sh" --server

    [ "$status" -eq 0 ]
    [[ "$output" == *"egyenkénti telepítés következik"* ]]
    [[ "$output" == *"Nem települt (kihagyva): sl"* ]]
    grep -q "apt-get install -y zsh" "$log_file"
    grep -q 'export MY_SETTINGS_PROFILE="server"' "$HOME/.my_settings_env"
}

@test "os/wsl.sh hibával áll le, ha nem root és nincs sudo, vagy ismeretlen a csomagkezelő" {
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash dirname cd pwd echo; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done
    printf '#!/bin/sh\necho 1000\n' > "$clean_bin/id"
    chmod +x "$clean_bin/id"

    PATH="$clean_bin" run /bin/bash "$REPO_ROOT/os/wsl.sh" --wsl
    [ "$status" -eq 1 ]
    [[ "$output" == *"nincs 'sudo' telepítve"* ]]

    printf '#!/bin/sh\necho 0\n' > "$clean_bin/id"
    chmod +x "$clean_bin/id"
    PATH="$clean_bin" run /bin/bash "$REPO_ROOT/os/wsl.sh" --wsl
    [ "$status" -eq 1 ]
    [[ "$output" == *"Nem támogatott csomagkezelő"* ]]
}

@test "bootstrap.sh frissíti a meglévő repót és továbbadja a kapcsolókat az install.sh-nak" {
    mkdir -p "$HOME/my_settings/.git"
    printf '#!/usr/bin/env bash\necho "INSTALL:$*"\n' > "$HOME/my_settings/install.sh"
    chmod +x "$HOME/my_settings/install.sh"

    local git_log="$BATS_TEST_TMPDIR/git.log"
    cat << EOF > "$BATS_TEST_TMPDIR/bin/git"
#!/usr/bin/env bash
echo "git \$*" >> "$git_log"
exit 0
EOF
    chmod +x "$BATS_TEST_TMPDIR/bin/git"

    run "$REPO_ROOT/bootstrap.sh" --server

    [ "$status" -eq 0 ]
    grep -q "pull --ff-only" "$git_log"
    [[ "$output" == *"INSTALL:--server"* ]]
}

@test "bootstrap.sh klónozza a repót, ha még nem létezik" {
    local git_log="$BATS_TEST_TMPDIR/git.log"
    cat << EOF > "$BATS_TEST_TMPDIR/bin/git"
#!/usr/bin/env bash
echo "git \$*" >> "$git_log"
if [[ "\$1" == "clone" ]]; then
  mkdir -p "\$3"
  printf '#!/usr/bin/env bash\necho "CLONED_INSTALL:\$*"\n' > "\$3/install.sh"
  chmod +x "\$3/install.sh"
fi
exit 0
EOF
    chmod +x "$BATS_TEST_TMPDIR/bin/git"

    run "$REPO_ROOT/bootstrap.sh" --desktop

    [ "$status" -eq 0 ]
    grep -q "clone .*my_settings" "$git_log"
    [[ "$output" == *"CLONED_INSTALL:--desktop"* ]]
}

@test "bootstrap.sh telepíti a hiányzó git-et apt-tal, klónoz és elindítja az install.sh-t" {
    local log_file="$BATS_TEST_TMPDIR/bootstrap_apt.log"
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash env mkdir chmod echo cat; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done

    cat << EOF > "$BATS_TEST_TMPDIR/bin/sudo"
#!/usr/bin/env bash
exec env "\$@"
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/apt"
#!/usr/bin/env bash
echo "apt \$*" >> "$log_file"
if [[ "\$*" == *"install -y git"* ]]; then
  cat << 'GIT' > "$BATS_TEST_TMPDIR/bin/git"
#!/usr/bin/env bash
echo "git \$*" >> "$log_file"
if [[ "\$1" == "clone" ]]; then
  mkdir -p "\$3"
  printf '#!/usr/bin/env bash\necho "BOOT_INSTALL:\$*"\n' > "\$3/install.sh"
  chmod +x "\$3/install.sh"
fi
GIT
  chmod +x "$BATS_TEST_TMPDIR/bin/git"
fi
EOF
    chmod +x "$BATS_TEST_TMPDIR/bin/sudo" "$BATS_TEST_TMPDIR/bin/apt"

    PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" run "$REPO_ROOT/bootstrap.sh" --server

    [ "$status" -eq 0 ]
    grep -q "apt update" "$log_file"
    grep -q "apt install -y git" "$log_file"
    grep -q "git clone .*my_settings" "$log_file"
    [[ "$output" == *"BOOT_INSTALL:--server"* ]]
}

@test "bootstrap.sh hibával áll le, ha nincs git és csomagkezelő sem" {
    local isolated_bin="$BATS_TEST_TMPDIR/isolated_bin"
    mkdir -p "$isolated_bin"
    for cmd in bash echo; do
        ln -sf "$(command -v "$cmd")" "$isolated_bin/$cmd"
    done

    PATH="$isolated_bin" run /bin/bash "$REPO_ROOT/bootstrap.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"Telepítsd a git-et manuálisan"* ]]
}

@test "os/linux.sh --desktop ASUS NumberPad laptopon automatikusan letölti és elindítja a drivert, más gépen kihagyja" {
    local tmp_repo
    tmp_repo="$(create_temp_repo)"
    local log_file="$BATS_TEST_TMPDIR/numberpad.log"
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    mkdir -p "$clean_bin"
    for cmd in bash sh env dirname basename cd pwd ls mkdir rm mv ln cp cat grep echo id uname jq chmod touch mktemp; do
        ln -sf "$(command -v "$cmd")" "$clean_bin/$cmd"
    done

    printf '#!/usr/bin/env bash\nexec env "$@"\n' > "$BATS_TEST_TMPDIR/bin/sudo"
    for cmd in apt flatpak tar fc-cache chsh tldr; do
        printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/$cmd"
    done
    cat << EOF > "$BATS_TEST_TMPDIR/bin/curl"
#!/usr/bin/env bash
out="" ; prev=""
for arg in "\$@"; do
  [[ "\$prev" == "-o" ]] && out="\$arg"
  prev="\$arg"
done
if [[ -n "\$out" ]]; then
  printf 'dummy' > "\$out"
elif [[ "\$*" == *"api.github.com/repos/jesseduffield/lazygit"* ]]; then
  echo '{"tag_name":"v0.44.1"}'
fi
EOF
    cat << EOF > "$BATS_TEST_TMPDIR/bin/git"
#!/usr/bin/env bash
echo "git \$*" >> "$log_file"
if [[ "\$1" == "clone" ]]; then
  dest="\${@: -1}"
  mkdir -p "\$dest"
  printf '#!/usr/bin/env bash\necho "NUMBERPAD_INSTALL_RAN" >> "%s"\n' "$log_file" > "\$dest/install.sh"
  chmod +x "\$dest/install.sh"
fi
EOF
    chmod +x "$BATS_TEST_TMPDIR/bin/"*
    mkdir -p "$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
    for p in zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search zsh-z you-should-use fzf-tab zsh-completions zsh-autopair; do
        mkdir -p "$HOME/.oh-my-zsh/custom/plugins/$p"
    done

    local dmi_file="$BATS_TEST_TMPDIR/sys_vendor"
    local input_file="$BATS_TEST_TMPDIR/input_devices"
    local np_dir="$BATS_TEST_TMPDIR/installed_np"

    # 1. ASUS + NumberPad touchpad -> telepít
    echo "ASUSTeK COMPUTER INC." > "$dmi_file"
    printf 'N: Name="ASUE140D:00 04F3:31B9 Touchpad"\n' > "$input_file"

    DMI_VENDOR_FILE="$dmi_file" INPUT_DEVICES_FILE="$input_file" NUMBERPAD_INSTALL_DIR="$np_dir" \
        NUMBERPAD_FORCE_INSTALL=1 XDG_SESSION_TYPE="wayland" \
        PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" run "$tmp_repo/os/linux.sh" --desktop

    [ "$status" -eq 0 ]
    grep -q "asus-numberpad-driver" "$log_file"
    grep -q "NUMBERPAD_INSTALL_RAN" "$log_file"

    # 2. Már telepített -> kihagyja
    : > "$log_file"
    mkdir -p "$np_dir"
    DMI_VENDOR_FILE="$dmi_file" INPUT_DEVICES_FILE="$input_file" NUMBERPAD_INSTALL_DIR="$np_dir" \
        NUMBERPAD_FORCE_INSTALL=1 XDG_SESSION_TYPE="wayland" \
        PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" run "$tmp_repo/os/linux.sh" --desktop

    [ "$status" -eq 0 ]
    ! grep -q "NUMBERPAD_INSTALL_RAN" "$log_file"

    # 3. Nem ASUS gép -> kihagyja
    rmdir "$np_dir"
    echo "LENOVO" > "$dmi_file"
    DMI_VENDOR_FILE="$dmi_file" INPUT_DEVICES_FILE="$input_file" NUMBERPAD_INSTALL_DIR="$np_dir" \
        NUMBERPAD_FORCE_INSTALL=1 XDG_SESSION_TYPE="wayland" \
        PATH="$BATS_TEST_TMPDIR/bin:$clean_bin" run "$tmp_repo/os/linux.sh" --desktop

    [ "$status" -eq 0 ]
    ! grep -q "NUMBERPAD_INSTALL_RAN" "$log_file"
}

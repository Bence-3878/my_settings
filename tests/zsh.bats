#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

@test "zsh konfigurációs fájlok szintaxisa hibátlan (zsh -n)" {
    local files=(
        "$REPO_ROOT/zsh/zshrc"
        "$REPO_ROOT/zsh/aliases.zsh"
        "$REPO_ROOT/zsh/aliases.wayland.zsh"
        "$REPO_ROOT/zsh/aliases.x11.zsh"
        "$REPO_ROOT/zsh/aliases.local.zsh.example"
        "$REPO_ROOT/zsh/themes/my.zsh-theme"
        "$REPO_ROOT/zsh/themes/p10k.zsh-theme"
    )
    [[ -f "$REPO_ROOT/zsh/aliases.local.zsh" ]] && files+=("$REPO_ROOT/zsh/aliases.local.zsh")

    run zsh -n "${files[@]}"

    [ "$status" -eq 0 ]
}

@test "aliases.zsh va és új globális aliasok megfelelően működnek" {
    local work="$BATS_TEST_TMPDIR/venv_proj"
    mkdir -p "$work/.venv/bin"
    printf 'export TEST_VENV_ACTIVE=1\n' > "$work/.venv/bin/activate"

    run zsh -c "
        cd '$work'
        source '$REPO_ROOT/zsh/aliases.zsh'
        va
        echo \"VENV=\$TEST_VENV_ACTIVE\"
        alias df
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"VENV=1"* ]]
    [[ "$output" == *"df='df -h'"* ]]

    run zsh -c "cd '$BATS_TEST_TMPDIR' && source '$REPO_ROOT/zsh/aliases.zsh' && va"
    [ "$status" -eq 1 ]
}

@test "zshrc tartalmazza az aliases.zsh betöltését" {
    grep -q 'aliases\.zsh' "$REPO_ROOT/zsh/zshrc"
}

@test "aliases.zsh mkcd létrehozza a mappát és belép, üres paraméternél 1-gyel kilép" {
    local target="$BATS_TEST_TMPDIR/a/b/c"

    run zsh -c "source '$REPO_ROOT/zsh/aliases.zsh' && mkcd '$target' && pwd"

    [ "$status" -eq 0 ]
    [ "$output" = "$target" ]
    [ -d "$target" ]

    run zsh -c "source '$REPO_ROOT/zsh/aliases.zsh' && mkcd"
    [ "$status" -eq 1 ]
}

@test "aliases.zsh Debian/Ubuntu batcat és fdfind aliasokat állít be, ha bat/fd nincs" {
    local clean_bin="$BATS_TEST_TMPDIR/clean_bin"
    local zsh_bin
    zsh_bin="$(command -v zsh)"
    mkdir -p "$clean_bin"
    printf '#!/bin/sh\nexit 0\n' > "$clean_bin/batcat"
    printf '#!/bin/sh\nexit 0\n' > "$clean_bin/fdfind"
    chmod +x "$clean_bin/batcat" "$clean_bin/fdfind"

    PATH="$clean_bin" run "$zsh_bin" -c "
        source '$REPO_ROOT/zsh/aliases.zsh'
        alias bat
        alias cat
        alias fd
    "

    [ "$status" -eq 0 ]
    [[ "$output" == *"bat=batcat"* ]]
    [[ "$output" == *"cat='batcat --paging=never'"* ]]
    [[ "$output" == *"fd=fdfind"* ]]
}

@test "aliases.zsh clip alias a megjelenítő protokoll (wayland/x11) szerint választ eszközt" {
    local clean_bin="$BATS_TEST_TMPDIR/clip_bin"
    local zsh_bin
    zsh_bin="$(command -v zsh)"
    mkdir -p "$clean_bin"
    printf '#!/bin/sh\nexit 0\n' > "$clean_bin/wl-copy"
    printf '#!/bin/sh\nexit 0\n' > "$clean_bin/xclip"
    chmod +x "$clean_bin/wl-copy" "$clean_bin/xclip"

    XDG_SESSION_TYPE="wayland" WAYLAND_DISPLAY="" DISPLAY=":0" PATH="$clean_bin" \
        run "$zsh_bin" -c "source '$REPO_ROOT/zsh/aliases.zsh' && alias clip"
    [ "$status" -eq 0 ]
    [[ "$output" == *"clip=wl-copy"* ]]

    XDG_SESSION_TYPE="x11" WAYLAND_DISPLAY="" DISPLAY=":0" PATH="$clean_bin" \
        run "$zsh_bin" -c "source '$REPO_ROOT/zsh/aliases.zsh' && alias clip"
    [ "$status" -eq 0 ]
    [[ "$output" == *"clip='xclip -selection clipboard'"* ]]

    XDG_SESSION_TYPE="" WAYLAND_DISPLAY="wayland-0" DISPLAY=":0" PATH="$clean_bin" \
        run "$zsh_bin" -c "source '$REPO_ROOT/zsh/aliases.zsh' && alias clip"
    [ "$status" -eq 0 ]
    [[ "$output" == *"clip=wl-copy"* ]]

    XDG_SESSION_TYPE="tty" WAYLAND_DISPLAY="" DISPLAY="localhost:10.0" PATH="$clean_bin" \
        run "$zsh_bin" -c "source '$REPO_ROOT/zsh/aliases.zsh' && alias clip"
    [ "$status" -eq 0 ]
    [[ "$output" == *"clip='xclip -selection clipboard'"* ]]

    XDG_SESSION_TYPE="tty" WAYLAND_DISPLAY="" DISPLAY="" PATH="$clean_bin" \
        run "$zsh_bin" -c "source '$REPO_ROOT/zsh/aliases.zsh' && alias clip"
    [ "$status" -ne 0 ]

    # Wayland + tee (unbuffer nélkül): alias clip='tee >(wl-copy)', függvény nem jön létre
    printf '#!/bin/sh\nexit 0\n' > "$clean_bin/tee"
    chmod +x "$clean_bin/tee"
    XDG_SESSION_TYPE="wayland" WAYLAND_DISPLAY="" DISPLAY="" PATH="$clean_bin" \
        run "$zsh_bin" -c "source '$REPO_ROOT/zsh/aliases.zsh' && alias clip && (( ! \$+functions[clip] ))"
    [ "$status" -eq 0 ]
    [[ "$output" == *"clip='tee >(wl-copy)'"* ]]

    # Wayland + wl-copy + unbuffer + tee + sed: clip függvény és 'clip ' alias jön létre
    printf '#!/bin/sh\nexit 0\n' > "$clean_bin/unbuffer"
    printf '#!/bin/sh\nexit 0\n' > "$clean_bin/sed"
    chmod +x "$clean_bin/unbuffer" "$clean_bin/sed"
    XDG_SESSION_TYPE="wayland" WAYLAND_DISPLAY="" DISPLAY="" PATH="$clean_bin" \
        run "$zsh_bin" -c "source '$REPO_ROOT/zsh/aliases.zsh' && (( \$+functions[clip] )) && alias clip"
    [ "$status" -eq 0 ]
    [[ "$output" == *"clip='clip '"* ]]
}

@test "aliases.zsh zhelp kilistázza az aktív pluginokat és leírásukat" {
    run zsh -c "
        plugins=(git fzf-tab ismeretlen-plugin)
        source '$REPO_ROOT/zsh/aliases.zsh'
        zhelp
    "

    [ "$status" -eq 0 ]
    [[ "$output" == *"Aktív Zsh pluginok:"* ]]
    [[ "$output" == *"git"* ]]
    [[ "$output" == *"Git aliasok"* ]]
    [[ "$output" == *"ismeretlen-plugin"* ]]
    [[ "$output" == *"(nincs leírás)"* ]]
}

@test "my.zsh-theme prompt_virtualenv kezeli a .venv szülő mappát, sima nevet, %-jelet és a conda-t" {
    run zsh -c "
        source '$REPO_ROOT/zsh/themes/my.zsh-theme'
        VIRTUAL_ENV='/tmp/my_project/.venv'
        CONDA_DEFAULT_ENV=''
        prompt_virtualenv
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"py:my_project"* ]]

    run zsh -c "
        source '$REPO_ROOT/zsh/themes/my.zsh-theme'
        VIRTUAL_ENV='/tmp/envs/100%custom'
        CONDA_DEFAULT_ENV=''
        prompt_virtualenv
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"py:100%%custom"* ]]

    run zsh -c "
        source '$REPO_ROOT/zsh/themes/my.zsh-theme'
        VIRTUAL_ENV=''
        CONDA_DEFAULT_ENV='ml-env'
        prompt_virtualenv
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"py:ml-env"* ]]
}

@test "my.zsh-theme build_rprompt jelzi a hibakódot, formázza a futási időt és elrejti őket 0/rövid parancsnál" {
    run zsh -c "
        source '$REPO_ROOT/zsh/themes/my.zsh-theme'
        _MY_CMD_ELAPSED=125
        build_rprompt 42
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"✘ 42"* ]]
    [[ "$output" == *"⏱ 2m 5s"* ]]

    run zsh -c "
        source '$REPO_ROOT/zsh/themes/my.zsh-theme'
        _MY_CMD_ELAPSED=3665
        build_rprompt 0
    "
    [ "$status" -eq 0 ]
    [[ "$output" != *"✘"* ]]
    [[ "$output" == *"⏱ 1h 1m 5s"* ]]

    run zsh -c "
        source '$REPO_ROOT/zsh/themes/my.zsh-theme'
        _MY_CMD_ELAPSED=1
        build_rprompt 0
    "
    [ "$status" -eq 0 ]
    [[ "$output" != *"✘"* ]]
    [[ "$output" != *"⏱"* ]]
}

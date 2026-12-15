# my_settings – Linux Setup & Dotfiles

Disztrófüggetlen Linux (valamint WSL, macOS, FreeBSD) telepítő- és konfigurációs (dotfiles) gyűjtemény. A célja, hogy újratelepítéskor vagy egy új gép (laptop, asztali gép, Raspberry Pi szerver) beüzemelésekor egyetlen paranccsal felkerüljenek a szükséges programok, a Zsh környezet, a saját téma, az aliasok, a terminálbeállítások és a saját binárisok.

---

## Támogatott rendszerek

A telepítő (`install.sh` → `os/*.sh`) automatikusan felismeri a rendszert és a csomagkezelőt:
* **Debian / Ubuntu / Raspberry Pi OS** (`apt`)
* **Fedora / RHEL-alapú rendszerek** (`dnf`)
* **Arch Linux / Manjaro / EndeavourOS** (`pacman`)
* **openSUSE** (`zypper`)
* **WSL / macOS / FreeBSD** (`os/wsl.sh`, `os/macos.sh`, `os/freebsd.sh`, valamint `setup_wsl.ps1`)

A grafikus alkalmazások telepítése Linux desktopon **Flatpak** alapon történik, így nem kell disztrónként eltérő csomagnevekkel foglalkozni.

---

## Telepítés

### Automatikus profilfelismeréssel (megerősítéssel)
```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Bence-3878/my_settings/master/bootstrap.sh)"
```

### Közvetlen profillal
**Asztali gép / laptop:**
```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Bence-3878/my_settings/master/bootstrap.sh)" -- --desktop
```

**Asztali gép / laptop (opcionális nagy extra csomagokkal: `pandoc`, LaTeX, `pdfpc`, `czkawka-cli`):**
```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Bence-3878/my_settings/master/bootstrap.sh)" -- --desktop --extras
```

**Csak a ritkán használt nagy extra csomagok utólagos telepítése:**
```bash
bash ./install.sh --extras-only
```

**Szerver / Raspberry Pi:**
```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Bence-3878/my_settings/master/bootstrap.sh)" -- --server
```

---

## Profilok működése

Ha nem adsz meg kapcsolót, az `os/linux.sh` automatikusan javasol egy profilt (ha nincs grafikus felület vagy Raspberry Pi-t észlel, akkor `server`, különben `desktop`), majd rákérdez.

| Funkció / Csomagcsoport | `server` | `desktop` |
| :--- | :---: | :---: |
| Alap CLI eszközök (`mc`, `zsh`, `git`, `fzf`, `btop`, `tmux`, `micro`, `eza`, `fastfetch`, `tldr`, `bat`, stb.) | ✅ | ✅ |
| SSH szerver (`openssh-server`) | ✅ | ✅ |
| Tűzfal (`ufw` / `gufw`) | `ufw` | `gufw` |
| Automatikus `tmux` indítás SSH/terminál belépéskor | ✅ | ❌ |
| Asztali & fejlesztői csomagok (`gcc`, `clang`, `gdb`, `terminator`, `wine`, `git-cola`, `mplayer`, stb.) | ❌ | ✅ |
| X11-specifikus eszközök (`numlockx`, `guake`, `xclip`) | ❌ | Csak X11 alatt |
| Wayland-specifikus eszközök (`wl-clipboard`, `waypipe`) | ❌ | Csak Wayland alatt |
| Nagy extra csomagok (`pandoc`, LaTeX, `pdfpc`, `czkawka-cli`) | `--extras` | `--extras` / `--extras-only` |
| Flatpak GUI appok (GIMP, Remmina) | ❌ | ✅ |
| Espanso (X11/Wayland detektálással) & UltraEdit (`uex`) | ❌ | ✅ |
| Terminator & `ddterm` terminálkonfigok | ❌ | ✅ |
| Oh My Zsh + pluginok + saját téma + konfig symlinkek | ✅ | ✅ |
| Saját C programok fordítása (`src/*.c` → `~/bin`) | ✅ *(ha van fordító)* | ✅ |

---

## Használat meglévő rendszeren és segédscriptek

A részscriptek külön is futtathatók a klónozott repóból:

```bash
# Teljes frissítés (repó, csomagok, OMZ/pluginok, micro, symlinkek, binárisok)
# Bekötve aliasnak is: sysup  (vagy: my-settings-update --no-system)
bash ./scripts/update.sh

# Csak Oh My Zsh és pluginok telepítése / frissítése
bash ./scripts/setup_zsh.sh

# Csak a konfigok bekötése (és ddterm dconf betöltése)
bash ./scripts/link_configs.sh desktop   # vagy: server

# Saját C binárisok újrafordítása a ~/bin mappába
bash ./scripts/build_bin.sh

# Micro szövegszerkesztő + pluginok beállítása
bash ./scripts/setup_micro.sh

# SSH X11 forwarding és távoli host felvétele
bash ./scripts/setup_ssh.sh client       # vagy: server
bash ./scripts/add_ssh_host.sh
```

### Automatikus `/etc/fstab` csatolás (`scripts/auto_fstab.sh`)
Megkeresi a még nem csatolt, érdemi adatot vagy operációs rendszert tartalmazó partíciókat, és `/mnt/<név>` alá veszi fel őket az `/etc/fstab`-ba (biztonsági mentéssel és `nofail` opcióval):
* Kihagyja az aktuális rendszerpartíciókat, az üres/rendszer-szemét partíciókat, a kis boot / EFI / MSR / recovery partíciókat, és alapból a cserélhető eszközöket is.
* Linux esetén a disztró nevével (`/mnt/ubuntu`, `/mnt/fedora`, Btrfs `@` subvolume alatt is), Windows esetén `/mnt/windows`, csak adatnál `/mnt/adat` néven csatol; több azonos esetén számoz (`/mnt/ubuntu1`, `/mnt/ubuntu2`, `/mnt/adat1`, `/mnt/adat2`).

```bash
# Előnézet módosítás nélkül
sudo bash ./scripts/auto_fstab.sh --dry-run

# Beírás az /etc/fstab-ba és azonnali csatolás
sudo bash ./scripts/auto_fstab.sh
```

*(Opciók: `-n`/`--dry-run`, `-r`/`--include-removable`, `--no-mount`, `-m`/`--min-size-mb <MB>`, `-h`/`--help`.)*

---

## Színek és terminál téma testreszabása

A terminál és a Zsh színei **három helyen** módosíthatók:

### 1. `ddterm` terminál színei (`config/ddterm.dconf`)
* **Fájl:** `config/ddterm.dconf`
* **Kulcsok:**
  * `background-color` / `foreground-color` – háttér és alapszöveg
  * `cursor-background-color` / `cursor-foreground-color` – kurzor színe
  * `bold-is-bright` – félkövér szöveg világosabb árnyalattal
  * `palette` – 16 ANSI szín (`0..7` normál, `8..15` világos): különösen a `4.` (`#89b4fa` kék – linkek/mappák), a `8.` (`#7f849c` szürke – javaslatok/halvány szöveg) és a `12.` (`#a6c8ff` világoskék) értékek számítanak az olvashatóságban.
* **Élesítés módosítás után:**
  ```bash
  dconf load /com/github/amezin/ddterm/ < ~/my_settings/config/ddterm.dconf
  ```
  *(vagy futtasd a `sysup` / `./scripts/link_configs.sh desktop` parancsot).*

### 2. `Terminator` terminál színei (`config/terminator.conf`)
* **Fájl:** `config/terminator.conf` (`[profiles] -> [[default]]` alatt)
* **Kulcsok:** `background_color`, `foreground_color`, `cursor_bg_color`, `cursor_fg_color`, `palette` (ugyanaz a 16 ANSI szín `:`-tal elválasztva). Symlinkelve van a `~/.config/terminator/config` helyre, így mentés után új ablakban azonnal él.

### 3. Zsh prompt, `ls`/`eza` és parancssor színei (`zsh/themes/my.zsh-theme`)
* **Fájl:** `zsh/themes/my.zsh-theme`
* **Prompt blokkok színei:** `MY_DIR_BG`, `MY_CONTEXT_BG`, `MY_SSH_BG`, `MY_GIT_CLEAN_BG`, `MY_GIT_DIRTY_BG`, `MY_VENV_BG` (és a hozzájuk tartozó `*_FG` változók a fájl elején).
* **`ls` / `eza` fájlszínek:** `export LS_COLORS="..."` a fájl végén (pl. `di=01;34` mappák, `ln=01;36` symlinkek, `ex=01;32` futtatható fájlok).
* **Parancssorban gépelt útvonalak színe:** `ZSH_HIGHLIGHT_STYLES[path]` és `ZSH_HIGHLIGHT_STYLES[path_prefix]` a fájl végén.
* **Élesítés módosítás után:** `reload` (vagy új terminál fül).

---

## Mappaszerkezet

```text
my_settings/
├── bootstrap.sh                  # Egyparancsos indító (git telepítés, klónozás, install.sh)
├── install.sh                    # OS-felismerő belépési pont (os/*.sh hívása)
├── setup_wsl.ps1                 # Windows/WSL előkészítő PowerShell szkript
├── assets/
│   └── done.mp3                  # Értesítő hang a beep aliashoz
├── bin/
│   └── unzip.sh                  # Saját kicsomagoló segédszkript
├── config/
│   ├── ddterm.dconf              # ddterm terminál beállítások és Catppuccin Mocha színpaletta
│   ├── fastfetch.jsonc           # Fastfetch konfiguráció
│   ├── micro/                    # Micro szerkesztő beállításai
│   ├── neofetch.conf             # Neofetch konfiguráció
│   ├── terminator.conf           # Terminator konfiguráció és színpaletta
│   └── tmux.conf                 # Tmux konfiguráció
├── os/
│   ├── linux.sh                  # Linux fő telepítő (server / desktop profilok)
│   ├── wsl.sh                    # WSL telepítő
│   ├── macos.sh                  # macOS telepítő
│   └── freebsd.sh                # FreeBSD telepítő
├── scripts/
│   ├── add_ssh_host.sh           # Interaktív SSH host felvétel (~/.ssh/config.d/)
│   ├── auto_fstab.sh             # Külső/egyéb partíciók automatikus fstab felvétele /mnt alá
│   ├── build_bin.sh              # src/*.c és bin/*.c fordítása a ~/bin mappába
│   ├── link_configs.sh           # Konfig symlinkek és ddterm dconf betöltése
│   ├── setup_micro.sh            # Micro és pluginjainak telepítése
│   ├── setup_ssh.sh              # SSH X11 forwarding beállítása (client / server)
│   ├── setup_zsh.sh              # Oh My Zsh (--unattended) és külső pluginok klónozása
│   └── update.sh                 # Teljes rendszer- és dotfiles frissítő (sysup)
├── src/
│   └── error_teszt.c             # C segédprogramok forrásai (~/bin alá fordulnak)
├── tests/                        # Bats unit tesztek és Docker alapú integrációs teszt
└── zsh/
    ├── aliases.zsh               # Közös aliasok és shell függvények
    ├── aliases.wayland.zsh       # Wayland-specifikus aliasok (automatikusan betöltve)
    ├── aliases.x11.zsh           # X11-specifikus aliasok (automatikusan betöltve)
    ├── aliases.local.zsh.example # Minta gépfüggő (gitignored) helyi aliasokhoz
    ├── zshrc                     # Fő Zsh konfiguráció (symlinkelve: ~/.zshrc)
    └── themes/
        └── my.zsh-theme          # Saját 2 soros Agnoster-stílusú Zsh téma + LS_COLORS
```

---

## Zsh környezet és saját téma (`my.zsh-theme`)

A `my.zsh-theme` egy letisztított, két soros, Agnoster-stílusú Powerline téma.

**Funkciók:**
* **Két soros elrendezés:** felül a színes szegmensek, alatta a parancssor (a `❯` nyíl zöld sikeres, piros hibás előző parancs után).
* **Kiemelt SSH jelzés:** távoli kapcsolatnál külön színű `SSH user@host` blokkot mutat.
* **Python környezet:** kijelzi az aktív `venv`/`.venv` vagy `conda` környezetet (ha a mappa neve simán `venv`/`.venv`, a szülő projekt nevét írja ki).
* **Rövidített mappanév:** 5 vagy több szint mélységnél tömöríti az útvonalat (`~/…/szülő/aktuális`).
* **Jobb oldali prompt (`RPROMPT`):** hiba esetén piros hibakód (`✘`), 2 másodpercnél hosszabb parancsoknál futási idő (`⏱ 2m 5s`), valamint aktuális idő.

### Használt Zsh pluginok
* **Beépített (OMZ):** `git`, `sudo`, `web-search`, `virtualenv`, `ssh-agent`, `copyfile`, `copypath`, `fzf`, `extract`, `colored-man-pages`, `dirhistory`, `command-not-found`, `systemd`
* **Külső:**
  * `zsh-z` – gyors mappaugrás gyakoriság alapján
  * `you-should-use` – figyelmeztet, ha egy parancsra már van aliasod
  * `zsh-autopair` – automatikus idézőjel- és zárójelpár-kezelés
  * `fzf-tab` – interaktív `fzf` menü a `Tab` kiegészítéshez
  * `zsh-autosuggestions` – előzmény-javaslatok
  * `zsh-history-substring-search` – előzménykeresés a nyilakkal
  * `zsh-completions` – extra kiegészítések CLI eszközökhöz
  * `zsh-syntax-highlighting` – szintaxiskiemelés a parancssorban

---

## Hasznos aliasok és függvények (`zsh/aliases.zsh`)

* `m` / `nano` – alapértelmezett szerkesztő (`micro` helyben, `nano` SSH alatt); `nano2` az eredeti `/bin/nano`
* `ls` / `ll` / `lt` – `eza` ikonokkal, mappákkal elöl
* `bat` / `cat` – Ubuntu/Debian alatt a `batcat` automatikusan `bat`-ra van aliasolva (`cat` lapozás nélkül)
* `zshconfig` – a repó `zsh/zshrc` fájljának megnyitása szerkesztésre
* `aliases` – a `zsh/aliases.zsh` megnyitása szerkesztésre
* `reload` – `source ~/.zshrc`
* `sysup` – teljes frissítés (`scripts/update.sh`)
* `zhelp` – az aktív Zsh pluginok rövid magyar listája
* `va` – aktiválja az aktuális mappában lévő `.venv` / `venv` / `myenv` Python környezetet
* `mkcd <mappa>` – mappa létrehozása és belépés
* `beep` – értesítő hang lejátszása hosszabb parancsok végén (pl. `hosszu_parancs; beep`)

---

## Tippek és hibaelhárítás

* **Betűtípus:** A prompt elválasztó jeleihez Powerline vagy Nerd Font (pl. *MesloLGS NF*, *JetBrainsMono Nerd Font*) beállítása szükséges a terminálban.
* **Szerver `tmux` megkerülése:** Ha `server` profilnál egyszer mégis `tmux` nélkül szeretnél belépni SSH-val:
  ```bash
  ssh felhasznalo@szerver -t "TMUX=1 zsh"
  ```
* **Plugin-cache frissítése:** Ha új kiegészítéseket vettél fel (`zsh-completions`), futtasd:
  ```bash
  rm -f ~/.zcompdump* && exec zsh
  ```
* **Biztonság (publikus repó esetén):** Ne tölts fel a repóba privát SSH-kulcsokat, jelszavakat vagy termékkulcsokat (ellenőrizd a `.gitignore` fájlt és a `*.local.zsh` szabályt commit előtt).

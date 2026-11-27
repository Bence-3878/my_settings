#!/usr/bin/env bash
set -euo pipefail

# Automatikusan felveszi az /etc/fstab fájlba a még nem csatolt, lényeges adatot
# vagy operációs rendszert tartalmazó partíciókat /mnt/<név> alá.

FSTAB_FILE="${FSTAB_FILE:-/etc/fstab}"
MNT_ROOT="${MNT_ROOT:-/mnt}"

DRY_RUN=0
INCLUDE_REMOVABLE=0
MOUNT_NOW=1
MIN_SIZE_BYTES="${MIN_SIZE_BYTES:-536870912}"       # 512 MiB alatti partíciók mindig kihagyva
BOOT_CHECK_MAX_BYTES="${BOOT_CHECK_MAX_BYTES:-4294967296}" # 4 GiB-ig vizsgáljuk, hogy csak boot partíció-e

TEMP_MOUNT=""

cleanup() {
  if [[ -n "$TEMP_MOUNT" ]]; then
    if mountpoint -q "$TEMP_MOUNT" 2>/dev/null; then
      umount "$TEMP_MOUNT" >/dev/null 2>&1 || true
    fi
    rmdir "$TEMP_MOUNT" >/dev/null 2>&1 || true
    TEMP_MOUNT=""
  fi
}
trap cleanup EXIT INT TERM

usage() {
  cat << EOF
Használat: $0 [OPCIÓK]

Automatikusan megkeresi a még nem csatolt, adatot vagy operációs rendszert
tartalmazó partíciókat, és felveszi őket a(z) $FSTAB_FILE fájlba $MNT_ROOT/<név> alá.

Opciók:
  -n, --dry-run            Csak előnézet, nem módosítja az fstab-ot és nem csatol
  -r, --include-removable  Cserélhető / hotplug meghajtók (USB, SD kártya) felvétele is
      --no-mount           Csak az fstab-ot és a mappákat hozza létre, ne csatoljon azonnal
  -m, --min-size-mb <MB>   Minimális partícióméret MiB-ban (alapértelmezett: 512)
  -h, --help               Súgó megjelenítése
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--dry-run)
      DRY_RUN=1
      shift
      ;;
    -r|--include-removable)
      INCLUDE_REMOVABLE=1
      shift
      ;;
    --no-mount)
      MOUNT_NOW=0
      shift
      ;;
    -m|--min-size-mb)
      [[ -n "${2:-}" && "${2:-}" =~ ^[0-9]+$ ]] || {
        echo "Hiba: a --min-size-mb paraméterhez pozitív egész szám szükséges." >&2
        exit 1
      }
      MIN_SIZE_BYTES=$(( $2 * 1024 * 1024 ))
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Ismeretlen kapcsoló: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

# Valós rendszeren root jogosultság kell a read-only próbacsatoláshoz és az fstab írásához
if [[ "$EUID" -ne 0 && "$FSTAB_FILE" == "/etc/fstab" ]]; then
  echo "Hiba: A script futtatásához root jogosultság szükséges (pl.: sudo $0 $*)." >&2
  exit 1
fi

for cmd in lsblk findmnt mount umount; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Hiba: Hiányzó rendszerparancs: $cmd" >&2
    exit 1
  fi
done

TARGET_UID="${SUDO_UID:-$(id -u)}"
TARGET_GID="${SUDO_GID:-$(id -g)}"

# Szám formázása olvasható méretre (GiB/MiB)
format_size() {
  local bytes="$1"
  awk -v b="$bytes" 'BEGIN {
    if (b >= 1073741824) printf "%.1fG", b / 1073741824;
    else if (b >= 1048576) printf "%.0fM", b / 1048576;
    else printf "%dB", b;
  }'
}

# Biztonságos mappanévre alakítás (kisbetű, csak a-z0-9_-)
sanitize_name() {
  local raw="$1"
  local clean
  clean="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9_-]+/-/g; s/^-+//; s/-+$//')"
  printf '%s' "${clean:-adat}"
}

# lsblk -P sor kulcs=érték párjainak biztonságos kiolvasása (eval nélkül)
parse_lsblk_line() {
  local line="$1"
  LSBLK_NAME="" LSBLK_PATH="" LSBLK_SIZE="" LSBLK_TYPE="" LSBLK_FSTYPE=""
  LSBLK_UUID="" LSBLK_PARTTYPE="" LSBLK_PARTLABEL="" LSBLK_LABEL=""
  LSBLK_RM="" LSBLK_HOTPLUG="" LSBLK_MOUNTPOINT=""

  while [[ "$line" =~ ^([A-Z0-9_]+)=\"([^\"]*)\"[[:space:]]*(.*)$ ]]; do
    local key="${BASH_REMATCH[1]}"
    local val="${BASH_REMATCH[2]}"
    line="${BASH_REMATCH[3]}"
    case "$key" in
      NAME)       LSBLK_NAME="$val" ;;
      PATH)       LSBLK_PATH="$val" ;;
      SIZE)       LSBLK_SIZE="$val" ;;
      TYPE)       LSBLK_TYPE="$val" ;;
      FSTYPE)     LSBLK_FSTYPE="$val" ;;
      UUID)       LSBLK_UUID="$val" ;;
      PARTTYPE)   LSBLK_PARTTYPE="$val" ;;
      PARTLABEL)  LSBLK_PARTLABEL="$val" ;;
      LABEL)      LSBLK_LABEL="$val" ;;
      RM)         LSBLK_RM="$val" ;;
      HOTPLUG)    LSBLK_HOTPLUG="$val" ;;
      MOUNTPOINT) LSBLK_MOUNTPOINT="$val" ;;
    esac
  done
}

# Meglévő /etc/fstab bejegyzések beolvasása (UUID-k, eszközök, csatolási pontok)
declare -A FSTAB_UUIDS=()
declare -A FSTAB_DEVS=()
declare -A USED_MOUNTS=()

load_fstab_state() {
  [[ -f "$FSTAB_FILE" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    [[ -z "${line//[[:space:]]/}" ]] && continue

    local spec mnt _rest
    read -r spec mnt _rest <<< "$line"
    [[ -z "$spec" || -z "$mnt" ]] && continue

    USED_MOUNTS["$mnt"]=1

    local spec_lc="${spec,,}"
    if [[ "$spec_lc" == uuid=* ]]; then
      FSTAB_UUIDS["${spec_lc#uuid=}"]=1
    elif [[ "$spec_lc" == /dev/disk/by-uuid/* ]]; then
      FSTAB_UUIDS["${spec_lc#/dev/disk/by-uuid/}"]=1
    elif [[ "$spec" == /dev/* ]]; then
      local real_dev
      real_dev="$(readlink -f "$spec" 2>/dev/null || printf '%s' "$spec")"
      FSTAB_DEVS["$real_dev"]=1
    fi
  done < "$FSTAB_FILE"
}

is_in_fstab() {
  local uuid_lc="${1,,}"
  local dev_path="$2"
  local real_dev
  real_dev="$(readlink -f "$dev_path" 2>/dev/null || printf '%s' "$dev_path")"

  [[ -n "${FSTAB_UUIDS[$uuid_lc]:-}" ]] && return 0
  [[ -n "${FSTAB_DEVS[$real_dev]:-}" ]] && return 0
  return 1
}

is_ignored_parttype() {
  local pt="${1,,}"
  case "$pt" in
    c12a7328-f81f-11d2-ba4b-00a0c93ec93b|0xef) return 0 ;; # EFI System
    e3c9e316-0b5c-4db8-817d-f92df00215ae)      return 0 ;; # Microsoft Reserved (MSR)
    de94bba4-06d1-4d40-a16a-bfd50179d6ac|0x27) return 0 ;; # Windows Recovery Environment
    21686148-6449-6e6f-744e-656564454649)      return 0 ;; # BIOS Boot
    bc13c2ff-59e6-4262-a352-b275fd6f7172)      return 0 ;; # Linux extended boot (/boot)
    426f6f74-0000-11aa-aa11-00306543ecac)      return 0 ;; # Apple Boot
    0657fd6d-a4ab-43c4-84e5-0933c84b4f4f|0x82) return 0 ;; # Linux swap
    *) return 1 ;;
  esac
}

is_ignored_fstype() {
  local fs="${1,,}"
  case "$fs" in
    ""|swap|lvm2_member|linux_raid_member|crypto_luks|squashfs|iso9660|udf|zfs_member|bcache)
      return 0
      ;;
    *) return 1 ;;
  esac
}

is_critical_mountpoint() {
  local mp="$1"
  case "$mp" in
    "/"|"/boot"|"/boot/efi"|"/boot/efi/"*|"/home"|"/var"|"/usr"|"/tmp"|"/opt"|"[SWAP]")
      return 0
      ;;
    *) return 1 ;;
  esac
}

# Biztonságosan kiolvassa az os-release fájlt anélkül, hogy abszolút symlinket követne a gazdagépre
read_os_release_id() {
  local root_dir="$1"
  local rel_path="$2"
  local candidate="$root_dir/$rel_path"

  if [[ -L "$candidate" ]]; then
    local link_target
    link_target="$(readlink "$candidate" 2>/dev/null || true)"
    [[ -z "$link_target" || "$link_target" == /* ]] && return 1
    local resolved
    resolved="$(readlink -f "$candidate" 2>/dev/null || true)"
    [[ -z "$resolved" || "$resolved" != "$root_dir"/* ]] && return 1
    candidate="$resolved"
  fi

  [[ -f "$candidate" ]] || return 1

  local os_id="" os_name=""
  while IFS='=' read -r k v || [[ -n "$k" ]]; do
    v="${v%$'\r'}"
    v="${v%\"}" ; v="${v#\"}"
    v="${v%\'}" ; v="${v#\'}"
    case "$k" in
      ID)   os_id="$v" ;;
      NAME) os_name="$v" ;;
    esac
  done < "$candidate"

  if [[ -n "$os_id" ]]; then
    sanitize_name "$os_id"
    return 0
  elif [[ -n "$os_name" ]]; then
    sanitize_name "${os_name%% *}"
    return 0
  fi
  return 1
}

# Partíció tartalmának elemzése: OS vagy lényeges adat felismerése
detect_partition_role() {
  local inspect_dir="$1"
  local size_bytes="$2"

  # 1. Linux disztró keresése (normál gyökér + gyakori Btrfs subvolume nevek)
  local subprefix
  for subprefix in "" "@" "@rootfs" "root" "rootfs"; do
    local base_dir="$inspect_dir"
    [[ -n "$subprefix" ]] && base_dir="$inspect_dir/$subprefix"
    [[ -d "$base_dir" ]] || continue

    local distro=""
    if distro="$(read_os_release_id "$base_dir" "usr/lib/os-release")" || \
       distro="$(read_os_release_id "$base_dir" "etc/os-release")"; then
      printf 'os:%s\n' "$distro"
      return 0
    fi
  done

  # 2. Windows felismerése (kis-/nagybetűtől függetlenül, max 2 szint mélyen)
  if find "$inspect_dir" -maxdepth 2 -type d -ipath "$inspect_dir/windows/system32" 2>/dev/null | grep -q . || \
     find "$inspect_dir" -maxdepth 2 -type f -ipath "$inspect_dir/windows/explorer.exe" 2>/dev/null | grep -q .; then
    printf 'os:windows\n'
    return 0
  fi

  # 3. macOS / FreeBSD felismerése
  if [[ -f "$inspect_dir/System/Library/CoreServices/SystemVersion.plist" ]]; then
    printf 'os:macos\n'
    return 0
  fi
  if [[ -f "$inspect_dir/etc/freebsd-update.conf" ]]; then
    printf 'os:freebsd\n'
    return 0
  fi

  # 4. Kis boot / EFI / recovery partíció szűrése tartalom alapján (ha nem OS gyökér)
  if (( size_bytes <= BOOT_CHECK_MAX_BYTES )); then
    if find "$inspect_dir" -maxdepth 2 \( -iname "efi" -o -iname "grub" -o -iname "grub2" -o -iname "vmlinuz*" -o -iname "initramfs*" -o -iname "initrd*" \) 2>/dev/null | grep -q . || \
       find "$inspect_dir" -maxdepth 2 -ipath "$inspect_dir/boot/bcd" 2>/dev/null | grep -q .; then
      printf 'skip:boot-tartalom\n'
      return 0
    fi
  fi

  # 5. Lényeges adat ellenőrzése (üres vagy csak rendszer-szemét mappák kiszűrése)
  local has_meaningful=0
  local entry name_lc
  shopt -s nullglob dotglob
  for entry in "$inspect_dir"/*; do
    local base
    base="$(basename "$entry")"
    [[ "$base" == "." || "$base" == ".." ]] && continue
    name_lc="${base,,}"

    case "$name_lc" in
      "lost+found"|"system volume information"|"\$recycle.bin"|"recycler"|\
      ".trash-"*|"found.000"|"pagefile.sys"|"hiberfil.sys"|"swapfile.sys"|\
      "dumpstack.log"|"dumpstack.log.tmp"|"recovery"|".fseventsd"|\
      ".spotlight-v100"|".trashes")
        continue
        ;;
      *)
        has_meaningful=1
        break
        ;;
    esac
  done
  shopt -u nullglob dotglob

  if (( has_meaningful == 1 )); then
    printf 'data:adat\n'
  else
    printf 'skip:ures\n'
  fi
}

# Mount opciók és fsck pass mező meghatározása fájlrendszerenként
fstab_options_for_fs() {
  local fs="${1,,}"
  case "$fs" in
    ntfs|ntfs3|vfat|exfat|msdos)
      printf 'defaults,nofail,uid=%s,gid=%s,dmask=022,fmask=133\t0\t0\n' "$TARGET_UID" "$TARGET_GID"
      ;;
    btrfs)
      printf 'defaults,nofail\t0\t0\n'
      ;;
    *)
      printf 'defaults,nofail\t0\t2\n'
      ;;
  esac
}

main() {
  load_fstab_state

  local -a cand_devs=()
  local -a cand_uuids=()
  local -a cand_fstypes=()
  local -a cand_sizes=()
  local -a cand_labels=()
  local -a cand_bases=()
  declare -A base_counts=()

  echo "==> Partíciók vizsgálata..."

  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    parse_lsblk_line "$line"

    local dev_path="${LSBLK_PATH:-/dev/$LSBLK_NAME}"
    local size_bytes="${LSBLK_SIZE:-0}"
    local size_human
    size_human="$(format_size "$size_bytes")"

    [[ "$LSBLK_TYPE" == "part" || "$LSBLK_TYPE" == "lvm" || "$LSBLK_TYPE" == "crypt" ]] || continue

    if is_ignored_fstype "$LSBLK_FSTYPE" || [[ -z "$LSBLK_UUID" ]]; then
      continue
    fi

    if (( INCLUDE_REMOVABLE == 0 )) && [[ "$LSBLK_RM" == "1" || "$LSBLK_HOTPLUG" == "1" ]]; then
      echo "  [-] Kihagyva ($dev_path, $size_human): cserélhető / hotplug eszköz (--include-removable nélkül)"
      continue
    fi

    if is_in_fstab "$LSBLK_UUID" "$dev_path"; then
      echo "  [-] Kihagyva ($dev_path, $size_human): már szerepel a(z) $FSTAB_FILE fájlban"
      continue
    fi

    if [[ -n "$LSBLK_MOUNTPOINT" ]] && is_critical_mountpoint "$LSBLK_MOUNTPOINT"; then
      echo "  [-] Kihagyva ($dev_path, $size_human): aktív rendszer-csatolás ($LSBLK_MOUNTPOINT)"
      continue
    fi

    if is_ignored_parttype "$LSBLK_PARTTYPE"; then
      echo "  [-] Kihagyva ($dev_path, $size_human): boot / rendszer / recovery partíciótípus"
      continue
    fi

    if (( size_bytes < MIN_SIZE_BYTES )); then
      echo "  [-] Kihagyva ($dev_path, $size_human): túl kicsi partíció (< $(format_size "$MIN_SIZE_BYTES"))"
      continue
    fi

    local label_lc="${LSBLK_LABEL,,}"
    local partlabel_lc="${LSBLK_PARTLABEL,,}"
    if (( size_bytes <= BOOT_CHECK_MAX_BYTES )); then
      if [[ "$label_lc" =~ ^(efi|esp|boot|recovery|system\ reserved|windows\ recovery)$ || \
            "$partlabel_lc" =~ ^(efi\ system\ partition|microsoft\ reserved\ partition|windows\ recovery\ environment|boot)$ ]]; then
        echo "  [-] Kihagyva ($dev_path, $size_human): kis boot/recovery címke"
        continue
      fi
    fi

    # Ha már fel van csatolva (pl. /run/media/...), ott vizsgáljuk, különben read-only ideiglenesen
    local inspect_dir=""
    local mounted_by_us=0
    local existing_mnt
    existing_mnt="$(findmnt -rn -S "UUID=$LSBLK_UUID" -o TARGET 2>/dev/null | head -n1 || true)"

    if [[ -n "$existing_mnt" && -d "$existing_mnt" ]]; then
      if is_critical_mountpoint "$existing_mnt"; then
        echo "  [-] Kihagyva ($dev_path, $size_human): aktív rendszer-csatolás ($existing_mnt)"
        continue
      fi
      inspect_dir="$existing_mnt"
    else
      TEMP_MOUNT="$(mktemp -d)"
      if ! mount -o ro "$dev_path" "$TEMP_MOUNT" >/dev/null 2>&1; then
        rmdir "$TEMP_MOUNT" 2>/dev/null || true
        TEMP_MOUNT=""
        echo "  [!] Kihagyva ($dev_path, $size_human): nem sikerült read-only csatolni" >&2
        continue
      fi
      inspect_dir="$TEMP_MOUNT"
      mounted_by_us=1
    fi

    local role
    role="$(detect_partition_role "$inspect_dir" "$size_bytes")"

    if (( mounted_by_us == 1 )); then
      umount "$TEMP_MOUNT" >/dev/null 2>&1 || true
      rmdir "$TEMP_MOUNT" >/dev/null 2>&1 || true
      TEMP_MOUNT=""
    fi

    case "$role" in
      skip:boot-tartalom)
        echo "  [-] Kihagyva ($dev_path, $size_human): kis boot partíció tartalom alapján"
        continue
        ;;
      skip:ures)
        echo "  [-] Kihagyva ($dev_path, $size_human): nem tartalmaz lényeges adatot"
        continue
        ;;
      os:*|data:*)
        local base_name="${role#*:}"
        base_name="$(sanitize_name "$base_name")"
        cand_devs+=("$dev_path")
        cand_uuids+=("$LSBLK_UUID")
        cand_fstypes+=("$LSBLK_FSTYPE")
        cand_sizes+=("$size_human")
        cand_labels+=("${LSBLK_LABEL:-$LSBLK_PARTLABEL}")
        cand_bases+=("$base_name")
        base_counts["$base_name"]=$(( ${base_counts["$base_name"]:-0} + 1 ))
        echo "  [+] Felismerve ($dev_path, $size_human, $LSBLK_FSTYPE): $base_name"
        ;;
    esac
  done < <(lsblk -P -b -o NAME,PATH,SIZE,TYPE,FSTYPE,UUID,PARTTYPE,PARTLABEL,LABEL,RM,HOTPLUG,MOUNTPOINT -e 7)

  if (( ${#cand_devs[@]} == 0 )); then
    echo "==> Nincs új, felvehető partíció."
    return 0
  fi

  # Végső csatolási nevek kiosztása (ha több azonos van vagy már foglalt: xxx1, xxx2, ...)
  local -a final_mounts=()
  local i
  for i in "${!cand_devs[@]}"; do
    local base="${cand_bases[$i]}"
    local count="${base_counts[$base]}"
    local target=""

    if (( count == 1 )) && [[ -z "${USED_MOUNTS["$MNT_ROOT/$base"]:-}" ]]; then
      target="$MNT_ROOT/$base"
    else
      local idx=1
      if (( count == 1 )) && [[ -n "${USED_MOUNTS["$MNT_ROOT/$base"]:-}" ]]; then
        idx=2
      fi
      while [[ -n "${USED_MOUNTS["$MNT_ROOT/${base}${idx}"]:-}" ]]; do
        idx=$(( idx + 1 ))
      done
      target="$MNT_ROOT/${base}${idx}"
    fi

    USED_MOUNTS["$target"]=1
    final_mounts+=("$target")
  done

  echo ""
  if (( DRY_RUN == 1 )); then
    echo "==> Előnézet (--dry-run) — az alábbi sorok kerülnének a(z) $FSTAB_FILE fájlba:"
  else
    local backup_file
    backup_file="${FSTAB_FILE}.bak.$(date +%Y%m%d_%H%M%S)"
    cp -a "$FSTAB_FILE" "$backup_file"
    echo "==> Biztonsági mentés készült: $backup_file"
  fi

  local block=""
  block+=$'\n'"# Automatikusan hozzáadva (auto_fstab.sh - $(date '+%Y-%m-%d %H:%M:%S'))"$'\n'

  for i in "${!cand_devs[@]}"; do
    local dev="${cand_devs[$i]}"
    local uuid="${cand_uuids[$i]}"
    local fstype="${cand_fstypes[$i]}"
    local size_h="${cand_sizes[$i]}"
    local lbl="${cand_labels[$i]}"
    local mnt="${final_mounts[$i]}"
    local opts
    opts="$(fstab_options_for_fs "$fstype")"

    local comment="# $dev ($size_h, $fstype${lbl:+, címke: $lbl})"
    local entry
    entry="$(printf 'UUID=%s\t%s\t%s\t%s' "$uuid" "$mnt" "$fstype" "$opts")"
    block+="$comment"$'\n'"$entry"$'\n'
  done

  if (( DRY_RUN == 1 )); then
    printf '%s' "$block"
    return 0
  fi

  printf '%s' "$block" >> "$FSTAB_FILE"
  echo "==> Új bejegyzések hozzáfűzve: $FSTAB_FILE"

  for mnt in "${final_mounts[@]}"; do
    mkdir -p "$mnt"
    if (( MOUNT_NOW == 1 )); then
      if mount "$mnt" >/dev/null 2>&1; then
        echo "  [OK] Csatolva: $mnt"
      else
        echo "  [!] Figyelem: a(z) $mnt azonnali csatolása sikertelen (ellenőrizd az fstab-ot)." >&2
      fi
    else
      echo "  [OK] Csatolási pont létrehozva: $mnt"
    fi
  done
}

main "$@"

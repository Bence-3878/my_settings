#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    TMP_BIN="$BATS_TEST_TMPDIR/bin"
    FAKE_DEVS="$BATS_TEST_TMPDIR/fake_devs"
    MNT_ROOT="$BATS_TEST_TMPDIR/mnt"
    FSTAB_FILE="$BATS_TEST_TMPDIR/fstab"
    MOUNT_LOG="$BATS_TEST_TMPDIR/mount.log"

    mkdir -p "$TMP_BIN" "$FAKE_DEVS" "$MNT_ROOT"
    export PATH="$TMP_BIN:$PATH"
    export FSTAB_FILE MNT_ROOT FAKE_DEVS MOUNT_LOG

    # Alap /etc/fstab (az aktuális root és EFI partícióval)
    cat << 'EOF' > "$FSTAB_FILE"
# /etc/fstab
/dev/disk/by-uuid/root-uuid-1 / btrfs defaults 0 1
/dev/disk/by-uuid/36E2-7C5D /boot/efi vfat defaults 0 1
EOF

    # Mock findmnt (alapból semmi más nincs csatolva)
    cat << 'EOF' > "$TMP_BIN/findmnt"
#!/usr/bin/env bash
exit 1
EOF

    # Mock mount: -o ro <dev> <dir> esetén bemásolja a fake partíció tartalmát;
    # <mnt_dir> esetén csak naplózza a végső csatolást
    cat << 'EOF' > "$TMP_BIN/mount"
#!/usr/bin/env bash
echo "mount $*" >> "$MOUNT_LOG"
if [[ "${1:-}" == "-o" && "${2:-}" == "ro" ]]; then
  dev="$3"
  target="$4"
  name="$(basename "$dev")"
  if [[ -d "$FAKE_DEVS/$name" ]]; then
    cp -a "$FAKE_DEVS/$name/." "$target/" 2>/dev/null || true
    exit 0
  fi
  exit 1
fi
exit 0
EOF

    # Mock umount: kitörli a temp könyvtár tartalmát
    cat << 'EOF' > "$TMP_BIN/umount"
#!/usr/bin/env bash
target="${1:-}"
if [[ -n "$target" && -d "$target" ]]; then
  shopt -s dotglob nullglob
  rm -rf "$target"/*
  shopt -u dotglob nullglob
fi
exit 0
EOF

    chmod +x "$TMP_BIN/"*
}

write_lsblk_mock() {
    local content="$1"
    cat << EOF > "$TMP_BIN/lsblk"
#!/usr/bin/env bash
cat << 'DATA'
$content
DATA
EOF
    chmod +x "$TMP_BIN/lsblk"
}

@test "auto_fstab.sh --help kiírja a súgót és 0-val kilép, hibás kapcsolónál 1-gyel" {
    run "$REPO_ROOT/scripts/auto_fstab.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Használat:"* ]]

    run "$REPO_ROOT/scripts/auto_fstab.sh" --ismeretlen
    [ "$status" -eq 1 ]
    [[ "$output" == *"Ismeretlen kapcsoló"* ]]
}

@test "auto_fstab.sh helyesen azonosítja a rendszereket és adatpartíciókat, és kiszűri a boot/üres/cserélhető partíciókat" {
    # 1. Windows partíció
    mkdir -p "$FAKE_DEVS/nvme0n1p3/Windows/System32"

    # 2. Szabványos Linux (Ubuntu)
    mkdir -p "$FAKE_DEVS/nvme0n1p5/etc"
    printf 'ID=ubuntu\nNAME="Ubuntu"\n' > "$FAKE_DEVS/nvme0n1p5/etc/os-release"

    # 3. Btrfs subvolume Linux (@/etc/os-release - szintén Ubuntu -> számozás teszt)
    mkdir -p "$FAKE_DEVS/nvme0n1p8/@/etc"
    printf 'ID=ubuntu\n' > "$FAKE_DEVS/nvme0n1p8/@/etc/os-release"

    # 4. Másik Linux disztró (/usr/lib/os-release + abszolút symlink csapda)
    mkdir -p "$FAKE_DEVS/nvme0n1p9/usr/lib" "$FAKE_DEVS/nvme0n1p9/etc"
    printf 'ID=fedora\n' > "$FAKE_DEVS/nvme0n1p9/usr/lib/os-release"
    ln -s /etc/os-release "$FAKE_DEVS/nvme0n1p9/etc/os-release"

    # 5. Két adat partíció (adat1, adat2)
    mkdir -p "$FAKE_DEVS/sdb1/Projektek"
    touch "$FAKE_DEVS/sdb1/Projektek/kod.txt"
    mkdir -p "$FAKE_DEVS/sdc1/Backup"

    # 6. Kis /boot ext4 partíció (boot-tartalom alapján ki kell hagyni)
    mkdir -p "$FAKE_DEVS/nvme0n1p10/grub"
    touch "$FAKE_DEVS/nvme0n1p10/grub/grub.cfg" "$FAKE_DEVS/nvme0n1p10/vmlinuz-6.8"

    # 7. Üres ext4 partíció (csak lost+found -> ki kell hagyni)
    mkdir -p "$FAKE_DEVS/sdd1/lost+found"

    # 8. Cserélhető SD kártya adattal (alapból ki kell hagyni)
    mkdir -p "$FAKE_DEVS/mmcblk0p1/DCIM"

    write_lsblk_mock 'NAME="nvme0n1" PATH="/dev/nvme0n1" SIZE="1000204886016" TYPE="disk" FSTYPE="" UUID="" PARTTYPE="" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="nvme0n1p1" PATH="/dev/nvme0n1p1" SIZE="104857600" TYPE="part" FSTYPE="vfat" UUID="36E2-7C5D" PARTTYPE="c12a7328-f81f-11d2-ba4b-00a0c93ec93b" PARTLABEL="EFI system partition" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT="/boot/efi"
NAME="nvme0n1p2" PATH="/dev/nvme0n1p2" SIZE="16777216" TYPE="part" FSTYPE="" UUID="" PARTTYPE="e3c9e316-0b5c-4db8-817d-f92df00215ae" PARTLABEL="Microsoft reserved partition" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="nvme0n1p3" PATH="/dev/nvme0n1p3" SIZE="500000000000" TYPE="part" FSTYPE="ntfs" UUID="WIN-UUID-3" PARTTYPE="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7" PARTLABEL="Basic data partition" LABEL="Windows" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="nvme0n1p4" PATH="/dev/nvme0n1p4" SIZE="548405248" TYPE="part" FSTYPE="ntfs" UUID="WINRE-UUID-4" PARTTYPE="de94bba4-06d1-4d40-a16a-bfd50179d6ac" PARTLABEL="Windows recovery environment" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="nvme0n1p5" PATH="/dev/nvme0n1p5" SIZE="100000000000" TYPE="part" FSTYPE="ext4" UUID="UBU-UUID-5" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="nvme0n1p6" PATH="/dev/nvme0n1p6" SIZE="2147483648" TYPE="part" FSTYPE="vfat" UUID="EFI2-UUID-6" PARTTYPE="c12a7328-f81f-11d2-ba4b-00a0c93ec93b" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="nvme0n1p7" PATH="/dev/nvme0n1p7" SIZE="250000000000" TYPE="part" FSTYPE="btrfs" UUID="root-uuid-1" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT="/"
NAME="nvme0n1p8" PATH="/dev/nvme0n1p8" SIZE="120000000000" TYPE="part" FSTYPE="btrfs" UUID="UBU-UUID-8" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="nvme0n1p9" PATH="/dev/nvme0n1p9" SIZE="80000000000" TYPE="part" FSTYPE="ext4" UUID="FED-UUID-9" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="nvme0n1p10" PATH="/dev/nvme0n1p10" SIZE="1073741824" TYPE="part" FSTYPE="ext4" UUID="BOOT-UUID-10" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="sdb1" PATH="/dev/sdb1" SIZE="500000000000" TYPE="part" FSTYPE="ext4" UUID="DATA-UUID-1" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="Munka" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="sdc1" PATH="/dev/sdc1" SIZE="500000000000" TYPE="part" FSTYPE="ntfs" UUID="DATA-UUID-2" PARTTYPE="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7" PARTLABEL="" LABEL="Backup" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="sdd1" PATH="/dev/sdd1" SIZE="50000000000" TYPE="part" FSTYPE="ext4" UUID="EMPTY-UUID" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="mmcblk0p1" PATH="/dev/mmcblk0p1" SIZE="62000000000" TYPE="part" FSTYPE="exfat" UUID="SD-UUID" PARTTYPE="0x7" PARTLABEL="" LABEL="K-5" RM="0" HOTPLUG="1" MOUNTPOINT=""'

    SUDO_UID=1000 SUDO_GID=1000 run "$REPO_ROOT/scripts/auto_fstab.sh"

    [ "$status" -eq 0 ]

    # Biztonsági mentés készült
    ls "$FSTAB_FILE".bak.* >/dev/null 2>&1

    # Elvárt bejegyzések az fstab-ban
    grep -qE "^UUID=WIN-UUID-3[[:space:]]+$MNT_ROOT/windows[[:space:]]+ntfs[[:space:]]+.*uid=1000,gid=1000" "$FSTAB_FILE"
    grep -qE "^UUID=UBU-UUID-5[[:space:]]+$MNT_ROOT/ubuntu1[[:space:]]+ext4[[:space:]]+defaults,nofail" "$FSTAB_FILE"
    grep -qE "^UUID=UBU-UUID-8[[:space:]]+$MNT_ROOT/ubuntu2[[:space:]]+btrfs[[:space:]]+defaults,nofail" "$FSTAB_FILE"
    grep -qE "^UUID=FED-UUID-9[[:space:]]+$MNT_ROOT/fedora[[:space:]]+ext4[[:space:]]+defaults,nofail" "$FSTAB_FILE"
    grep -qE "^UUID=DATA-UUID-1[[:space:]]+$MNT_ROOT/adat1[[:space:]]+ext4[[:space:]]+defaults,nofail" "$FSTAB_FILE"
    grep -qE "^UUID=DATA-UUID-2[[:space:]]+$MNT_ROOT/adat2[[:space:]]+ntfs[[:space:]]+.*nofail" "$FSTAB_FILE"

    # Kihagyott partíciók NE legyenek az fstab-ban
    ! grep -q "EFI2-UUID-6" "$FSTAB_FILE"
    ! grep -q "WINRE-UUID-4" "$FSTAB_FILE"
    ! grep -q "BOOT-UUID-10" "$FSTAB_FILE"
    ! grep -q "EMPTY-UUID" "$FSTAB_FILE"
    ! grep -q "SD-UUID" "$FSTAB_FILE"

    # Csatolási könyvtárak létrejöttek
    [ -d "$MNT_ROOT/windows" ]
    [ -d "$MNT_ROOT/ubuntu1" ]
    [ -d "$MNT_ROOT/ubuntu2" ]
    [ -d "$MNT_ROOT/fedora" ]
    [ -d "$MNT_ROOT/adat1" ]
    [ -d "$MNT_ROOT/adat2" ]

    # Újrafuttatás idempotens: nem dupláz bejegyzést
    run "$REPO_ROOT/scripts/auto_fstab.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Nincs új, felvehető partíció."* ]]
    [ "$(grep -c 'UUID=WIN-UUID-3' "$FSTAB_FILE")" -eq 1 ]
}

@test "auto_fstab.sh --dry-run nem módosítja az fstab-ot és nem hoz létre mappákat" {
    mkdir -p "$FAKE_DEVS/sdb1/Dokumentumok"
    write_lsblk_mock 'NAME="sdb1" PATH="/dev/sdb1" SIZE="50000000000" TYPE="part" FSTYPE="ext4" UUID="DATA-ONLY-1" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""'

    run "$REPO_ROOT/scripts/auto_fstab.sh" --dry-run

    [ "$status" -eq 0 ]
    [[ "$output" == *"Előnézet (--dry-run)"* ]]
    [[ "$output" == *"UUID=DATA-ONLY-1"* ]]
    [[ "$output" == *"$MNT_ROOT/adat"* ]]
    ! grep -q "DATA-ONLY-1" "$FSTAB_FILE"
    [ ! -d "$MNT_ROOT/adat" ]
}

@test "auto_fstab.sh nem ütközik meglévő /mnt/<név> bejegyzéssel és --include-removable felveszi a hotplug meghajtót" {
    printf 'UUID=OLD-ARCH-UUID\t%s/arch\text4\tdefaults,nofail\t0\t2\n' "$MNT_ROOT" >> "$FSTAB_FILE"

    mkdir -p "$FAKE_DEVS/nvme0n1p8/etc"
    printf 'ID=arch\n' > "$FAKE_DEVS/nvme0n1p8/etc/os-release"
    mkdir -p "$FAKE_DEVS/mmcblk0p1/Fotok"

    write_lsblk_mock 'NAME="nvme0n1p8" PATH="/dev/nvme0n1p8" SIZE="80000000000" TYPE="part" FSTYPE="ext4" UUID="NEW-ARCH-UUID" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL="" LABEL="" RM="0" HOTPLUG="0" MOUNTPOINT=""
NAME="mmcblk0p1" PATH="/dev/mmcblk0p1" SIZE="62000000000" TYPE="part" FSTYPE="exfat" UUID="SD-UUID-1" PARTTYPE="0x7" PARTLABEL="" LABEL="K-5" RM="0" HOTPLUG="1" MOUNTPOINT=""'

    SUDO_UID=1000 SUDO_GID=1000 run "$REPO_ROOT/scripts/auto_fstab.sh" --include-removable --no-mount

    [ "$status" -eq 0 ]
    grep -qE "^UUID=NEW-ARCH-UUID[[:space:]]+$MNT_ROOT/arch2[[:space:]]+ext4" "$FSTAB_FILE"
    grep -qE "^UUID=SD-UUID-1[[:space:]]+$MNT_ROOT/adat[[:space:]]+exfat" "$FSTAB_FILE"
    ! grep -q "mount $MNT_ROOT/" "$MOUNT_LOG"
}

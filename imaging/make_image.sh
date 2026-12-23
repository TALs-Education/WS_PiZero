#!/bin/bash
# =====================================================================
#  make_image.sh - make an SD-card image of this running Pi Zero
#
#     sudo bash ~/.pizero_restore/WS_PiZero/imaging/make_image.sh
#
#  Writes ~/PiZeroImage/pizero_DATE.img and .sha256 on this Pi's own card. Copy them to
#  the PC over USB and delete them here (see IMAGING.md). The image holds only
#  the used space, so it fits cards of 16 GB or more.
#
#  This Pi is not changed. Inside the image:
#    - the hotspot (name rule and password), USB network and login stay the same
#    - all other saved Wi-Fi networks and their passwords are removed
#    - SSH keys, machine ID, logs, history and authorized PCs are removed
#    - the workspace is default, without student files, pictures or backups
#    - at its first start each card grows to full size and gets its own SSH keys
# =====================================================================
set -euo pipefail

fail() { echo "ERROR: $*" >&2; exit 1; }
step() { echo; echo "==== $*  ($(date +%H:%M:%S))"; }

[ "$(id -u)" -eq 0 ] || fail "run this with sudo"
U=${SUDO_USER:-pi}
H=$(getent passwd "$U" | cut -d: -f6)
SRC="$H/.pizero_restore/WS_PiZero"
OUTDIR="$H/PiZeroImage"
OUT="$OUTDIR/pizero_$(date +%Y%m%d).img"
CONNECTIONS=/etc/NetworkManager/system-connections
HOTSPOT_FILE="$CONNECTIONS/PiZero-Hotspot.nmconnection"

for t in sfdisk losetup mkfs.vfat mkfs.ext4 rsync e2fsck growpart; do
    command -v $t >/dev/null || fail "missing tool: $t"
done
[ -d "$SRC/WS_PiZero" ] || fail "$SRC not found. Run pizeroRestore first."
[ -f "$HOTSPOT_FILE" ] && [ -f /etc/pizero-net.conf ] || fail "the hotspot is not set up. Run pizeroNetwork on first."
[ ! -e "$OUT" ] || fail "$OUT exists. Copy it to the PC and delete it first."

ROOTDEV=$(findmnt -no SOURCE /)
DISK=/dev/$(lsblk -no PKNAME "$ROOTDEV")
DUMP=$(sfdisk --dump "$DISK")
field() { sed -nE "s#^${DISK}p$1 .*$2= *([0-9]+).*#\1#p" <<<"$DUMP"; }
LABELID=$(sed -n 's/^label-id: //p' <<<"$DUMP")
P1START=$(field 1 start) P1SIZE=$(field 1 size) P2START=$(field 2 start)

mkdir -p "$OUTDIR"
OTHER_MB=$(du -sm "$OUTDIR" | cut -f1)
USED_MB=$(( $(df --output=used -k / | tail -1) / 1024 - OTHER_MB ))
ROOT_MB=$(( USED_MB * 110 / 100 + 700 ))
TOTAL_MB=$(( P2START / 2048 + ROOT_MB ))
FREE_MB=$(( $(df --output=avail -k / | tail -1) / 1024 ))
echo "Used on this Pi: $USED_MB MB. Image: $TOTAL_MB MB. Free: $FREE_MB MB."
[ $FREE_MB -gt $(( TOTAL_MB + 1000 )) ] || fail "not enough free space on this card"

MNT=$(mktemp -d /mnt/pizero.XXXX) LOOP="" SECRETS=$(mktemp) DONE=no
cleanup() {
    umount "$MNT/boot/firmware" 2>/dev/null || true
    umount "$MNT" 2>/dev/null || true
    [ -z "$LOOP" ] || losetup -d "$LOOP" 2>/dev/null || true
    rmdir "$MNT" 2>/dev/null || true
    rm -f "$SECRETS"
    [ $DONE = yes ] || { rm -f "$OUT" "$OUT.sha256"; echo "The image was not finished and has been removed."; }
}
trap cleanup EXIT

step "1/5 Empty image"
truncate -s "${TOTAL_MB}M" "$OUT"
# Same disk ID, so cmdline.txt and fstab still match.
sfdisk -q "$OUT" <<EOF
label: dos
label-id: $LABELID
unit: sectors
start=$P1START, size=$P1SIZE, type=c
start=$P2START, type=83
EOF
LOOP=$(losetup -fP --show "$OUT")
mkfs.vfat -F 32 -n bootfs "${LOOP}p1" >/dev/null
mkfs.ext4 -q -L rootfs "${LOOP}p2"
mount "${LOOP}p2" "$MNT"
mkdir -p "$MNT/boot/firmware"
mount "${LOOP}p1" "$MNT/boot/firmware"

step "2/5 Copying the system (the longest step)"
# exit code 24: files that disappeared meanwhile, normal on a running system
nice rsync -aHAXx --numeric-ids \
    --exclude='/proc/*' --exclude='/sys/*' --exclude='/dev/*' --exclude='/run/*' --exclude='/tmp/*' \
    --exclude='/mnt/*' --exclude='/media/*' --exclude='/lost+found' --exclude='/var/swap' \
    --exclude='/var/tmp/*' --exclude='/var/cache/apt/archives/*.deb' --exclude='/var/log/journal/*' \
    --exclude="$OUTDIR" --exclude="$H/WS_PiZero_backups" --exclude="$H/.ssh" --exclude="$H/.cache" \
    --exclude="$H/.local/share/Trash" --exclude="$H/.*_history" --exclude="$H/.xsession-errors*" \
    --exclude="$H/.Xauthority" --exclude="$H/setup_pizero.sh" \
    --exclude='/root/.ssh' --exclude='/root/.*_history' --exclude='/root/pizero_update.sh' \
    / "$MNT/" || [ $? -eq 24 ]
rsync -rt --exclude='System Volume Information' /boot/firmware/ "$MNT/boot/firmware/"

step "3/5 Preparing the image for other Pis"
R="$MNT"
# Wi-Fi: keep only the hotspot and the USB profiles
find "$R$CONNECTIONS" -type f ! -name 'PiZero-Hotspot.nmconnection' ! -name 'USB Gadget (*).nmconnection' -delete
rm -f "$R"/etc/netplan/*.yaml
# cloud-init would set up the first Pi's Wi-Fi and login again
rm -rf "$R"/var/lib/cloud/*
rm -f "$R"/boot/firmware/{user-data,network-config,meta-data}
touch "$R/etc/cloud/cloud-init.disabled"
sed -i -E 's/ ?ds=nocloud[^ ]*//' "$R/boot/firmware/cmdline.txt"
# identity and history of this Pi
rm -f "$R"/etc/ssh/ssh_host_*
: > "$R/etc/machine-id"
rm -f "$R/var/lib/systemd/random-seed" "$R"/var/lib/NetworkManager/{secret_key,timestamps,seen-bssids} \
    "$R"/var/lib/NetworkManager/*.lease*
find "$R/var/log" -type f \( -name '*.gz' -o -name '*.[0-9]' -o -name '*.old' \) -delete
find "$R/var/log" -type f -exec truncate -s 0 {} +
# default workspace
W="$R$H/WS_PiZero"
find "$W" -mindepth 1 -maxdepth 1 ! -name PiZero -exec rm -rf {} +
cp -r "$SRC/WS_PiZero/." "$W/"
mkdir -p "$W/Student" "$W/Captures"
chown -R "$U:" "$W"

cat > "$R/usr/local/sbin/pizero-firstboot.sh" <<'EOF'
#!/bin/bash
# Runs once at the first start of a card made from an image, then turns itself off.
exec >>/var/log/pizero-firstboot.log 2>&1
echo "=== $(date '+%F %T') first start"
ROOTDEV=$(findmnt -no SOURCE /)
growpart "/dev/$(lsblk -no PKNAME "$ROOTDEV")" "${ROOTDEV##*[!0-9]}"
resize2fs "$ROOTDEV" && echo "OK: card size $(df -h --output=size / | tail -1)"
ssh-keygen -A && echo "OK: own SSH keys"
[ -s /etc/machine-id ] && echo "OK: own machine ID"
systemctl disable pizero-firstboot.service
sync
EOF
chmod 755 "$R/usr/local/sbin/pizero-firstboot.sh"
cat > "$R/etc/systemd/system/pizero-firstboot.service" <<'EOF'
[Unit]
Description=First start of a Pi Zero card: full size and own SSH keys
Before=ssh.service sshd.service
After=systemd-remount-fs.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/pizero-firstboot.sh

[Install]
WantedBy=multi-user.target
EOF
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
ln -sf /etc/systemd/system/pizero-firstboot.service "$R/etc/systemd/system/multi-user.target.wants/"

step "4/5 Checking the image"
ok() { echo "  OK: $*"; }
# No saved password except the hotspot's may be left anywhere in the settings or home folders.
HOTSPOT_PASSWORD=$(sed -n 's/^psk=//p' "$HOTSPOT_FILE")
{
    find "$CONNECTIONS" -type f -exec sed -n 's/^psk=//p' {} +
    sed -nE 's/^ *password: *"?([^"]*)"?$/\1/p' /etc/netplan/*.yaml /boot/firmware/network-config 2>/dev/null || true
} | grep -vxF -- "$HOTSPOT_PASSWORD" | awk 'length >= 8' | sort -u > "$SECRETS" || true
if [ -s "$SECRETS" ]; then
    # /var/lib/apt/lists holds Debian's public package descriptions, where a simple password
    # can appear as normal text.
    FOUND=$(grep -rlFf "$SECRETS" --exclude-dir=lists "$R/etc" "$R/var/lib" "$R/home" "$R/root" "$R/boot/firmware" 2>/dev/null || true)
    [ -z "$FOUND" ] || fail "another Wi-Fi password is still in: $FOUND"
fi
ok "$(wc -l < "$SECRETS") other Wi-Fi passwords searched for, none left"
cmp -s "$HOTSPOT_FILE" "$R$HOTSPOT_FILE" && cmp -s /etc/pizero-net.conf "$R/etc/pizero-net.conf" ||
    fail "the hotspot settings are not the same"
ok "hotspot settings and password are the same as on this Pi"
[ -L "$R/etc/systemd/system/multi-user.target.wants/pizero-net.service" ] || fail "the start check is not on"
ok "start check is on"
[ ! -e "$R$H/.ssh" ] && [ -z "$(ls "$R"/etc/ssh/ssh_host_* 2>/dev/null)" ] || fail "SSH keys are left"
ok "no SSH keys or authorized PCs"
[ -x "$W/PiZero/bin/python" ] && [ -z "$(ls -A "$W/Student" "$W/Captures" | grep -v ':$' || true)" ] || fail "the workspace is not default"
ok "default workspace with the PiZero environment"

step "5/5 Closing the image and calculating its checksum"
umount "$MNT/boot/firmware"
umount "$MNT"
e2fsck -fp "${LOOP}p2" >/dev/null || [ $? -eq 1 ] || fail "the file system in the image has errors"
losetup -d "$LOOP"
LOOP=""
(cd "$OUTDIR" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256")
chown -R "$U:" "$OUTDIR"
sync
DONE=yes
echo
echo "IMAGE READY: $OUT  ($(du -h --apparent-size "$OUT" | cut -f1))  $(date +%H:%M:%S)"
echo "Copy it to the PC and then delete $OUTDIR on this Pi, see IMAGING.md."

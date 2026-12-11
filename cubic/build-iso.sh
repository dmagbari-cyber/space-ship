#!/usr/bin/env bash
set -Eeuo pipefail

readonly XUBUNTU_VERSION="24.04.5"
readonly ISO_NAME="xubuntu-${XUBUNTU_VERSION}-minimal-amd64.iso"
readonly ISO_URL="https://cdimage.ubuntu.com/xubuntu/releases/24.04/release/${ISO_NAME}"
readonly ISO_SHA256="9d47f975696ce496b8be882b6d7cc9079c1ea89fb625ac2c86caa63a4f180033"
readonly SQUASHFS_ISO_PATH="/casper/minimal.squashfs"
readonly MANIFEST_ISO_PATH="/casper/minimal.manifest"
readonly SIZE_ISO_PATH="/casper/minimal.size"
readonly FILESYSTEM_MANIFEST_ISO_PATH="/casper/filesystem.manifest"
readonly FILESYSTEM_SIZE_ISO_PATH="/casper/filesystem.size"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this ISO builder as root (for example, with sudo)." >&2
  exit 1
fi

if [[ "$#" -ne 2 || ! -d "$1" || ! -d "$2" ]]; then
  echo "Usage: sudo bash cubic/build-iso.sh RUNNER_TEMP GITHUB_WORKSPACE" >&2
  exit 1
fi

for tool in curl sha256sum xorriso unsquashfs mksquashfs chroot mount umount mountpoint python3; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Required build tool is missing: $tool" >&2
    exit 1
  fi
done

readonly BUILD_PARENT="$1"
readonly WORKSPACE="$2"
readonly WORK_DIR="$(mktemp -d "${BUILD_PARENT%/}/spaceship-lite-iso.XXXXXX")"
readonly OUTPUT_DIR="${WORKSPACE%/}/dist"
readonly OUTPUT_ISO="${OUTPUT_DIR}/spaceship-lite-xubuntu-${XUBUNTU_VERSION}-amd64.iso"
readonly BASE_ISO="${WORK_DIR}/${ISO_NAME}"
readonly BASE_SQUASHFS="${WORK_DIR}/base-minimal.squashfs"
readonly CUSTOM_SQUASHFS="${WORK_DIR}/custom-minimal.squashfs"
readonly MD5SUM_FILE="${WORK_DIR}/md5sum.txt"
readonly MANIFEST_FILE="${WORK_DIR}/minimal.manifest"
readonly SIZE_FILE="${WORK_DIR}/minimal.size"
readonly FILESYSTEM_MANIFEST_FILE="${WORK_DIR}/filesystem.manifest"
readonly FILESYSTEM_SIZE_FILE="${WORK_DIR}/filesystem.size"
readonly ROOTFS="${WORK_DIR}/rootfs"
readonly CHROOT_SCRIPT="${WORKSPACE%/}/cubic/build-chroot.sh"

mounted_rootfs=""
resolv_saved=0
resolv_replaced=0
policy_saved=0
policy_replaced=0

restore_file() {
  local target="$1" backup="$2" was_saved="$3"
  rm -f -- "$target"
  if [[ "$was_saved" == "1" ]]; then
    cp -a -- "$backup" "$target"
  fi
}

cleanup() {
  local status=$?
  trap - EXIT
  if [[ -n "$mounted_rootfs" && -d "$mounted_rootfs" ]]; then
    for mount_path in "$mounted_rootfs/sys" "$mounted_rootfs/proc" "$mounted_rootfs/dev"; do
      if mountpoint -q "$mount_path"; then
        umount -R "$mount_path" || status=1
      fi
    done
    if [[ "$resolv_replaced" == "1" ]]; then
      restore_file "$mounted_rootfs/etc/resolv.conf" "${WORK_DIR}/resolv.conf.original" "$resolv_saved" || status=1
    fi
    if [[ "$policy_replaced" == "1" ]]; then
      restore_file "$mounted_rootfs/usr/sbin/policy-rc.d" "${WORK_DIR}/policy-rc.d.original" "$policy_saved" || status=1
    fi
  fi
  exit "$status"
}
trap cleanup EXIT

mkdir -p "$OUTPUT_DIR"
printf 'Downloading official Xubuntu %s Minimal ISO...\n' "$XUBUNTU_VERSION"
curl --fail --location --retry 5 --retry-all-errors --output "$BASE_ISO" "$ISO_URL"
printf '%s  %s\n' "$ISO_SHA256" "$BASE_ISO" | sha256sum --check --status
echo "Verified the official Xubuntu ISO SHA-256."

xorriso -osirrox on -indev "$BASE_ISO" \
  -extract "$SQUASHFS_ISO_PATH" "$BASE_SQUASHFS" \
  -extract /md5sum.txt "$MD5SUM_FILE"

if [[ ! -s "$BASE_SQUASHFS" || ! -s "$MD5SUM_FILE" || ! -f "$CHROOT_SCRIPT" ]]; then
  echo "The source ISO or project customization files are incomplete." >&2
  exit 1
fi

mkdir "$ROOTFS"
printf 'Extracting the Xubuntu installation filesystem...\n'
unsquashfs -no-progress -d "$ROOTFS" "$BASE_SQUASHFS"
rm -f -- "$BASE_SQUASHFS"

if [[ ! -d "$ROOTFS/etc" || ! -d "$ROOTFS/dev" || ! -d "$ROOTFS/proc" || ! -d "$ROOTFS/sys" ]]; then
  echo "The extracted installation filesystem is missing required system directories." >&2
  exit 1
fi
mounted_rootfs="$ROOTFS"

if [[ -e "$ROOTFS/etc/resolv.conf" || -L "$ROOTFS/etc/resolv.conf" ]]; then
  cp -a -- "$ROOTFS/etc/resolv.conf" "${WORK_DIR}/resolv.conf.original"
  resolv_saved=1
fi
resolv_replaced=1
rm -f -- "$ROOTFS/etc/resolv.conf"
resolver_source=/etc/resolv.conf
if [[ -r /run/systemd/resolve/resolv.conf ]] \
  && grep -Eq '^nameserver[[:space:]]+(127\.[^[:space:]]*|::1)([[:space:]]|$)' /etc/resolv.conf; then
  resolver_source=/run/systemd/resolve/resolv.conf
fi
cp -L -- "$resolver_source" "$ROOTFS/etc/resolv.conf"

if [[ -e "$ROOTFS/usr/sbin/policy-rc.d" || -L "$ROOTFS/usr/sbin/policy-rc.d" ]]; then
  cp -a "$ROOTFS/usr/sbin/policy-rc.d" "${WORK_DIR}/policy-rc.d.original"
  policy_saved=1
fi
policy_replaced=1
cat > "$ROOTFS/usr/sbin/policy-rc.d" <<'POLICY'
#!/bin/sh
# Do not start services while packages are being installed into an offline image.
exit 101
POLICY
chmod 0755 "$ROOTFS/usr/sbin/policy-rc.d"

cp "$CHROOT_SCRIPT" "$ROOTFS/tmp/spaceship-lite-build-chroot.sh"
mount --rbind /dev "$ROOTFS/dev"
mount --make-rslave "$ROOTFS/dev"
mount -t proc proc "$ROOTFS/proc"
mount --rbind /sys "$ROOTFS/sys"
mount --make-rslave "$ROOTFS/sys"

printf 'Installing SpaceShip Lite into the Xubuntu filesystem...\n'
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive bash /tmp/spaceship-lite-build-chroot.sh

for mount_path in "$ROOTFS/sys" "$ROOTFS/proc" "$ROOTFS/dev"; do
  if mountpoint -q "$mount_path"; then
    umount -R "$mount_path"
  fi
done
restore_file "$ROOTFS/etc/resolv.conf" "${WORK_DIR}/resolv.conf.original" "$resolv_saved"
resolv_saved=0
resolv_replaced=0
restore_file "$ROOTFS/usr/sbin/policy-rc.d" "${WORK_DIR}/policy-rc.d.original" "$policy_saved"
policy_saved=0
policy_replaced=0
mounted_rootfs=""
rm -f -- "$ROOTFS/tmp/spaceship-lite-build-chroot.sh"
chroot "$ROOTFS" apt-get clean
rm -rf -- "$ROOTFS/var/lib/apt/lists/"*

chroot "$ROOTFS" dpkg-query --show --showformat='${Package} ${Version}\n' \
  | LC_ALL=C sort > "$MANIFEST_FILE"
du -sx --block-size=1 "$ROOTFS" | cut -f1 > "$SIZE_FILE"
cp -- "$MANIFEST_FILE" "$FILESYSTEM_MANIFEST_FILE"
cp -- "$SIZE_FILE" "$FILESYSTEM_SIZE_FILE"

for package in flatpak gh git google-chrome-stable zram-tools; do
  if ! grep -q "^${package} " "$MANIFEST_FILE"; then
    echo "Expected package was not recorded in the customized system: $package" >&2
    exit 1
  fi
done

printf 'Compressing the customized installation filesystem...\n'
mksquashfs "$ROOTFS" "$CUSTOM_SQUASHFS" -noappend -comp xz -b 1M \
  -no-progress -processors "$(nproc)"
rm -rf -- "$ROOTFS"

python3 - "$MD5SUM_FILE" "$CUSTOM_SQUASHFS" "$MANIFEST_FILE" "$SIZE_FILE" \
  "$FILESYSTEM_MANIFEST_FILE" "$FILESYSTEM_SIZE_FILE" <<'PY'
import hashlib
import pathlib
import sys

md5_path = pathlib.Path(sys.argv[1])
updates = {
    "./casper/minimal.squashfs": pathlib.Path(sys.argv[2]),
    "./casper/minimal.manifest": pathlib.Path(sys.argv[3]),
    "./casper/minimal.size": pathlib.Path(sys.argv[4]),
    "./casper/filesystem.manifest": pathlib.Path(sys.argv[5]),
    "./casper/filesystem.size": pathlib.Path(sys.argv[6]),
}


def md5_file(path: pathlib.Path) -> str:
    digest = hashlib.md5()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(8 * 1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


digests = {iso_path: md5_file(disk_path) for iso_path, disk_path in updates.items()}
found = set()
rewritten = []
for line in md5_path.read_text().splitlines():
    if not line.strip():
        rewritten.append(line)
        continue
    _, iso_path = line.split(maxsplit=1)
    if iso_path in digests:
        rewritten.append(f"{digests[iso_path]}  {iso_path}")
        found.add(iso_path)
    else:
        rewritten.append(line)

missing = set(digests) - found
if missing:
    raise SystemExit("The source ISO checksum list is missing: " + ", ".join(sorted(missing)))
md5_path.write_text("\n".join(rewritten) + "\n")
PY

printf 'Rebuilding a bootable ISO while replaying the original BIOS/UEFI boot setup...\n'
xorriso -indev "$BASE_ISO" -outdev "$OUTPUT_ISO" \
  -boot_image any replay \
  -rm_r "$SQUASHFS_ISO_PATH" -- \
  -map "$CUSTOM_SQUASHFS" "$SQUASHFS_ISO_PATH" \
  -rm_r "$MANIFEST_ISO_PATH" -- \
  -map "$MANIFEST_FILE" "$MANIFEST_ISO_PATH" \
  -rm_r "$SIZE_ISO_PATH" -- \
  -map "$SIZE_FILE" "$SIZE_ISO_PATH" \
  -rm_r "$FILESYSTEM_MANIFEST_ISO_PATH" -- \
  -map "$FILESYSTEM_MANIFEST_FILE" "$FILESYSTEM_MANIFEST_ISO_PATH" \
  -rm_r "$FILESYSTEM_SIZE_ISO_PATH" -- \
  -map "$FILESYSTEM_SIZE_FILE" "$FILESYSTEM_SIZE_ISO_PATH" \
  -rm_r /md5sum.txt -- \
  -map "$MD5SUM_FILE" /md5sum.txt \
  -commit -end

if [[ ! -s "$OUTPUT_ISO" ]]; then
  echo "The customized ISO was not created." >&2
  exit 1
fi
xorriso -indev "$OUTPUT_ISO" -report_el_torito plain
sha256sum "$OUTPUT_ISO"
printf 'ISO build complete: %s\n' "$OUTPUT_ISO"

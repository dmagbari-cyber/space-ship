#!/usr/bin/env bash
set -euo pipefail

readonly PROFILE_NAME="SpaceShip Lite"
readonly FLATHUB_URL="https://dl.flathub.org/repo/flathub.flatpakrepo"
readonly PRISM_APP_ID="org.prismlauncher.PrismLauncher"
readonly GH_KEYRING="/etc/apt/keyrings/githubcli-archive-keyring.gpg"
readonly GH_SOURCES="/etc/apt/sources.list.d/github-cli.sources"
readonly PRISM_SERVICE="spaceship-lite-prism.service"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this script as root in Cubic's chroot terminal." >&2
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  echo "Cannot identify the base operating system." >&2
  exit 1
fi

# shellcheck disable=SC1091
source /etc/os-release
if [[ "${ID:-}" != "ubuntu" || "${VERSION_ID:-}" != "24.04" ]]; then
  echo "${PROFILE_NAME} ISO builds currently require an Ubuntu 24.04 base image." >&2
  exit 1
fi

if [[ "$(dpkg --print-architecture)" != "amd64" ]]; then
  echo "${PROFILE_NAME} ISO builds currently require an amd64 base image." >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

# Xubuntu Minimal already supplies the graphical desktop. Add only the
# applications and desktop integration needed by this profile.
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates \
  curl \
  flatpak \
  fonts-dejavu-core \
  git \
  gvfs-backends \
  network-manager \
  network-manager-gnome \
  pipewire-audio \
  policykit-1-gnome \
  pavucontrol \
  thunar-volman \
  udisks2 \
  xdg-desktop-portal \
  xdg-desktop-portal-gtk \
  xfce4-power-manager \
  xfce4-terminal \
  zram-tools

# Install GitHub CLI from its official signed APT repository.
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "${GH_KEYRING}"
chmod 0644 "${GH_KEYRING}"
cat > "${GH_SOURCES}" <<'SOURCES'
Types: deb
URIs: https://cli.github.com/packages
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/githubcli-archive-keyring.gpg
SOURCES
apt-get update
apt-get install -y --no-install-recommends gh

# The official Chrome .deb configures Google's signed APT source for updates.
chrome_deb="$(mktemp --suffix=.deb /tmp/google-chrome-stable.XXXXXX)"
trap 'rm -f "${chrome_deb}"' EXIT
curl -fsSL https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb -o "${chrome_deb}"
apt-get install -y --no-install-recommends "${chrome_deb}"
rm -f "${chrome_deb}"
trap - EXIT

# Ensure the NetworkManager applet can manage the target's wired and Wi-Fi links.
if command -v netplan >/dev/null 2>&1; then
  netplan set network.renderer=NetworkManager
  netplan generate
fi
install -d -m 0755 /etc/systemd/system/multi-user.target.wants
if [[ -e /usr/lib/systemd/system/NetworkManager.service || -e /lib/systemd/system/NetworkManager.service ]]; then
  ln -sfn /lib/systemd/system/NetworkManager.service \
    /etc/systemd/system/multi-user.target.wants/NetworkManager.service
fi

# Use a modest compressed swap device for systems with 4 GB of physical RAM.
if [[ -f /etc/default/zramswap ]]; then
  if grep -q '^PERCENT=' /etc/default/zramswap; then
    sed -i 's/^PERCENT=.*/PERCENT=50/' /etc/default/zramswap
  else
    printf '\nPERCENT=50\n' >> /etc/default/zramswap
  fi
  if grep -q '^ALGO=' /etc/default/zramswap; then
    sed -i 's/^ALGO=.*/ALGO=lz4/' /etc/default/zramswap
  else
    printf 'ALGO=lz4\n' >> /etc/default/zramswap
  fi
  if grep -q '^PRIORITY=' /etc/default/zramswap; then
    sed -i 's/^PRIORITY=.*/PRIORITY=100/' /etc/default/zramswap
  else
    printf 'PRIORITY=100\n' >> /etc/default/zramswap
  fi
fi

cat > /etc/sysctl.d/99-spaceship-lite.conf <<'SYSCTL'
# Prefer compressed RAM swap for brief memory pressure on low-memory systems.
vm.swappiness=100
SYSCTL

# Enable zramswap in the installed system without trying to start it in the
# offline Cubic chroot.
install -d -m 0755 /etc/systemd/system/multi-user.target.wants
if [[ -e /usr/lib/systemd/system/zramswap.service || -e /lib/systemd/system/zramswap.service ]]; then
  ln -sfn /lib/systemd/system/zramswap.service \
    /etc/systemd/system/multi-user.target.wants/zramswap.service
fi

# Flatpak's system helper/D-Bus may not be available in Cubic's chroot. Try a
# full system install now; if it cannot complete, install Prism automatically
# on the first boot that has internet access instead.
install -d -m 0755 /var/lib/spaceship-lite /usr/local/sbin
prism_log="/var/log/spaceship-lite-prism-build.log"
if flatpak remote-add --system --if-not-exists flathub "${FLATHUB_URL}" \
  && flatpak install --system --noninteractive --assumeyes flathub "${PRISM_APP_ID}" \
  >"${prism_log}" 2>&1; then
  touch /var/lib/spaceship-lite/prism-installed
  rm -f "${prism_log}"
  echo "Prism Launcher has been included in the ISO."
else
  echo "Prism could not be installed inside the chroot; configuring first-boot installation."
  if [[ -s "${prism_log}" ]]; then
    tail -n 20 "${prism_log}" >&2
  fi

  cat > /usr/local/sbin/spaceship-lite-install-prism <<'PRISM'
#!/usr/bin/env bash
set -euo pipefail

readonly APP_ID="org.prismlauncher.PrismLauncher"
readonly FLATHUB_URL="https://dl.flathub.org/repo/flathub.flatpakrepo"
readonly MARKER="/var/lib/spaceship-lite/prism-installed"

if flatpak info --system "${APP_ID}" >/dev/null 2>&1; then
  touch "${MARKER}"
  exit 0
fi

flatpak remote-add --system --if-not-exists flathub "${FLATHUB_URL}"
flatpak install --system --noninteractive --assumeyes flathub "${APP_ID}"
flatpak info --system "${APP_ID}" >/dev/null
touch "${MARKER}"
PRISM
  chmod 0755 /usr/local/sbin/spaceship-lite-install-prism

  cat > "/etc/systemd/system/${PRISM_SERVICE}" <<'UNIT'
[Unit]
Description=Install Prism Launcher for SpaceShip Lite
Wants=network-online.target
After=network-online.target
StartLimitIntervalSec=0
ConditionPathExists=!/var/lib/spaceship-lite/prism-installed

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/spaceship-lite-install-prism
Restart=on-failure
RestartSec=5min
TimeoutStartSec=30min

[Install]
WantedBy=multi-user.target
UNIT
  ln -sfn "../${PRISM_SERVICE}" \
    "/etc/systemd/system/multi-user.target.wants/${PRISM_SERVICE}"
fi

cat <<'DONE'
SpaceShip Lite Cubic customization is complete.
Finish the remaining Cubic pages and generate the ISO.

Prism is preinstalled when Flatpak can install it in the chroot. Otherwise,
the installed system downloads it automatically after boot when internet is
available. The first-boot install may take several minutes.
DONE

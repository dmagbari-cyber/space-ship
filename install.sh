#!/usr/bin/env bash
set -euo pipefail

readonly PROFILE_NAME="SpaceShip Lite"
readonly FLATHUB_URL="https://dl.flathub.org/repo/flathub.flatpakrepo"
readonly PRISM_APP_ID="org.prismlauncher.PrismLauncher"
readonly GH_KEYRING="/etc/apt/keyrings/githubcli-archive-keyring.gpg"
readonly GH_SOURCES="/etc/apt/sources.list.d/github-cli.list"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this installer as root: sudo bash install.sh" >&2
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  echo "Cannot identify this operating system." >&2
  exit 1
fi

# shellcheck disable=SC1091
source /etc/os-release
if [[ "${ID:-}" != "ubuntu" || "${VERSION_ID:-}" != "24.04" ]]; then
  echo "${PROFILE_NAME} currently supports Ubuntu 24.04 LTS only." >&2
  exit 1
fi

if [[ "$(dpkg --print-architecture)" != "amd64" ]]; then
  echo "Google Chrome and this profile currently require amd64 (x86_64)." >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

# Select a lightweight display manager before installing the desktop packages.
if command -v debconf-set-selections >/dev/null 2>&1; then
  printf '%s\n' 'lightdm shared/default-x-display-manager select lightdm' | debconf-set-selections
fi

apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates \
  curl \
  flatpak \
  fonts-dejavu-core \
  git \
  gvfs \
  gvfs-backends \
  lightdm \
  network-manager \
  network-manager-gnome \
  pipewire-audio \
  policykit-1-gnome \
  pavucontrol \
  thunar \
  thunar-volman \
  udisks2 \
  wireplumber \
  x11-xserver-utils \
  xdg-desktop-portal \
  xdg-desktop-portal-gtk \
  xfce4 \
  xfce4-power-manager \
  xfce4-terminal \
  xserver-xorg \
  zram-tools

# Install GitHub CLI from its official signed APT repository.
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "${GH_KEYRING}"
chmod 0644 "${GH_KEYRING}"
printf 'deb [arch=%s signed-by=%s] https://cli.github.com/packages stable main\n' \
  "$(dpkg --print-architecture)" "${GH_KEYRING}" > "${GH_SOURCES}"

apt-get update
apt-get install -y --no-install-recommends gh

# The official Chrome .deb configures Google's signed APT source for updates.
chrome_deb="$(mktemp --suffix=.deb /tmp/google-chrome-stable.XXXXXX)"
trap 'rm -f "${chrome_deb}"' EXIT
curl -fsSL https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb -o "${chrome_deb}"
apt-get install -y --no-install-recommends "${chrome_deb}"
rm -f "${chrome_deb}"
trap - EXIT

# Install Prism from its primary Linux distribution channel.
flatpak remote-add --system --if-not-exists flathub "${FLATHUB_URL}"
flatpak install --system --noninteractive --assumeyes flathub "${PRISM_APP_ID}"

# Prefer NetworkManager for the desktop's wired and Wi-Fi controls. Preserve
# existing per-interface netplan settings and apply the new renderer at reboot.
if command -v netplan >/dev/null 2>&1; then
  netplan set network.renderer=NetworkManager
  netplan generate
fi
systemctl enable NetworkManager.service

# A modest zram device helps absorb short memory spikes on this 4 GB machine.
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

systemctl enable zramswap.service
systemctl set-default graphical.target

cat <<'DONE'
SpaceShip Lite setup is complete.
Reboot to start the Xfce desktop and enable the NetworkManager desktop controls.

Prism Launcher is available from the applications menu. In Prism's Java settings,
enable Java autodetection and automatic Java downloads for each Minecraft version.
DONE

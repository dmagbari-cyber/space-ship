# SpaceShip Lite

A lightweight Ubuntu-based desktop profile for the detected **HP 290 G2 MT Business PC**:

| Component | Detected specification |
| --- | --- |
| CPU | Intel Core i3-8100, 4 cores |
| Memory | 4 GB RAM |
| Graphics | Intel UHD Graphics 630 (integrated) |
| Architecture | x86-64 / amd64 |

This profile uses **Ubuntu 24.04 LTS** with a minimal **Xfce** desktop, compressed zram swap, and the requested applications: **Google Chrome, Prism Launcher, Git, and GitHub CLI (`gh`)**. It installs Prism from Flathub, Chrome from Google's official Debian package/repository, and GitHub CLI from GitHub's signed APT repository.

This project supports two paths: `install.sh` customizes an existing Ubuntu Server 24.04 installation, while the [GitHub Actions workflow](.github/workflows/build-iso.yml) builds a bootable Xubuntu 24.04 Minimal ISO from this profile. See the [ISO build guide](cubic/README.md) for downloading the workflow artifact or building locally.

## Install

1. Back up anything important. Install Ubuntu Server 24.04 LTS (64-bit) on the target PC using the standard interactive installer. Choose a minimized install variant if offered, leave optional server packages unchecked, and keep an internet connection available.
2. Copy this project onto the installed system (for example, with a USB drive or by cloning your own repository).
3. From the project directory, run:

   ```sh
   sudo bash install.sh
   ```

4. Reboot when the script completes. The machine will start into Xfce; NetworkManager will take over the network configuration at reboot.

The installer checks for Ubuntu 24.04 and amd64 before making changes. It installs only the desktop and support components needed for a usable lightweight system, sets up 2 GB of zram using fast LZ4 compression, and configures the desktop to prefer compressed swap during memory pressure.

## Minecraft on 4 GB RAM

The i3-8100 and UHD 630 can handle light Minecraft use, but **4 GB is a tight limit**, especially because integrated graphics share system memory. For the smoothest experience:

- Prefer vanilla or small modpacks; avoid shaders and large modpacks.
- Start with a 6–8 chunk render distance and lower graphics settings.
- In Prism's Java settings, enable Java autodetection and automatic Java downloads. Set a modest memory limit (around 1.5–2 GB for vanilla/light instances).
- Keep Chrome to a few tabs and close it while playing if the game stutters. Zram can cushion short memory spikes; it cannot replace physical RAM.

The profile keeps the desktop light, but it cannot guarantee smooth performance for workloads that exceed the device's memory or graphics capability.

## Included software

- **Xfce** desktop, LightDM, file manager, terminal, networking, audio, and power controls.
- **Google Chrome Stable**, with Google's APT source for updates.
- **Prism Launcher** from Flathub. Its Flatpak build includes Prism's Java downloader.
- **Git** from Ubuntu's package repositories.
- **GitHub CLI (`gh`)** from GitHub's signed APT repository.

The installer downloads software from the official Ubuntu, Google, GitHub, and Flathub endpoints, so internet access is required. Review `install.sh` before running it if you want to inspect the package and repository changes.

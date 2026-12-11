# Build a SpaceShip Lite ISO

## Recommended: GitHub Actions

The repository workflow builds the ISO on an Ubuntu 24.04 GitHub-hosted runner. It downloads the official Xubuntu 24.04.5 Minimal ISO, verifies its SHA-256, applies `cubic/build-chroot.sh` to the installation filesystem, refreshes the installation manifests, and repacks the original BIOS/UEFI boot setup. It preserves the separate live/installer filesystem. It does not automate or require Cubic's GUI.

The workflow runs when ISO build files are pushed to `main`; you can also start it manually from the repository's **Actions** tab with **Build SpaceShip Lite ISO → Run workflow**. Download `spaceship-lite-xubuntu-24.04.5-amd64.iso` from the completed run's artifacts. Artifacts are retained for seven days.

## Manual Cubic build

This project also includes a Cubic customization script for an **Xubuntu 24.04 Minimal** ISO. Use a separate Ubuntu 24.04 amd64 build computer; the ISO build needs substantially more disk space and memory than the HP target.

## What you need

- An Ubuntu 24.04 amd64 build computer. **8 GB RAM and 30 GB free disk space are recommended**; the HP target has only 4 GB and may be slow for ISO creation.
- An internet connection while building. The script downloads Chrome, GitHub CLI, and application packages.
- The latest **Xubuntu 24.04 LTS Minimal** ISO from [xubuntu.org/download](https://xubuntu.org/download/).
- A copy of this project on the Ubuntu build computer (for example, via USB or by cloning your repository).
- [Cubic](https://github.com/PJ-Singh-001/Cubic), which remasters Ubuntu-family live ISO images.

Install Cubic on the Ubuntu build computer using its [official instructions](https://github.com/PJ-Singh-001/Cubic/wiki/Install-Cubic). The usual Ubuntu 24.04 commands are:

```sh
sudo apt-add-repository universe
sudo apt-add-repository ppa:cubic-wizard/release
sudo apt update
sudo apt install --no-install-recommends cubic
```

Cubic runs with elevated privileges. Use the official project source and build in a dedicated Ubuntu machine or VM rather than running unfamiliar customization scripts on your everyday system.

## Create the ISO in Cubic

1. Start Cubic and create a new project in a directory with plenty of free space.
2. Select the downloaded Xubuntu 24.04 Minimal ISO as the original image.
3. On Cubic's terminal page, change to `/root`, then use Cubic's **Copy files** button to copy this project's `cubic/build-chroot.sh` into `/root` in the chroot. Cubic's terminal copy feature is documented on its [Terminal Copy Page](https://github.com/PJ-Singh-001/Cubic/wiki/Terminal-Copy-Page).
4. In Cubic's terminal, run:

   ```sh
   bash /root/build-chroot.sh
   ```

5. Wait for the script to finish, then continue through Cubic's remaining pages and generate the ISO. Save it with a descriptive name such as `spaceship-lite-24.04-amd64.iso`.
6. Test the ISO in a virtual machine before writing it to a USB drive. Confirm the live desktop starts and the installer works. Back up the HP's files before installing the new system.

## What the customization does

- Keeps Xubuntu's existing Xfce desktop and graphical installer.
- Adds Chrome Stable, Git, GitHub CLI (`gh`), Flatpak, desktop integration, and 2 GB zram configuration.
- Installs Prism Launcher from Flathub during the build when possible. If Flatpak cannot install in Cubic's chroot, the installed system retries automatically after boot once network access is available. That fallback requires an internet connection and may take several minutes; log out and back in if the app menu does not refresh immediately.
- Does not create user accounts, repartition disks, or install the ISO onto a drive.

`cubic/build-chroot.sh` supports Ubuntu 24.04 amd64 chroots. Run it either in Cubic's terminal or through `cubic/build-iso.sh`; it is not intended to run directly on Windows, an installed host system, or the live desktop session.

For a simpler non-ISO installation, see the root [README](../README.md) and its existing `install.sh` path.

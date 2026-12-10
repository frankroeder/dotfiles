# dotfiles

![](https://flat.badgen.net/badge/platform/Aurora,Linux,macOS?list=|)
![](https://flat.badgen.net/badge/license/MIT/green)

<p align="center">
  <a href="https://github.com/user-attachments/assets/bfd9cf10-891c-4d46-8304-b04071e4bdf5"><img src="https://github.com/user-attachments/assets/bfd9cf10-891c-4d46-8304-b04071e4bdf5" width="24.5%" alt="Desktop: bar, Neovim, Ghostty, a PDF"></a>
  <a href="https://github.com/user-attachments/assets/60f884b3-ec69-4488-a8b8-e9aedc3576f8"><img src="https://github.com/user-attachments/assets/60f884b3-ec69-4488-a8b8-e9aedc3576f8" width="24.5%" alt="Launcher search"></a>
  <a href="https://github.com/user-attachments/assets/7ec2c464-f594-4eff-a974-175815a86366"><img src="https://github.com/user-attachments/assets/7ec2c464-f594-4eff-a974-175815a86366" width="24.5%" alt="Quick Dashboard"></a>
  <a href="https://github.com/user-attachments/assets/1561db5c-2ac0-49c4-86aa-f17156542bd4"><img src="https://github.com/user-attachments/assets/1561db5c-2ac0-49c4-86aa-f17156542bd4" width="24.5%" alt="Network pane"></a>
</p>
<p align="center"><sub>
  Hyprland, Quickshell (bar, launcher, Quick panes), Ghostty and Neovim on a MacBook Pro.
  Names, addresses and networks are mock data.
</sub></p>

https://github.com/user-attachments/assets/335dd345-090f-49c2-abb6-c791a869c5dd

My personal dotfiles: Apple Silicon Linux ([Aurora Fedora Remix](https://aurorasilicon.org)) first, also macOS and
plain Linux.

## Installation

Clone the repository as `~/.dotfiles`, then run a **profile** (logic in `install.sh`, `make` wraps it):

| Setup | Command |
| --- | --- |
| Apple Silicon Linux (Aurora Fedora Minimal + Hyprland) | `make aurora` |
| macOS Intel/ARM | `make macos` |
| Linux with sudo | `make linux` |
| Linux without sudo | `make minimal` |
| Bash-only, no tooling | `make micro` |

Profiles are idempotent: rerun one to refresh configs and symlinks. A required step that fails stops the run.
Single components: `./install.sh <name>` (`./install.sh help`), `--no-sudo` skips root steps. `make after`: git setup,
Treesitter parsers, desktop services. Checks: `make doctor` (binaries, services, symlinks),
`make test` (container), `make test-asahi`. Maintenance: `make check` (Neovim health), `make benchmark`, `make format`,
`make uninstall`.

## Apple Silicon (Aurora)

### Install
1. **macOS** (fresh or wiped): update it, then run the Aurora installer app from
   [aurora-installer releases](https://github.com/aurora-silicon/aurora-installer/releases)
   ([supported Macs](https://aurorasilicon.org/devices/)). Shrink macOS to the smallest size the installer allows and
   give the rest to Linux. Choose **Aurora Fedora Remix**, profile **minimal**.
   Encryption is built in and on by default (see [Disk encryption](asahi/README.md#disk-encryption)).
2. **First boot**: the tty1 wizard creates the user. Its password is also the disk password. Reinstalling? Use the
   **same user name, password (keyring) and hostname** (restic groups snapshots by host).
3. **From the tty**:
```sh
nmcli device wifi connect "SSID" --ask
sudo timedatectl set-timezone Europe/Berlin     # the image defaults to UTC
sudo hostnamectl hostname <old-hostname>        # reinstall: as before
sudo dnf install -y git make restic             # make is not in the minimal image
```
4. Either **restore** your home first ([Restore after a reinstall](asahi/README.md#restore-after-a-reinstall)), which brings
   `~/.dotfiles` back with any uncommitted work, or start fresh:
```sh
git clone https://github.com/frankroeder/dotfiles.git ~/.dotfiles
cd ~/.dotfiles && make aurora && systemctl reboot
```

`make aurora` (= `make asahi`) installs packages and Flatpaks, links the configs, sets up snapper, provisions the
speakers (`aurora-speaker-upgrade`), and at the end calibrates Touch ID and enrols a finger. It is idempotent: rerun it
after a failure or a `git pull` (close Flatpak apps first: snapper setup moves their caches and `~/Nextcloud` into
own subvolumes). You get Hyprland with Ghostty, Quickshell (bar, launcher, notifications, lock screen:
Touch ID or password) and hypridle. Log in on tty1 to start Hyprland.

5. **After the first login**:
   - `asahi/bin/asahi-debug` should show no FAIL. A speaker FAIL means `sudo aurora-speaker-upgrade` did not run
     (offline): run it, then reboot.
   - Sign in to the Nextcloud app. `~/Nextcloud` is not in the backup, and `~/.claude/settings.json`, `~/.claude/CLAUDE.md`
     and `~/.grok/AGENTS.md` point into it (`./install.sh agents` re-creates the links once `portal/` has synced).
   - Wi-Fi, Bluetooth pairings and web logins are done by hand. LocalSend receives only on a network in firewalld's
     home zone: `nmcli connection modify "<Wi-Fi name>" connection.zone home`.

More in the [Aurora guide](asahi/README.md): [sleep and idle](asahi/README.md#sleep-and-idle),
[disk encryption and Touch ID](asahi/README.md#disk-encryption), [backup and restore](asahi/README.md#backup--restore),
[malfunction](asahi/README.md#malfunction).

## Local configuration files
Optional, untracked: `~/.local.gitconfig`, `~/.local.zsh`, `~/.local.tmux`, `~/.localnvim.lua`.

## References and inspiration

| Area | Projects |
| --- | --- |
| OS | [Aurora Fedora Remix](https://github.com/aurora-silicon/fedora-aurora): kernel, audio, Touch ID, power handling |
| Desktop stack | [Hyprland](https://github.com/hyprwm/Hyprland), [Quickshell](https://github.com/quickshell-mirror/quickshell), [Ghostty](https://github.com/ghostty-org/ghostty), [Neovim](https://github.com/neovim/neovim) |
| Desktop ideas | [Omarchy](https://github.com/omacom/omarchy) and [Omarchy Mac](https://github.com/omacom/omarchy-mac): idle and lock flow, panels, screensaver, toasts |
| Launcher and panes | [Ryoku](https://github.com/Ryoku-dev/ryoku) (launcher, Displays pane), [caelestia](https://github.com/caelestia-dots/shell) (tray menus, network details), [end-4](https://github.com/end-4/dots-hyprland) (app actions in search), [hyprconf](https://github.com/shell-ninja/hyprconf) (running-app dots, theme flavours) |
| Widgets | [omarchy-bluetooth-monitor](https://github.com/uBruckhaus/omarchy-bluetooth-monitor) (device batteries), [omarchy-wlan-monitor](https://github.com/uBruckhaus/omarchy-wlan-monitor) (LAN devices), [limitbar](https://github.com/dancik/limitbar) (usage chip) |
| macOS | [yabai](https://github.com/asmvik/yabai), [skhd](https://github.com/asmvik/skhd), [SketchyBar](https://github.com/FelixKratz/SketchyBar), [AeroSpace](https://github.com/nikitabobko/AeroSpace), [FlashSpace](https://github.com/wojciech-kulik/FlashSpace) |
| Shell | [oh-my-zsh](https://github.com/robbyrussell/oh-my-zsh), [htr3n/zsh-config](https://github.com/htr3n/zsh-config), [pure](https://github.com/sindresorhus/pure) |

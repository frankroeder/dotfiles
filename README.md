# dotfiles

![](https://flat.badgen.net/badge/platform/Aurora,Linux,macOS?list=|)
![](https://flat.badgen.net/badge/license/MIT/green)

<!-- Assets live in a GitHub issue (not in the repo): replace the four URL_* and URL_TOUR with the uploaded links. -->
<p align="center">
  <a href="https://github.com/user-attachments/assets/bfd9cf10-891c-4d46-8304-b04071e4bdf5"><img src="https://github.com/user-attachments/assets/bfd9cf10-891c-4d46-8304-b04071e4bdf5" width="24.5%" alt="Desktop: bar, Neovim, Ghostty, a PDF"></a>
  <a href="https://github.com/user-attachments/assets/60f884b3-ec69-4488-a8b8-e9aedc3576f8"><img src="https://github.com/user-attachments/assets/60f884b3-ec69-4488-a8b8-e9aedc3576f8" width="24.5%" alt="Launcher search"></a>
  <a href="https://github.com/user-attachments/assets/7ec2c464-f594-4eff-a974-175815a86366"><img src="https://github.com/user-attachments/assets/7ec2c464-f594-4eff-a974-175815a86366" width="24.5%" alt="Quick Dashboard"></a>
  <a href="https://github.com/user-attachments/assets/1561db5c-2ac0-49c4-86aa-f17156542bd4"><img src="https://github.com/user-attachments/assets/1561db5c-2ac0-49c4-86aa-f17156542bd4" width="24.5%" alt="Network pane"></a>
</p>
<p align="center"><sub>
  Hyprland, Quickshell (bar, launcher, Quick panes), Ghostty and Neovim on a MacBook Pro.
  Names, addresses and networks are mock data.:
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
   Encryption is built in and on by default (see [Disk encryption](#disk-encryption)).
2. **First boot**: the tty1 wizard creates the user. Its password is also the disk password. Reinstalling? Use the
   **same user name, password (keyring) and hostname** (restic groups snapshots by host).
3. **From the tty**:
```sh
nmcli device wifi connect "SSID" --ask
sudo timedatectl set-timezone Europe/Berlin     # the image defaults to UTC
sudo hostnamectl hostname <old-hostname>        # reinstall: as before
sudo dnf install -y git make restic             # make is not in the minimal image
```
4. Either **restore** your home first ([Restore after a reinstall](#restore-after-a-reinstall)), which brings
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

### Sleep and idle
hypridle runs `asahi-idle`. On battery: dim after 2.5 min, lock and screen off after 5, sleep a minute later. On AC:
screensaver after 3 min, dim after 5, lock and screen off after 10, then sleep. Lid close and the power key sleep too
(Aurora's logind defaults); the lock is up before every sleep. Sleep is suspend-to-RAM (`deep`) where the Aurora kernel
offers it for the Mac (`cat /sys/power/mem_sleep`), else s2idle; no hibernation. Idle sleep waits while audio plays, an
external display is on or a stay-awake hold is set: the Battery pane (Super+Ctrl+P) lists the holds and the last sleeps'
drain.

### Disk encryption
The installer encrypts the root (LUKS2) by default. One password protects the account and the disk. No recovery key
is made, and `passwd` does not change the disk password (`sudo cryptsetup luksChangeKey <partition>` does). Add a
recovery key and keep it off the Mac:
```sh
lsblk -f                                         # the crypto_LUKS partition, e.g. nvme0n1p6
sudo systemd-cryptenroll --recovery-key /dev/nvme0n1p6
```
`asahi-debug` checks that the root is on LUKS and that no temporary key or header copy is left on the unencrypted
`/boot`. The root asks for its password at boot: Secure Enclave unlock (`aurora-sep-fde`) is installed but not set up.

**Touch ID and macOS**: Linux and macOS share the Secure Enclave's anti-replay state. If it is written wrongly, macOS
with FileVault cannot unlock and needs a DFU restore, which erases the Mac. Aurora's xART guard (on by default on M2)
refuses to rewrite macOS's records. Keep a macOS backup while Touch ID is on in Linux. After a reinstall the guard may
refuse the new Linux records: `sudo aurora-xart reset-touchid`, reboot, `./install.sh asahi-touchid`.

## Backup & restore
`asahi-timemachine` (restic) backs up `~`, encrypted, to the USB drive `LinuxDrive` or an SFTP host every ≥ 72 h, and on
demand from the Quick pane **Backup** (Super+Ctrl+R: back up, browse, restore). snapper keeps hourly and daily
snapshots of `/` and `/home` on the same disk.

- **Keep off the Mac** (password manager): `~/.config/asahi-timemachine/{password,config,id_ed25519}`. Without the
  password the backup cannot be read.
- **Not backed up**: everything outside `~`, caches (any dir with a `CACHEDIR.TAG`, which includes uv tools such as
  `ty`: `make aurora` reinstalls them), Flatpak apps (their data in `~/.var/app` is backed up), `~/Nextcloud`, the
  Trash, `node_modules` / `.venv` / `build` / `cache` dirs (Mason's Node language servers: `:MasonInstall --force <name>`),
  and dirs with a `.nobackup` file. Copy what you need from excluded dirs (e.g. LaTeX `build/` PDFs) aside
  before a wipe.

### Restore after a reinstall
After step 3 of [Install](#install):
```sh
mkdir -pm 700 ~/.config/asahi-timemachine       # copy password, config, id_ed25519 here (chmod 600)
udisksctl mount -b /dev/disk/by-label/LinuxDrive
export RESTIC_PASSWORD_FILE=~/.config/asahi-timemachine/password
export RESTIC_REPOSITORY=/run/media/$USER/LinuxDrive/restic-asahi
restic snapshots --tag asahi                                       # newest is last: <id>
restic restore <id>:/home/$USER --target ~ --dry-run               # then without --dry-run
restic tag --add keep <id>         # pin it: the first new backup's cleanup keeps one snapshot per day
sudo restorecon -R ~
cd ~/.dotfiles && make aurora && systemctl reboot
asahi-timemachine status | jq .timer                               # "active"; else asahi-timemachine init
```
From the SFTP host instead of the drive (host, port and path are in `config`):
```sh
c=~/.config/asahi-timemachine; . $c/config
export RESTIC_PASSWORD_FILE=$c/password
export RESTIC_REPOSITORY="sftp:$TM_SFTP:$TM_SFTP_PATH"
sftp -P "${TM_PORT:-22}" -i $c/id_ed25519 "$TM_SFTP"               # accept the host key, then: bye
restic -o sftp.command="ssh -F /dev/null -i $c/id_ed25519 -o IdentitiesOnly=yes -p ${TM_PORT:-22} $TM_SFTP -s sftp" \
  snapshots --tag asahi                                            # same -o for restore
```

### Malfunction
- **Lost or broken file in `~`**: Quick pane **Backup** → Restore (to `~/Restored/…`), or the hourly copy in
  `/home/.snapshots/<N>/snapshot/$USER/` (`snapper -c home list`, no sudo).
- **Stuck on the lock screen**: Fn+Ctrl+Alt+F3, log in, `pkill -f asahi-lock; pkill -f remix/lock.qml; hyprctl
  --instance 0 eval 'hl.clear_crashed_lockscreen()'`, back with Fn+Ctrl+Alt+F2.
- **Bad update**: pick the older kernel in the GRUB menu. To roll `/` back (it mounts `subvol=root`, so
  `snapper rollback` does nothing; `/boot` and the ESP are not in snapshots):
```sh
sudo snapper -c root list                          # <N> from before the breakage
sudo mount -o subvolid=5 /dev/mapper/root /mnt
sudo mv /mnt/root /mnt/root.broken
sudo btrfs subvolume snapshot /mnt/root.broken/.snapshots/<N>/snapshot /mnt/root
sudo rmdir /mnt/root/.snapshots && sudo mv /mnt/root.broken/.snapshots /mnt/root/
sudo umount /mnt && systemctl reboot               # pick a kernel whose modules are in <N>
# later: mount again, sudo btrfs subvolume delete -R /mnt/root.broken
```
  Touch ID failing after a rollback: `sudo aurora-xart reset-touchid`.
- **No GRUB after a Stage 2 (m1n1) update**: a new Stage 2 boots once as a trial and falls back by itself. If it
  does not, boot macOS (hold power → Options) and restore the previous one:
```sh
diskutil list                                      # ESP "EFI - AUROR" (FAT, 500 MB), e.g. disk0s4
diskutil mount disk0s4
cd "/Volumes/EFI - AUROR/m1n1" && cp boot.bin boot.bin.bad && cp boot.bin.prev boot.bin
```

## Local configuration files
Optional, untracked: `~/.local.gitconfig`, `~/.local.zsh`, `~/.local.tmux`, `~/.localnvim.lua`.

## Credits
The Aurora setup draws from [Omarchy](https://github.com/omacom/omarchy) and
[Omarchy Mac](https://github.com/omacom/omarchy-mac); the Quickshell launcher and Displays pane take design cues from
[Ryoku](https://github.com/Ryoku-dev/ryoku). Also: [Neovim](https://github.com/neovim/neovim),
[oh-my-zsh](https://github.com/robbyrussell/oh-my-zsh), [htr3n/zsh-config](https://github.com/htr3n/zsh-config),
[pure](https://github.com/sindresorhus/pure), [AeroSpace](https://github.com/nikitabobko/AeroSpace),
[Ghostty](https://github.com/ghostty-org/ghostty).

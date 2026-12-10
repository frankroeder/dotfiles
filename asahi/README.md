# Aurora guide

Day-to-day and recovery notes for the Apple Silicon setup. Install steps: [README](../README.md#install).

## Sleep and idle
hypridle runs `asahi-idle` (timings as Omarchy). On battery: dim after 2.5 min, lock and screen off after 5. On AC: the
screensaver after 2.5 min, dim after 5, lock and screen off after 15. A fullscreen window (slides, a PDF) delays this: dim
after 10 min, lock and screen off after 15; none of it while it shows on an external display. Idle never sleeps the Mac (as Omarchy): lid close, the power key and Sleep in
the menu do (Aurora's logind defaults); the lock is up before every sleep. Sleep is suspend-to-RAM (`deep`) where the
Aurora kernel offers it for the Mac (`cat /sys/power/mem_sleep`), else s2idle; no hibernation. The Battery pane
(Super+Ctrl+P) lists what holds the idle steps and the last sleeps' drain.

## Disk encryption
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
After step 3 of [Install](../README.md#install):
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

## Malfunction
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

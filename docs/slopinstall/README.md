# slopinstall reference

`slopinstall` is a [slopsh](https://github.com/Slopinux/slopsh) script. It fills an empty disk with the
packages on its medium and, when network is available, optionally enables official repository channels
from `/etc/spam/channels.toml` and installs extra packages selected through an interactive
archinstall-style menu. Offline installation (`core` only from the medium) always works as a fallback.
The decision behind it is
[D-284](https://github.com/Slopinux/slopinux/blob/main/docs/DECISIONS.md) of the main repository.

## What the medium must have

`Slopinux/slopinux` builds the medium. `slopinit` starts the script there, with the console:

| Path | Contents |
|---|---|
| `/media/disk.img` | the template for [slopdisk](https://github.com/Slopinux/slopdisk): partition table, boot partition, and a small ext4 with everything that is in no package, and links to the programs of the packages. In the boot partition the loader is `EFI/BOOT/BOOTX64.NEW`, and the third line of `slopboot.conf` has ` root=PARTUUID=XXXXXXXX-02 ` |
| `/media/core/` | a signed copy of the SPAM repository `core` with the packages of the lock |
| `/media/core.sha256` | the fingerprint of the root metadata of `core` |
| `/media/base.lock.json` | the lock: the exact version and archive of every package |
| `/media/links` | every link of the template, one on each line: its path, a blank and its target. One of them is `/init` |
| `/bin` | `slopsh`, `slopbox` with its links, `slopctl`, `slopdisk`, `spam` (and `slopnet` for online channel/package installs) |
| `/etc/spam/channels.toml` | optional official repository channel catalog (`core`, `extra`, `community`, `dev`) |

`/mnt` must be an empty directory.

## What it does

1. It looks at the memory: 384 MiB are needed, because the packages are in memory too. It adds the repository of the medium to the running system. That finds out whether its metadata is still valid and
   the computer has the right date, before the disk is written. It also reads the list of the links.
2. It shows the whole disks in `/sys/block` with their size and, if the kernel knows it, their model. It leaves out
   CD drives, card readers without a card and disks that are only in memory.
3. It presents an interactive archinstall-style menu:
   - `1. Disk`: choose the target disk (pre-selected when only one disk exists).
   - `2. Repositories`: toggle optional official channels listed in `/etc/spam/channels.toml` (`extra`, `community`, `dev`; `core` is always enabled), keeping fixed catalog priority order and showing channel warnings (`community`, `dev`).
   - `3. Packages`: enter space-separated additional package names (for example `sled`) to install during installation, or `clear` to reset. Invalid names, flags, and paths are rejected.
   - `4. Network`: show online/offline status (via `/etc/resolv.conf`) and wait up to 5 seconds for DHCP when `slopnet` is present.
   - `5. Install`: show a summary and ask for exact confirmation (`INSTALL vda` byte for byte, or `INSTALL <disk>` when multiple disks exist and none was pre-selected). Until then nothing is written.
   - `6. Abort`: exit without touching any disk.
4. `slopdisk write`: the disk must be unused, large enough and completely empty. Then it writes the template and compares
   it, and gives the disk a random identifier. The ext4 is mounted and grows to the whole disk.
5. `spam bootstrap` installs `slopbase` exactly as the lock says. The repository on the medium is then removed from
   the new system, but SPAM keeps what it trusts: the online `core` can only be a newer state of it.
6. If optional repositories or extra packages were selected, the network was online at confirmation time, and the
   medium's `/media/core.sha256` matches `[core].root_sha256` in `/etc/spam/channels.toml` (development or custom
   media with a different `core` stay offline so they never mix with official channels), the installer enables `core`
   and each selected channel in fixed catalog order via `spam --sysroot /mnt repo enable NAME` and installs each
   requested package via `spam --sysroot /mnt install -- NAME`. If `core` or any selected channel fails to enable,
   lower-priority channels and all extra package installs are deferred (so a package is never silently resolved from a
   lower-priority channel), the failure is reported clearly, and the base disk is still verified and made bootable.
   When offline at confirmation time (even if DHCP completes while the disk is being written), optional steps are
   skipped with a clear notice so the base offline installation completes cleanly.
7. The disk is unmounted, the cache is dropped, and the packages and the links are read again from the disk: `spam check`,
   and every link of the list. It must have the same target, and if that is in the SPAM profile, it must be there. SPAM does not
   know these links, and without `/init` the disk would not boot.
8. The boot entry gets the identifier of the disk. The loader gets its right name as the very last step, after
   everything else was read back. So an interrupted installation leaves a disk that does not start, and the computer goes
   on to the medium.
9. The installer waits for Enter and switches the computer off, also after an error or Ctrl-C. When the console hangs up
   it does not wait.

Before both questions, the confirmation and this last one, the installer drops for a second what was typed too early. So
Enter pressed while the packages are installed does not switch the computer off before anybody has read the result.

If something fails, no later step runs. The last message then says whether the disk may have been changed. In that case
it must be empty again before the next try, and Slopinux has no tool for that yet.

## Limits

- The kernel of the medium must have a driver for the disk. A disk with sectors of 4096 bytes, or of 2 TiB and more, is
  refused.
- The metadata of the medium is valid for one month. After that SPAM refuses it, and a newer medium is needed.
- The kernel is part of the template and is in no package, so `spam upgrade` does not update it.

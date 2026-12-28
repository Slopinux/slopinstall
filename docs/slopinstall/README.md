# slopinstall reference

`slopinstall` is a [slopsh](https://github.com/Slopinux/slopsh) script. It fills an empty disk with the
packages on its medium, without a network. The decision behind it is
[D-284](https://github.com/Slopinux/slopinux/blob/main/docs/DECISIONS.md) of the main repository.

## What the medium must have

`Slopinux/slopinux` builds the medium. `slopinit` starts the script there, with the console:

| Path | Contents |
|---|---|
| `/media/disk.img` | the template for [slopdisk](https://github.com/Slopinux/slopdisk): partition table, boot partition, and a small ext4 with everything that is in no package, and links to the programs of the packages |
| `/media/core/` | a signed copy of the SPAM repository `core` with the packages of the lock |
| `/media/core.sha256` | the fingerprint of the root metadata of `core` |
| `/media/base.lock.json` | the lock: the exact version and archive of every package |
| `/bin` | `slopsh`, `slopbox` with its links, `slopctl`, `slopdisk`, `spam` |

`/mnt` must be an empty directory.

## What it does

1. It adds the repository of the medium to the running system. That finds out whether its metadata is still valid and
   the computer has the right date, before the disk is written.
2. `slopdisk check`: the disk `vda` must be a whole disk, unused, large enough and completely empty.
3. It asks. Only `INSTALL vda` goes on; blanks before and after it do not matter. Until then nothing is written.
4. `slopdisk write` writes the template and compares it. The ext4 is mounted and grows to the whole disk.
5. `spam bootstrap` installs `slopbase` exactly as the lock says. The repository on the medium is then removed from
   the new system, but SPAM keeps what it trusts: the online `core` can only be a newer state of it.
6. The disk is unmounted, the cache is dropped, and everything is read again from the disk: `spam check`, and whether
   each link to a program leads to something.
7. The computer switches off, also after an error or Ctrl-C.

If something fails, no later step runs. The last message then says whether the disk may have been changed. In that case
it must be empty again before the next try, and Slopinux has no tool for that yet.

## Limits

- Only the disk `vda`, a virtio disk. `slopdisk` can use others, but nothing here offers a choice.
- The metadata of the medium is valid for one month. After that SPAM refuses it, and a newer medium is needed.
- The kernel is part of the template and is in no package, so `spam upgrade` does not update it.

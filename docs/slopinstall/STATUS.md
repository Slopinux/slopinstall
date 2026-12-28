# slopinstall status

Only verified facts, current state only: replace outdated text, do not add a log
(AGENTS.md §2). Older evidence: [STATUS-ARCHIVE.md](https://github.com/Slopinux/slopinux/blob/main/docs/STATUS-ARCHIVE.md).

## In progress

| Agent / model | Since | Task |
|---|---|---|

## State

### slopinstall

- **State:** SYSTEM-TESTED
- **Implemented:** `/init` of the installer medium: writes the disk image to a blank `/dev/vda`, reads it back and compares it (D-228)
- **Missing:** other disks than a virtio disk of exactly 321 MiB with 512-byte sectors
- **Builds:** `make slopinstall`; package `slopinstall` with `libexec/slopinstall`
- **Tests:** `slopinstall-test` 56 checks PASS 2026-12-24; whole medium: [stage10](https://github.com/Slopinux/slopinux/blob/main/docs/stage10/STATUS.md)
- **Known problems:** a fixed empty virtio disk only

## Known issues

None recorded besides *Known problems* above.

## Next tasks

1. The first release from this repository, 0.1.0. An owner sets the tag, signs the package and publishes it in
   `dev` and then in `core`, which has the same program under its old name, `stage10-install` (D-279). The
   first image locks need the new name there.
2. In Slopinux/slopinux, take the program from its package, and then remove the copy there
   ([the steps](https://github.com/Slopinux/slopinux/blob/main/docs/DECENTRALIZATION.md#moving-a-component)).
3. After that the program becomes a `slopsh` script that installs packages with a new command of `spam`
   ([slopinux#580](https://github.com/Slopinux/slopinux/issues/580)). The owners decided on 2026-12-28 to finish the
   move to separate repositories with this program first.

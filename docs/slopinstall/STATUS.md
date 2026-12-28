# slopinstall status

Only verified facts, current state only: replace outdated text, do not add a log
([AGENTS.md §2](https://github.com/Slopinux/slopinux/blob/main/AGENTS.md)).

## In progress

| Agent / model | Since | Task |
|---|---|---|
| Claude Opus 5.6 | 2026-12-28 | Version 0.2.0, the script ([slopinux#580](https://github.com/Slopinux/slopinux/issues/580)) |

## State

### slopinstall

- **State:** INTEGRATION-TESTED
- **Implemented:** the installer as a `slopsh` script ([README.md](README.md)). Version 0.1.0 was a C program that copied
  a whole disk image (D-228), and the media that Slopinux/slopinux builds still have that one.
- **Missing:** a choice of the disk
- **Builds:** `make slopinstall`; package `slopinstall` with `libexec/slopinstall`
- **Tests:** `boot-test-slopinstall` 28 runs PASS 2026-12-28. With a whole medium, built in Slopinux/slopinux, it
  installed a blank virtual disk without network. That system booted, was upgraded, rolled back and booted again
  (`run-test-medium` there).
- **Known problems:** see below

## Known issues

- After a failure in the middle the disk is not empty, and nothing on the medium can erase it.

## Next tasks

1. Slopinux/slopinux builds the medium and tests it. That needs releases of
   [SPAM](https://github.com/Slopinux/spam) with `bootstrap --locked-from` and of
   [slopdisk](https://github.com/Slopinux/slopdisk).
2. The release 0.2.0. An owner sets the tag, signs the package and publishes it.

# slopinstall status

Only verified facts, current state only: replace outdated text, do not add a log
([AGENTS.md §2](https://github.com/Slopinux/slopinux/blob/main/AGENTS.md)).

## In progress

| Agent / model | Since | Task |
|---|---|---|

## State

### slopinstall

- **State:** INTEGRATION-TESTED
- **Implemented:** the installer as an archinstall-style interactive `slopsh` script ([README.md](README.md)) with disk selection, optional official repository channel selection from `/etc/spam/channels.toml`, extra package selection, online install via `spam --sysroot`, and offline `core`-only fallback. Version 0.1.0 was a C program that copied
  a whole disk image (D-228).
- **Missing:** erasing a disk that is not empty
- **Builds:** `make slopinstall`; package `slopinstall` with `libexec/slopinstall`
- **Tests:** `boot-test-slopinstall` 100 runs PASS, `run-test-console` 7 runs PASS, `make check` (`repro-check`, `analyze`, `ubsan-check`) PASS 2027-01-01. Version 0.2.0 with a whole medium, built in Slopinux/slopinux, it
  installed a blank virtual disk without network. That system booted, was upgraded, rolled back and booted again
  (`run-test-medium` there).
- **Known problems:** see below

## Known issues

- After a failure in the middle the disk is not empty, and nothing on the medium can erase it.

## Next tasks

1. The release 0.3.0 with the archinstall-style menu, optional repository channel selection, and extra package installation, made with SDK 5 ([D-288](https://github.com/Slopinux/slopinux/blob/main/docs/DECISIONS.md)). An owner sets the tag,
   signs the package and publishes it in `dev` and `core`, which have 0.2.1.
2. Erasing a disk that is not empty (see *Missing*), if the owners want it.

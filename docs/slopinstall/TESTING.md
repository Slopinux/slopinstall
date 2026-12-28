# slopinstall tests

Shared rules, deadlines and quality gates: [TESTING.md](https://github.com/Slopinux/slopinux/blob/main/docs/TESTING.md).

- `make run-tests` boots `boot-test-slopinstall` (`tests/slopinstall/boot.sl`) in QEMU. The real script runs there 30
  times with replaced `slopdisk`, `mount`, `umount`, `spam` and `slopctl`, which only write down their calls. The cases:
  the good run with every call in its order; nine wrong or missing answers; a failure of each of the 14 calls; a copy
  of `passwd` that is longer, shorter or empty; two links that lead to nothing; and Ctrl-C while a tool runs. After a failure
  no other tool may run except the one that switches off, and the script may not say that Slopinux is installed.
- `make check` has no host test: the script would call the tools of the build computer.

The replaced tools do not show that the real ones work together. That needs a whole medium, so it is tested in
Slopinux/slopinux. [slopdisk](https://github.com/Slopinux/slopdisk) and
[SPAM](https://github.com/Slopinux/spam) have their own tests with virtual disks.

# slopinstall tests

Shared rules, deadlines and quality gates: [TESTING.md](https://github.com/Slopinux/slopinux/blob/main/docs/TESTING.md).

- `make run-tests` boots `boot-test-slopinstall` (`tests/slopinstall/boot.sl`) in QEMU. The real script runs there
  100 times with replaced `slopdisk`, `mount`, `umount`, `spam` and `slopctl`, which only write down their calls. The
  cases: the good run with every call in its order, the boot entry and the loader after it; that it waits for Enter at the end,
  and that Enter pressed before a question is no answer to it;
  computers with several disks, without one and with too little memory; 21 wrong or missing answers, among them blanks, NUL bytes, a
  line without its end and a very long one; a question or a tool that fails, also after the right output; Ctrl-C
  right after the question; a medium without the complete list of the links; a failure of each of the 22 calls, before
  the last of which the disk may not start; fourteen kinds of missing or wrong links on the disk, and a boot partition that does
  not keep what was written; Ctrl-C, a hang-up and SIGTERM while a tool runs; output
  that nobody can read; and the archinstall-style menu (Abort, disk picker, channel toggle ordering and warnings,
  extra package validation/clear, online `repo enable` and `install --`, partial online failure recovery including
  halting lower-priority channels and deferring extra packages when `core` or `extra` fails, late-DHCP arrival after
  offline confirmation, development/custom medium protection when `/media/core.sha256` differs from `channels.toml`,
  and offline `core`-only fallback). After a failure no other tool may run except the one that switches off, and the script may
  not say that Slopinux is installed.
- `run-test-console` (`scripts/tests/console-test.py`, also in `make run-tests`) runs the script on `ttyS0`, and types
  there. Ctrl-C comes at six times while the script drops what was typed before its question, and once
  after the question. Then no other program may read the console beside the one that waits for the last Enter, no
  disk may be touched, and one Enter must end the run.
- `make check` has no host test: the script would call the tools of the build computer.

The replaced tools do not show that the real ones work together. That needs a whole medium, so it is tested in
Slopinux/slopinux. [slopdisk](https://github.com/Slopinux/slopdisk) and
[SPAM](https://github.com/Slopinux/spam) have their own tests with virtual disks.

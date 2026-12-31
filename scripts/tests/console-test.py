#!/usr/bin/env python3
"""Boot test of Ctrl-C on a real console (#10): slopinstall runs on ttyS0, and this program types.

boot.sl gives the script a pipe, where Ctrl-C is only a signal to one process. Here the console sends
it to all of them, as on a real installation medium. Each case is one run of the script with replaced tools,
all in one guest: Ctrl-C at some time after the script starts to drop what was typed before its question.
Then nothing else may read the console beside the `head` that waits for the last Enter, no disk may be
touched, and one Enter must end the run.

usage: console-test.py SLOPINSTALL; BUILD, KERNEL, QEMU_ACCEL and TIMEOUT as for run-qemu.sh
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
SDK = ROOT / "sdk"
WORK = Path(os.environ["BUILD"]).resolve() / "test/console"
PASS = "[console] all runs have ended"
DROPS, ASKS = b"all of one empty disk will be used.", b"Type INSTALL vda to confirm: "
LAST = b"Press Enter to switch the computer off: "
# What is waited for, and the seconds from then to Ctrl-C. `drop_input` takes a second.
CASES = [(DROPS, after) for after in (0, 0.02, 0.1, 0.32, 0.69, 0.95)] + [(ASKS, 0.3)]
TEST = f"""set -eu
cp /tools/unit.conf /etc/slop/services/available/console.conf
slopctl reload
slopctl start console
while [ ! -e /tmp/ended ]; do sleep 1; done
[ "$(cat /tmp/ended)" -eq {len(CASES)} ]
[ "$(cat /tmp/log)" = "$(cat /tools/wanted)" ]
"""
UNIT = """description = the installer on the console
exec = /bin/slopsh
arg = /tools/runs.sl
type = simple
restart = no
console = interactive
tty = ttyS0
"""
RUNS = f"""# slopsh-version: 1
trap : INT QUIT
mkdir /media /tmp/block /tmp/block/vda
echo c0re >/media/core.sha256
echo "/init /tree" >/media/links
echo "MemTotal: 400000 kB" >/tmp/meminfo
echo 4194304 >/tmp/block/vda/size
mount -o bind /tmp/meminfo /proc/meminfo
mount -o bind /tmp/block /sys/block
runs=0
while [ "$runs" -lt {len(CASES)} ]; do
    status=0
    PATH="/tools/bin:$PATH" /tools/slopinstall || status=$?
    runs=$((runs + 1))
    echo "[console] run $runs ended with $status"
done
echo "{PASS}"
echo "$runs" >/tmp/ended
"""
TOOL = """#!/bin/slopsh
# slopsh-version: 1
echo "${0##*/} $*" >>/tmp/log
"""
# Says who else could take the Enter.
HEAD = """#!/bin/slopsh
# slopsh-version: 1
for process in /proc/[0-9]*; do
    if [ "$(cat "$process/comm" 2>/dev/null)" = cat ] && [ "$(readlink "$process/fd/0")" = /dev/ttyS0 ]; then
        echo "[console] another reader: $process"
    fi
done
exec /bin/head "$@"
"""


def image(program):
    root = WORK / "root"
    (root / "tools/bin").mkdir(parents=True)
    shutil.copy(program, root / "tools/slopinstall")
    wanted = "spam repo add core /media/core --root-sha256 c0re\nslopctl poweroff\n" * len(CASES)
    files = {"test": TEST, "tools/unit.conf": UNIT, "tools/runs.sl": RUNS, "tools/wanted": wanted,
             "tools/bin/head": HEAD, **{f"tools/bin/{name}": TOOL for name in
                                        ("slopdisk", "mount", "umount", "spam", "slopctl")}}
    for name, content in files.items():
        (root / name).write_text(content)
    subprocess.run(["chmod", "-R", "755", root], check=True)
    subprocess.run([sys.executable, SDK / "mkcpio.py", root, WORK / "own.cpio"], check=True)
    result = WORK / "console.initramfs"
    result.write_bytes((SDK / "image/base.cpio").read_bytes() + (WORK / "own.cpio").read_bytes())
    return result


def console():
    logs = list((WORK / "logs").glob("*.log"))
    return logs[0].read_bytes() if logs else b""


def wait_for(process, text, count):
    """Until the console has the text `count` times. run-qemu.sh ends a guest that hangs."""
    while console().count(text) < count:
        if process.poll() is not None:
            raise SystemExit(f"console-test: FAIL: the guest ended before '{text.decode()}' came {count} times\n"
                             + console().decode(errors="replace"))
        time.sleep(0.005)


def main():
    shutil.rmtree(WORK, ignore_errors=True)
    WORK.mkdir(parents=True)
    process = subprocess.Popen([SDK / "run-qemu.sh", "test"], stdin=subprocess.PIPE, env={
        **os.environ, "BUILD": str(WORK), "INITRAMFS": str(image(sys.argv[1])), "LABEL": "run-test-console",
        "BANNER_PREFIX": "", "BANNER": "[result] boot-test: PASS", "BANNER_WHOLE": "1", "EXPECT": "poweroff",
        "UNEXPECTED_PATTERN": "[console] another reader"})

    def press(keys):
        process.stdin.write(keys)
        process.stdin.flush()

    for number, (text, after) in enumerate(CASES, 1):
        wait_for(process, text, sum(shown == text for shown, _ in CASES[:number]) if text == ASKS else number)
        time.sleep(after)
        press(b"\x03")
        wait_for(process, LAST, number)
        time.sleep(0.3)  # until `head` reads
        press(b"\r")
        wait_for(process, f"[console] run {number} ended with ".encode(), 1)
    wait_for(process, PASS.encode(), 1)
    if process.wait() != 0:
        print(console().decode(errors="replace"))
        return 1
    print(f"console-test: PASS ({len(CASES)} runs with Ctrl-C on the console)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

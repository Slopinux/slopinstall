# Boot test of slopinstall: the script runs in Slopinux with replaced tools, because this computer
# has no disk for it. Each tool only writes down how it was called, and fails when it is told to.
set -eu
tools=/tmp/tools log=/tmp/log fail=/tmp/fail damage=/tmp/damage out=/tmp/out
tree=/var/lib/spam/profiles/default/current/tree
store=/var/lib/spam/store/1/root
checks=0

problem() {
    echo "boot.sl: $1"
    cat "$out"
    cat "$log"
    exit 1
}

# What the good run must do, in this order.
cat >/tmp/wanted <<'END'
spam repo add core /media/core --root-sha256 c0re
slopdisk write /media/disk.img vda
mount -t ext4 /dev/vda2 /mnt
slopdisk grow /mnt
spam --sysroot /mnt repo add core /media/core --root-sha256 c0re
spam bootstrap /mnt slopbase --locked-from /media/base.lock.json
spam --sysroot /mnt repo remove core
umount /mnt
slopdisk flush vda
mount -t ext4 /dev/vda2 /mnt
spam --sysroot /mnt check
spam --sysroot /mnt list
umount /mnt
mount -t vfat /dev/vda1 /mnt
umount /mnt
slopdisk flush vda
mount -t vfat /dev/vda1 /mnt
umount /mnt
slopdisk flush vda
mount -t vfat -o ro /dev/vda1 /mnt
umount /mnt
slopctl poweroff
END

# The computer that the script sees. The disk and its identifier are a file.
computer() { # computer MEMORY DISK...
    printf 'MemTotal:       %s kB\nMemFree:  1 kB\n' "$1" >/tmp/meminfo
    shift
    rm -rf /tmp/block/*  # and not the directory, which is mounted
    for name in "$@" loop0 sr0; do
        mkdir -p "/tmp/block/$name"
        echo 4194304 >"/tmp/block/$name/size"
    done
}
mkdir /tmp/block
: >/tmp/meminfo
mount -o bind /tmp/meminfo /proc/meminfo
mount -o bind /tmp/block /sys/block
computer 400000 vda
printf '%440s\001\002\003\253' "" >/dev/vda
entry='some.thing="0 7" console=tty0 root=PARTUUID=51090151-02 rw init=/init'
booted='some.thing="0 7" console=tty0 root=PARTUUID=ab030201-02 rw init=/init'

mkdir "$tools" /media
echo c0re >/media/core.sha256
cat >/tmp/links <<END
/bin/ls slopbox
/bin/slopbox $tree/bin/slopbox
/etc/slop/services/enabled/getty.conf ../available/getty.conf
/init $tree/libexec/slopsetup
END
cat >"$tools/slopdisk" <<'END'
#!/bin/slopsh
# slopsh-version: 1
call="${0##*/} $*"
echo "$call" >>/tmp/log
# "3 mount ..." fails the third call.
if [ "$(cat /tmp/fail)" = "$(($(wc -l </tmp/log))) $call" ]; then
    echo "replaced tool: $call failed" >&2
    exit "$(cat /tmp/status)"
fi
case $call in
    # A signal can come while the disk is written.
    "slopdisk write "*) . /tmp/during ;;
    # After a write the disk may give back something else.
    "slopdisk flush vda") . /tmp/damage ;;
esac
END
chmod 755 "$tools/slopdisk"
for name in mount umount spam slopctl; do
    cp "$tools/slopdisk" "$tools/$name"
    chmod 755 "$tools/$name"
done

# A new system as `spam bootstrap` leaves it on the disk.
prepare() {
    if [ -e /mnt ]; then rm -r /mnt; fi
    mkdir -p /mnt/EFI/BOOT
    echo loader >/mnt/EFI/BOOT/BOOTX64.NEW
    printf 'Slopinux\n0\n%s\n' "$entry" >/mnt/slopboot.conf
    echo 7 >/tmp/status
    mkdir -p /mnt/bin /mnt/etc/slop/services/enabled "/mnt$tree/bin" "/mnt$tree/libexec"
    ln -s "$store/bin/slopbox" "/mnt$tree/bin/slopbox"
    ln -s "$store/libexec/slopsetup" "/mnt$tree/libexec/slopsetup"
    while read -r link target; do ln -s "$target" "/mnt$link"; done </tmp/links
    cp /tmp/links /media/links
    : >"$log"
    : >"$fail"
    : >"$damage"
    : >/tmp/during
}

# run STATUS TEXT: the script with the answer in /tmp/answer.
run() {
    status=0
    PATH="$tools:$PATH" slopinstall </tmp/answer >"$out" 2>&1 || status=$?
    [ "$status" -eq "$1" ] || problem "status $status, not $1; answer: '$(xxd -l 64 /tmp/answer)'; damage: '$(cat "$damage")'"
    grep -q -F "$2" "$out" || problem "no message: $2"
    [ "$(tail -n 1 "$log")" = "slopctl poweroff" ] || problem "it does not switch off"
    checks=$((checks + 1))
}
same_calls() { # the first $1 calls of the good run, and then only the end
    head -n "$1" /tmp/wanted >/tmp/expected
    [ "$1" -eq "$steps" ] || echo "slopctl poweroff" >>/tmp/expected
    [ "$(cat "$log")" = "$(cat /tmp/expected)" ] || problem "other calls than the first $1"
}
steps=$(($(wc -l </tmp/wanted)))

printf '5\nINSTALL vda\n' >/tmp/answer
prepare
run 0 "Slopinux is installed and verified."
same_calls "$steps"
if grep -q -F "Switch the computer off now." "$out"; then problem "it does not wait for slopinit"; fi
# The disk starts now, with its own identifier in the boot entry.
[ "$(cat /mnt/slopboot.conf)" = "Slopinux
0
$booted" ] || problem "the boot entry: $(cat /mnt/slopboot.conf)"
[ "$(ls /mnt/EFI/BOOT)" = BOOTX64.EFI ] || problem "the loader: $(ls /mnt/EFI/BOOT)"

# The computer stays on until somebody has read the last message. Enter counts only after the question: it is no
# answer when it was pressed before the first one, and it does not switch off when it was pressed during the installation.
shown() { # waits until the script has written TEXT
    tries=0
    while [ "$tries" -lt 20 ]; do
        if grep -q -F "$1" "$out"; then return 0; fi
        tries=$((tries + 1))
        sleep 1
    done
    echo "not shown: $1" >>/tmp/while
}
prepare
echo "sleep 3" >/tmp/during
: >/tmp/while
: >"$out"
{
    echo
    echo
    shown "Select [1-6]: "
    echo "5"
    shown "Type INSTALL vda to confirm: "
    echo "INSTALL vda"
    shown "Preparing the disk vda."
    echo
    echo
    shown "Press Enter to switch the computer off: "
    sleep 2
    { tail -n 1 "$log"; tail -n 1 "$out"; } >>/tmp/while
    echo
} | PATH="$tools:$PATH" slopinstall >"$out" 2>&1
[ "$(cat /tmp/while)" = "umount /mnt
Press Enter to switch the computer off: " ] || problem "while it should wait: $(cat /tmp/while)"
same_calls "$steps"
checks=$((checks + 1))

# Only the exact answer counts: these bytes and the end of the line. The formats are for printf. The
# last one is a line of 9000 bytes that starts with the right answer.
long=$(printf '%9000s' "")
for answer in '\n' 'INSTALL\n' 'install vda\n' 'INSTALL vdb\n' 'INSTALL vda1\n' 'INSTALL vda vda\n' 'INSTALL  vda\n' \
        'y\n' ' INSTALL vda\n' 'INSTALL vda \n' '\tINSTALL vda\n' 'INSTALL vda\t\n' 'INSTALL\tvda\n' 'INSTALL vda\r\n' \
        '\nINSTALL vda\n' 'INSTA\000LL vda\n' '\000INSTALL vda\n' 'INSTALL vda\000\n' 'INSTALL vda' '' "INSTALL vda$long\n"; do
    prepare
    # shellcheck disable=SC2059
    printf "5\n$answer" >/tmp/answer
    run 1 "Installation aborted. The disk was not changed."
    grep -q -F "Not confirmed." "$out" || problem "no word about the answer"
    same_calls 1
done
# broken NAME COMMAND: replaces a tool of /bin until `repair`.
broken() {
    printf '#!/bin/slopsh\n# slopsh-version: 1\n%s\n' "$2" >"$tools/$1"
    chmod 755 "$tools/$1"
}
repair() { rm "$tools/$1"; }
# The right answer does not count when the question or a tool for the answer fails, not even after the
# right output.
printf '5\nINSTALL vda\n' >/tmp/answer
for name in xxd head printf; do
    for command in "exit 1" "/bin/$name \"\$@\"; exit 1"; do
        prepare
        broken "$name" "$command"
        run 1 "Installation aborted. The disk was not changed."
        repair "$name"
        same_calls 1
    done
done

# Ctrl-C right after the question ends the process that asks. If the script itself asked, it would end with
# 130 here, and a real Ctrl-C could come before the answer is read and only count after the end of the line.
prepare
broken printf '/bin/printf "$@"; case "$*" in *"Type INSTALL"*) kill -INT "$(cut -d " " -f 4 "/proc/$$/stat")" ;; esac'
run 1 "Not confirmed."
repair printf
same_calls 1

# A medium without the complete list is refused before anything else.
for change in 'rm /media/links' ': >/media/links' 'grep -v -F "/init " /tmp/links >/media/links'; do
    prepare
    eval "$change"
    run 1 "Installation aborted. The disk was not changed."
    same_calls 1
done

# After a failed step comes no other one, and nobody is told that Slopinux is installed.
printf '5\nINSTALL vda\n' >/tmp/answer
number=0
while read -r call <&3; do
    number=$((number + 1))
    [ "$number" -lt "$steps" ] || break
    prepare
    echo "$number $call" >"$fail"
    case $number in
        1) run 1 "Installation aborted. The disk was not changed."
           grep -q -F "Is the date right?" "$out" || problem "no word about the date" ;;
        *) run 7 "Installation aborted. The disk may have been changed." ;;
    esac
    if grep -q -F "is installed" "$out"; then problem "success after a failure"; fi
    [ -e /mnt/EFI/BOOT/BOOTX64.NEW ] || [ "$number" -ge 18 ] || problem "an unfinished disk can start"
    same_calls "$number"
done 3</tmp/wanted
prepare
echo "$steps slopctl poweroff" >"$fail"
broken sleep 'echo "$*" >/tmp/slept'
run 0 "Switch the computer off now."
repair sleep
[ "$(cat /tmp/slept)" = 10 ] || problem "it does not wait for slopinit"
# slopdisk says with its status whether it has written anything: 1 for a disk that is not empty.
prepare
echo "2 slopdisk write /media/disk.img vda" >"$fail"
echo 1 >/tmp/status
run 1 "Installation aborted. The disk was not changed."
same_calls 2

# Other computers. With several disks the answer names one of them, and only one that is in the list.
several() { # several STATUS ANSWER
    prepare
    printf '5\n%s\n' "$2" >/tmp/answer
    run "$1" "Type INSTALL and the name of the disk to confirm: "
}
computer 400000 mmcblk0 mmcblk0boot0 nvme0n1 sda
mkdir /tmp/block/sda/device
echo "QEMU HARDDISK   " >/tmp/block/sda/device/model
echo 0 >/tmp/block/mmcblk0/size
printf '%440s\001\002\003\253' "" >/dev/nvme0n1
for answer in "INSTALL" "INSTALL vda" "INSTALL mmcblk0" "INSTALL loop0" "INSTALL mmcblk0boot0" "INSTALL sd" "INSTALL sda nvme0n1"; do
    several 1 "$answer"
    grep -q -F "Not confirmed." "$out" || problem "no word about the answer $answer"
    same_calls 1
done
[ "$(grep -F " MiB" "$out")" = "nvme0n1 2048 MiB 
sda 2048 MiB QEMU HARDDISK" ] || problem "the list of the disks"
several 0 "INSTALL nvme0n1"
[ "$(grep -F nvme "$log")" = "slopdisk write /media/disk.img nvme0n1
mount -t ext4 /dev/nvme0n1p2 /mnt
slopdisk flush nvme0n1
mount -t ext4 /dev/nvme0n1p2 /mnt
mount -t vfat /dev/nvme0n1p1 /mnt
slopdisk flush nvme0n1
mount -t vfat /dev/nvme0n1p1 /mnt
slopdisk flush nvme0n1
mount -t vfat -o ro /dev/nvme0n1p1 /mnt" ] || problem "the names of the partitions"
computer 400000
prepare
run 1 "This computer has no disk that Slopinux knows."
same_calls 1
computer 280072 vda
prepare
run 1 "This computer has too little memory: 273 MiB for programs. The installer needs 384 MiB."
same_calls 0
computer 400000 vda
printf '5\nINSTALL vda\n' >/tmp/answer

# What is read back from the disk is wrong.
damaged() { # damaged COMMAND TEXT [STATUS]
    prepare
    echo "$1" >"$damage"
    run "${3:-1}" "$2"
    grep -q -F "Installation aborted. The disk may have been changed." "$out" ||
        problem "no word about the disk"
    if grep -q -F "is installed" "$out"; then problem "success after a failure"; fi
}
init="/init is not the link to $tree/libexec/slopsetup"
damaged 'rm /mnt/init' "$init"
damaged 'rm /mnt/init; : >/mnt/init' "$init"
damaged 'rm /mnt/init; mkdir /mnt/init' "$init"
damaged 'rm /mnt/init; ln -s nowhere /mnt/init' "$init"
damaged "rm /mnt/init; ln -s $tree/bin/slopbox /mnt/init" "$init"
damaged "rm /mnt/init; ln -s .$tree/libexec/slopsetup /mnt/init" "$init"
line_end='
'
damaged "rm /mnt/init; ln -s '$tree/libexec/slopsetup$line_end' /mnt/init" "$init"
damaged "rm /mnt/bin/ls; ln -s 'slopbox$line_end' /mnt/bin/ls" "/bin/ls is not the link to slopbox"
broken readlink '/bin/readlink "$@"; exit 7'
damaged ':' "/bin/ls is not the link to slopbox"
repair readlink
damaged "rm /mnt$tree/libexec/slopsetup" "/init leads to nothing: $tree/libexec/slopsetup"
damaged 'rm /mnt/bin/slopbox' "/bin/slopbox is not the link to $tree/bin/slopbox"
damaged "rm /mnt$tree/bin/slopbox" "/bin/slopbox leads to nothing: $tree/bin/slopbox"
damaged 'rm /mnt/bin/ls' "/bin/ls is not the link to slopbox"
damaged 'rm /mnt/bin/ls; ln -s nowhere /mnt/bin/ls' "/bin/ls is not the link to slopbox"
damaged 'rm -r /mnt/etc' "/etc/slop/services/enabled/getty.conf is not the link to ../available/getty.conf"
# The boot partition: another boot entry than this one knows, and what the disk does not keep.
at() { echo "if [ \"\$(wc -l </tmp/log)\" -eq $1 ]; then $2; fi"; } # only in this call
damaged "$(at 9 'echo "root=/dev/vda2 rw" >/mnt/slopboot.conf')" "The boot entry of this medium does not name its disk: "
damaged "$(at 16 'echo old >/mnt/slopboot.conf')" "The disk does not have the boot entry that was written to it."
[ -e /mnt/EFI/BOOT/BOOTX64.NEW ] || problem "a disk without its boot entry can start"
damaged "$(at 19 'rm /mnt/EFI/BOOT/BOOTX64.EFI')" "The disk does not have its loader."
# The same while slopdisk writes the disk. It is written then, whatever status comes after it.
for signal in INT HUP TERM; do
    prepare
    echo "kill -$signal \"\$(cut -d ' ' -f 4 /proc/\$\$/stat)\"" >/tmp/during
    run 130 "Installation aborted. The disk may have been changed."
    same_calls 2
done
# Ctrl-C while a tool runs, a console that hangs up, and slopinit that stops the service. The fourth
# field is the parent of the tool, the installer.
for signal in INT HUP TERM; do
    damaged "[ \"\$(wc -l </tmp/log)\" -eq 9 ] && kill -$signal \"\$(cut -d ' ' -f 4 /proc/\$\$/stat)\"" "Installation aborted." 130
done
# Nobody can read what it says: it does not ask, but it still switches off.
prepare
status=0
PATH="$tools:$PATH" slopinstall </tmp/answer >/dev/full 2>&1 || status=$?
[ "$status" -ne 0 ] || problem "status 0 without a console"
same_calls 1
checks=$((checks + 1))

# Archinstall-style menu: Abort, disk choice, repository channel toggles, extra packages,
# online install, partial online failure warning, and offline core-only fallback.
mkdir -p /etc/spam
cat >/etc/spam/channels.toml <<'END'
order = ["core", "extra", "community", "dev"]

[core]
url = "https://spam.piwo.ovh/core"
root_sha256 = "c0re"
ca = "/etc/slop/gts-root-r4.pem"
description = "Core base packages"

[extra]
url = "https://spam.piwo.ovh/extra"
root_sha256 = "2890c3ee4bcd0830d4154e4917bc784cab94d57a01de76273f655edf9c2d219d"
ca = "/etc/slop/gts-root-r4.pem"
description = "Extra official packages"

[community]
url = "https://spam.piwo.ovh/community"
root_sha256 = "7470f71df7eb0fa8087266b264f072c21a36e15904c88ff8c143aeb2b231ab92"
ca = "/etc/slop/gts-root-r4.pem"
description = "Community packages"
warning = "community packages receive less review"

[dev]
url = "https://spam.piwo.ovh/dev"
root_sha256 = "c0254defa77f37ade7dad314b0b9c920fba4cd34678e47c3a66a501711fb5fc1"
ca = "/etc/slop/gts-root-r4.pem"
description = "Development channel"
warning = "dev is unstable"
END

# 1. Menu option 6 (Abort) exits cleanly without touching the disk.
prepare
printf '6\n' >/tmp/answer
run 1 "Installation aborted. The disk was not changed."
same_calls 1

# 2. Online mode: toggle dev then extra (keeps catalog order extra then dev, prints dev warning),
#    add packages including an invalid flag/path (rejected), install core + extra + dev + sled + slopcc.
echo "nameserver 10.0.2.3" >/etc/resolv.conf
prepare
printf '2\ndev\nextra\n\n3\nsled --bad /evil.slpkg slopcc\n5\nINSTALL vda\n' >/tmp/answer
run 0 "Slopinux is installed and verified."
grep -q -F "Warning (dev): dev is unstable" "$out" || problem "no dev channel warning"
grep -q -F "Ignored invalid package name: --bad" "$out" || problem "flag injection not rejected"
grep -q -F "Ignored invalid package name: /evil.slpkg" "$out" || problem "path not rejected"
grep -q -F "spam --sysroot /mnt repo enable core" "$log" || problem "core not enabled online"
grep -q -F "spam --sysroot /mnt repo enable extra" "$log" || problem "extra not enabled"
grep -q -F "spam --sysroot /mnt repo enable dev" "$log" || problem "dev not enabled"
grep -q -F "spam --sysroot /mnt install -- sled" "$log" || problem "sled not installed"
grep -q -F "spam --sysroot /mnt install -- slopcc" "$log" || problem "slopcc not installed"
[ -f /mnt/var/lib/slop/core-added ] || problem "core-added marker missing"
# Fixed catalog order: extra enabled before dev even though dev was toggled first.
extra_line=$(grep -n -F "repo enable extra" "$log" | cut -d: -f1)
dev_line=$(grep -n -F "repo enable dev" "$log" | cut -d: -f1)
[ "$extra_line" -lt "$dev_line" ] || problem "extra ($extra_line) not before dev ($dev_line)"

# 3. Online partial failure (e.g. mistyped extra package): warns clearly and still finishes a bootable disk.
prepare
echo "10 spam --sysroot /mnt install -- nosuchpkg" >"$fail"
printf '2\nextra\n\n3\nnosuchpkg\n5\nINSTALL vda\n' >/tmp/answer
run 0 "Slopinux is installed and verified."
grep -q -F "Warning: these extra packages could not be installed during installation: nosuchpkg" "$out" ||
    problem "missing partial-failure warning"
[ "$(ls /mnt/EFI/BOOT)" = BOOTX64.EFI ] || problem "disk not made bootable after extra package failure"

# 4. Offline fallback: user selects extra + sled while offline -> skips online steps and completes core-only install.
rm -f /etc/resolv.conf
prepare
printf '2\nextra\n\n3\nsled\n5\nINSTALL vda\n' >/tmp/answer
run 0 "Slopinux is installed and verified."
grep -q -F "Network is offline; skipping optional repositories and extra packages." "$out" ||
    problem "missing offline fallback notice"
same_calls "$steps"

# 5. Late DHCP: offline at summary/confirmation, /etc/resolv.conf appears during slopdisk write.
#    Must honor the offline decision frozen at confirmation: base-only calls, no core-added, bootable.
rm -f /etc/resolv.conf
prepare
echo 'echo "nameserver 10.0.2.3" >/etc/resolv.conf' >/tmp/during
printf '2\nextra\ndev\n\n3\nsled\n5\nINSTALL vda\n' >/tmp/answer
run 0 "Slopinux is installed and verified."
grep -q -F "Network was offline at confirmation; skipping optional repositories and extra packages." "$out" ||
    problem "missing late-DHCP offline notice"
same_calls "$steps"
if [ -e /mnt/var/lib/slop/core-added ]; then problem "core-added written despite offline confirmation"; fi
[ "$(ls /mnt/EFI/BOOT)" = BOOTX64.EFI ] || problem "disk not bootable after late-DHCP offline run"

# 6. Online failure of `core`: must stop before enabling lower-priority channels (`extra`, `dev`),
#    defer extra packages (`sled`), skip core-added, report clearly, and still finish bootable disk.
echo "nameserver 10.0.2.3" >/etc/resolv.conf
prepare
echo "8 spam --sysroot /mnt repo enable core" >"$fail"
printf '2\nextra\ndev\n\n3\nsled\n5\nINSTALL vda\n' >/tmp/answer
run 0 "Slopinux is installed and verified."
if grep -q -F "repo enable extra" "$log"; then problem "enabled extra after core failed"; fi
if grep -q -F "repo enable dev" "$log"; then problem "enabled dev after core failed"; fi
if grep -q -F "install -- sled" "$log"; then problem "installed sled after core failed"; fi
if [ -e /mnt/var/lib/slop/core-added ]; then problem "core-added written despite core enable failure"; fi
grep -q -F "could not be enabled during installation: core" "$out" || problem "missing failed core warning"
grep -q -F "deferred after an earlier repository failed: extra dev" "$out" || problem "missing deferred repos warning"
grep -q -F "deferred because a repository could not be enabled: sled" "$out" || problem "missing deferred pkg warning"
[ "$(ls /mnt/EFI/BOOT)" = BOOTX64.EFI ] || problem "disk not bootable after core failure"

# 7. Online failure of `extra`: `core` succeeds, but `dev` and `sled` MUST be deferred so `sled`
#    is never resolved from lower-priority `dev`.
prepare
echo "9 spam --sysroot /mnt repo enable extra" >"$fail"
printf '2\nextra\ndev\n\n3\nsled\n5\nINSTALL vda\n' >/tmp/answer
run 0 "Slopinux is installed and verified."
grep -q -F "spam --sysroot /mnt repo enable core" "$log" || problem "core not enabled before extra"
[ -f /mnt/var/lib/slop/core-added ] || problem "core-added missing after core succeeded"
if grep -q -F "repo enable dev" "$log"; then problem "enabled dev after extra failed"; fi
if grep -q -F "install -- sled" "$log"; then problem "installed sled after extra failed"; fi
grep -q -F "could not be enabled during installation: extra" "$out" || problem "missing failed extra warning"
grep -q -F "deferred after an earlier repository failed: dev" "$out" || problem "missing deferred dev warning"
grep -q -F "deferred because a repository could not be enabled: sled" "$out" || problem "missing deferred sled warning"
[ "$(ls /mnt/EFI/BOOT)" = BOOTX64.EFI ] || problem "disk not bootable after extra failure"

# 8. Development / custom medium (D-291): medium core.sha256 differs from channels.toml [core].
#    Must NOT enable official online channels or write core-added even when online.
cat >/etc/spam/channels.toml <<'END'
order = ["core", "extra", "community", "dev"]

[core]
url = "https://spam.piwo.ovh/core"
root_sha256 = "648d15558cb0952f1e836af87016b7a8ec06dd34172dea227b67190c5866804f"
ca = "/etc/slop/gts-root-r4.pem"
description = "Core base packages"

[extra]
url = "https://spam.piwo.ovh/extra"
root_sha256 = "2890c3ee4bcd0830d4154e4917bc784cab94d57a01de76273f655edf9c2d219d"
ca = "/etc/slop/gts-root-r4.pem"
description = "Extra official packages"
END
prepare
printf '2\n3\nsled\n5\nINSTALL vda\n' >/tmp/answer
run 0 "Slopinux is installed and verified."
grep -q -F "differs from /etc/spam/channels.toml" "$out" || problem "missing custom-medium notice"
same_calls "$steps"
if [ -e /mnt/var/lib/slop/core-added ]; then problem "core-added written on custom medium"; fi
[ "$(ls /mnt/EFI/BOOT)" = BOOTX64.EFI ] || problem "disk not bootable on custom medium"
rm -f /etc/resolv.conf

# 9. Menu disk picker with multiple disks + clear packages + untoggle repo.
cat >/etc/spam/channels.toml <<'END'
order = ["core", "extra"]

[core]
url = "https://spam.piwo.ovh/core"
root_sha256 = "c0re"
ca = "/etc/slop/gts-root-r4.pem"
description = "Core base packages"

[extra]
url = "https://spam.piwo.ovh/extra"
root_sha256 = "2890c3ee4bcd0830d4154e4917bc784cab94d57a01de76273f655edf9c2d219d"
ca = "/etc/slop/gts-root-r4.pem"
description = "Extra official packages"
END
computer 400000 nvme0n1 sda
printf '%440s\001\002\003\253' "" >/dev/nvme0n1
prepare
printf '1\n1\n2\n1\n1\n\n3\nsled\n3\nclear\n5\nINSTALL nvme0n1\n' >/tmp/answer
run 0 "Slopinux is installed and verified."
grep -q -F "slopdisk write /media/disk.img nvme0n1" "$log" || problem "disk picker did not select nvme0n1"
rm -f /etc/spam/channels.toml

[ "$checks" -eq 100 ] || problem "$checks runs, not 100"
echo "slopinstall: $checks runs"

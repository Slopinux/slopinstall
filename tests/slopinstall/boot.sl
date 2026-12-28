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
slopdisk check /media/disk.img vda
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
slopctl poweroff
END

mkdir "$tools" /media
echo c0re >/media/core.sha256
cat >"$tools/slopdisk" <<'END'
#!/bin/slopsh
# slopsh-version: 1
call="${0##*/} $*"
echo "$call" >>/tmp/log
# "3 mount ..." fails the third call.
if [ "$(cat /tmp/fail)" = "$(($(wc -l </tmp/log))) $call" ]; then
    echo "replaced tool: $call failed" >&2
    exit 7
fi
# After the last write the disk may give back something else.
if [ "$call" = "slopdisk flush vda" ]; then
    . /tmp/damage
fi
END
chmod 755 "$tools/slopdisk"
for name in mount umount spam slopctl; do
    cp "$tools/slopdisk" "$tools/$name"
    chmod 755 "$tools/$name"
done

# A new system as `spam bootstrap` leaves it on the disk.
prepare() {
    if [ -e /mnt ]; then rm -r /mnt; fi
    mkdir /mnt /mnt/bin
    mkdir -p "/mnt$store/libexec" "/mnt$tree/libexec" "/mnt$tree/bin"
    # 57 * 40 lines of 77 bytes fill whole lines of base64: more bytes then give more lines.
    base64 /bin/slopbox | head -n 2280 >"/mnt$store/libexec/passwd"
    ln -s "$store/libexec/passwd" "/mnt$tree/libexec/passwd"
    ln -s "$store/bin/slopinit" "/mnt$tree/bin/slopinit"
    ln -s "$tree/bin/slopinit" /mnt/init
    ln -s slopbox /mnt/bin/ls
    : >"$log"
    : >"$fail"
    : >"$damage"
}

# run STATUS TEXT: the script with the answer in /tmp/answer.
run() {
    status=0
    PATH="$tools:$PATH" slopinstall </tmp/answer >"$out" 2>&1 || status=$?
    [ "$status" -eq "$1" ] || problem "status $status, not $1; answer: '$(cat /tmp/answer)'; damage: '$(cat "$damage")'"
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

echo " INSTALL vda " >/tmp/answer
prepare
run 0 "Slopinux is installed and verified."
same_calls "$steps"
stat /mnt/bin/passwd | grep -q -F "(4755)" || problem "passwd is not set-user-ID"
[ "$(tail -n 5 /mnt/bin/passwd)" = "$(tail -n 5 "/mnt$store/libexec/passwd")" ] ||
    problem "passwd is not the one of the package"

# Only the exact answer counts, apart from blanks around it, which `read` drops.
for answer in "" "INSTALL" "install vda" "INSTALL vdb" "INSTALL vda1" "INSTALL vda vda" "INSTALL  vda" "y"; do
    prepare
    echo "$answer" >/tmp/answer
    run 1 "Installation aborted. The disk was not changed."
    same_calls 1
done
prepare
: >/tmp/answer
run 1 "Installation aborted. The disk was not changed."
same_calls 1

# After a failed step comes no other one, and nobody is told that Slopinux is installed.
echo "INSTALL vda" >/tmp/answer
number=0
while read -r call <&3; do
    number=$((number + 1))
    [ "$number" -lt "$steps" ] || break
    prepare
    echo "$number $call" >"$fail"
    if [ "$number" -eq 1 ]; then
        text="The disk was not changed."
    else
        text="The disk may have been changed."
    fi
    run 7 "Installation aborted. $text"
    if grep -q -F "is installed" "$out"; then problem "success after a failure"; fi
    same_calls "$number"
done 3</tmp/wanted
prepare
echo "$steps slopctl poweroff" >"$fail"
run 0 "Switch the computer off now."

# What is read back from the disk is wrong.
damaged() { # damaged COMMAND TEXT [STATUS]
    prepare
    echo "$1" >"$damage"
    run "${3:-1}" "$2"
    grep -q -F "Installation aborted. The disk may have been changed." "$out" ||
        problem "no word about the disk"
    if grep -q -F "is installed" "$out"; then problem "success after a failure"; fi
}
damaged 'echo more >>/mnt/bin/passwd' "The copy of passwd is not the same"
damaged "echo more >>/mnt$store/libexec/passwd" "The copy of passwd is not the same"
damaged ': >/mnt/bin/passwd' "The copy of passwd is not the same"
damaged "rm /mnt$tree/bin/slopinit" "/mnt/init leads to nothing: $tree/bin/slopinit"
damaged 'ln -s /nowhere /mnt/bin/spam' "/mnt/bin/spam leads to nothing: /nowhere"
# Ctrl-C while a tool runs. The fourth field is the parent of the tool, the installer.
damaged 'kill -INT "$(cut -d " " -f 4 "/proc/$$/stat")"' "Installation aborted." 130

[ "$checks" -eq 30 ] || problem "$checks runs, not 30"
echo "slopinstall: $checks runs"

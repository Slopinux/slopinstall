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
    mkdir -p /mnt/bin /mnt/etc/slop/services/enabled "/mnt$tree/bin" "/mnt$tree/libexec"
    ln -s "$store/bin/slopbox" "/mnt$tree/bin/slopbox"
    ln -s "$store/libexec/slopsetup" "/mnt$tree/libexec/slopsetup"
    while read -r link target; do ln -s "$target" "/mnt$link"; done </tmp/links
    cp /tmp/links /media/links
    : >"$log"
    : >"$fail"
    : >"$damage"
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

echo "INSTALL vda" >/tmp/answer
prepare
run 0 "Slopinux is installed and verified."
same_calls "$steps"

# Only the exact answer counts: these bytes and the end of the line. The formats are for printf. The
# last one is a line of 9000 bytes that starts with the right answer.
long=$(printf '%9000s' "")
for answer in '\n' 'INSTALL\n' 'install vda\n' 'INSTALL vdb\n' 'INSTALL vda1\n' 'INSTALL vda vda\n' 'INSTALL  vda\n' \
        'y\n' ' INSTALL vda\n' 'INSTALL vda \n' '\tINSTALL vda\n' 'INSTALL vda\t\n' 'INSTALL\tvda\n' 'INSTALL vda\r\n' \
        '\nINSTALL vda\n' 'INSTA\000LL vda\n' '\000INSTALL vda\n' 'INSTALL vda\000\n' 'INSTALL vda' '' "INSTALL vda$long\n"; do
    prepare
    # shellcheck disable=SC2059
    printf "$answer" >/tmp/answer
    run 1 "Installation aborted. The disk was not changed."
    grep -q -F "Not confirmed." "$out" || problem "no word about the answer"
    same_calls 2
done
# broken NAME COMMAND: replaces a tool of /bin until `repair`.
broken() {
    printf '#!/bin/slopsh\n# slopsh-version: 1\n%s\n' "$2" >"$tools/$1"
    chmod 755 "$tools/$1"
}
repair() { rm "$tools/$1"; }
# The right answer does not count when the question or a tool for the answer fails, not even after the
# right output.
echo "INSTALL vda" >/tmp/answer
for name in xxd head printf; do
    for command in "exit 1" "/bin/$name \"\$@\"; exit 1"; do
        prepare
        broken "$name" "$command"
        run 1 "Installation aborted. The disk was not changed."
        repair "$name"
        same_calls 2
    done
done

# Ctrl-C right after the question ends the process that asks. If the script itself asked, it would end with
# 130 here, and a real Ctrl-C could come before the answer is read and only count after the end of the line.
prepare
broken printf '/bin/printf "$@"; kill -INT "$(cut -d " " -f 4 "/proc/$$/stat")"'
run 1 "Not confirmed."
repair printf
same_calls 2

# A medium without the complete list is refused before anything else.
for change in 'rm /media/links' ': >/media/links' 'grep -v -F "/init " /tmp/links >/media/links'; do
    prepare
    eval "$change"
    run 1 "Installation aborted. The disk was not changed."
    same_calls 1
done

# After a failed step comes no other one, and nobody is told that Slopinux is installed.
echo "INSTALL vda" >/tmp/answer
number=0
while read -r call <&3; do
    number=$((number + 1))
    [ "$number" -lt "$steps" ] || break
    prepare
    echo "$number $call" >"$fail"
    case $number in
        1) run 1 "Installation aborted. The disk was not changed."
           grep -q -F "Is the date right?" "$out" || problem "no word about the date" ;;
        2) run 7 "Installation aborted. The disk was not changed." ;;
        *) run 7 "Installation aborted. The disk may have been changed." ;;
    esac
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
# Ctrl-C while a tool runs, a console that hangs up, and slopinit that stops the service. The fourth
# field is the parent of the tool, the installer.
for signal in INT HUP TERM; do
    damaged "kill -$signal \"\$(cut -d ' ' -f 4 /proc/\$\$/stat)\"" "Installation aborted." 130
done
# Nobody can read what it says: it does not ask, but it still switches off.
prepare
status=0
PATH="$tools:$PATH" slopinstall </tmp/answer >/dev/full 2>&1 || status=$?
[ "$status" -ne 0 ] || problem "status 0 without a console"
same_calls 2
checks=$((checks + 1))

[ "$checks" -eq 66 ] || problem "$checks runs, not 66"
echo "slopinstall: $checks runs"

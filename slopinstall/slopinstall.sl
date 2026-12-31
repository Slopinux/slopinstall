#!/bin/slopsh
# slopsh-version: 1
# The installer of a Slopinux medium: fills an empty disk with the packages on the medium
# (docs/slopinstall/README.md). slopinit starts it on the medium's console. Nothing is written
# before the exact answer, and nothing on the new disk is run.
set -eu -o pipefail

media=/media
new=/mnt
result="The disk was not changed."
person=yes  # who reads the last message
line_end='
'

# Ctrl-C and the other signals end the script, but not while `cat` reads the console for drop_input.
dropping= stopped=
stop() {
    stopped=yes
    if [ -z "$dropping" ]; then exit 130; fi
}

# What was typed before a question is no answer to it, for example Enter while the packages are installed. `cat`
# takes it for a second. A file is an answer that somebody has prepared.
# A `cat` that stays would take the answer too, and Ctrl-C does not end it: a background command ignores
# that. So a signal only shortens the second, and counts when `cat` is gone.
drop_input() {
    if [ -f /proc/self/fd/0 ]; then return 0; fi
    dropping=yes
    exec 3<&0
    cat <&3 >/dev/null 2>&1 &
    exec 3<&-
    if [ -z "$stopped" ]; then sleep 1 || true; fi
    kill "$!" 2>/dev/null || true  # it has ended if there is no more input at all
    # A signal can end `wait` before `cat` has ended.
    while kill -0 "$!" 2>/dev/null; do wait "$!" || true; done
    dropping=
    if [ -n "$stopped" ]; then exit 130; fi
}

# However the script ends, it says how and switches off.
finish() {
    status=$?
    trap - EXIT
    trap '' INT QUIT  # only Enter counts now
    set +e  # without a console nothing can be written, but the computer is still switched off
    stopped=
    if [ "$status" -ne 0 ]; then
        echo "Installation aborted. $result"
    else
        echo "Slopinux is installed and verified. Remove the medium and boot the disk."
    fi
    if [ -n "$person" ]; then
        drop_input
        if printf 'Press Enter to switch the computer off: '; then head -n 1 >/dev/null; fi
    fi
    # slopinit ends slopctl too, so its status can only be wrong if the computer is still on after a while.
    slopctl poweroff || { sleep 10; echo "Switch the computer off now."; }
    exit "$status"
}
trap finish EXIT
trap stop INT QUIT
trap 'person=; stop' HUP TERM  # nobody is there any more, or slopinit already stops everything

# The packages are in memory too. With less, SPAM would only say that there is no space.
read -r _ memory _ </proc/meminfo
if [ "$memory" -lt 330000 ]; then
    echo "This computer has too little memory: $((memory / 1024)) MiB for programs. The installer needs 384 MiB."
    exit 1
fi

# The normal output of spam is for programs, so it is dropped below. Its errors are shown.
# The metadata on the medium is valid for a month only. The installer's own system tries it first,
# before the disk is written.
key=$(cat "$media/core.sha256")
if ! spam repo add core "$media/core" --root-sha256 "$key" >/dev/null; then
    echo "The packages on this medium cannot be used. Is the date right? $(date)"
    exit 1
fi
# Every link of the template, as "/init /var/lib/spam/...". The last check compares the disk with it.
links=$(cat "$media/links")
case $links in
    *"/init /"*) ;;
    *)
        echo "This medium does not say which links its disk has."
        exit 1
        ;;
esac

# The whole disks of this computer, for example "sda 122104 MiB QEMU HARDDISK".
disks() {
    for path in /sys/block/*; do
        name=${path##*/} model=
        case $name in
            loop* | ram* | zram* | sr* | fd* | nbd* | dm* | md* | mmcblk*boot* | mmcblk*rpmb) continue ;;
        esac
        read -r sectors <"$path/size"
        [ "$sectors" -gt 0 ] || continue  # a card reader without a card
        if [ -r "$path/device/model" ]; then read -r model <"$path/device/model"; fi
        echo "$name $((sectors / 2048)) MiB $model"
    done
}
disks=$(disks)
if [ -z "$disks" ]; then
    echo "This computer has no disk that Slopinux knows."
    exit 1
fi
echo "The disks of this computer:"
echo "$disks"
echo "Slopinux installer: all of one empty disk will be used."
case $disks in
    *"$line_end"*) wanted="and the name of the disk" ;;
    *) wanted=${disks%% *} ;;
esac
drop_input
# `read` drops blanks around the answer and NUL bytes, and after Ctrl-C it waits for the end of the line.
# So this compares the bytes, with the end of the line. 64 are enough to see that a line is longer.
# The question comes from the process that Ctrl-C ends. If the script itself asked, a Ctrl-C before `head`
# has started would only count after the end of the line, as it still does just before the question. A
# question that could not be shown counts as no answer.
answer=$({
    printf 'Type INSTALL %s to confirm: ' "$wanted" >&2 &&
    head -n 1
} | xxd -p -l 64) || answer=none
disk=
while read -r name _; do
    wanted=$(echo "INSTALL $name" | xxd -p)
    if [ "$answer" = "$wanted" ]; then disk=$name; fi
done <<END
$disks
END
if [ -z "$disk" ]; then
    echo "Not confirmed."
    exit 1
fi

echo "Preparing the disk $disk."
unchanged=$result
# From here on, also if a signal ends this while slopdisk writes.
result="The disk may have been changed. It must be empty again before the next try."
# It checks first that the disk is empty, and its status is 1 if it has not written anything.
slopdisk write "$media/disk.img" "$disk" || {
    status=$?
    [ "$status" -ne 1 ] || result=$unchanged
    exit "$status"
}
case $disk in
    *[0-9]) part=/dev/${disk}p ;;  # nvme0n1p1
    *) part=/dev/$disk ;;
esac
mount -t ext4 "${part}2" "$new"
slopdisk grow "$new"

echo "Installing the packages."
spam --sysroot "$new" repo add core "$media/core" --root-sha256 "$key" >/dev/null
spam bootstrap "$new" slopbase --locked-from "$media/base.lock.json" >/dev/null
# The repository on the medium will not be there. What the system trusts stays, so the online
# one can only be a newer state of it.
spam --sysroot "$new" repo remove core >/dev/null

echo "Verifying the disk."
# Read everything back from the disk itself.
umount "$new"
slopdisk flush "$disk"
mount -t ext4 "${part}2" "$new"
spam --sysroot "$new" check
spam --sysroot "$new" list
# SPAM knows only its own files, so the links of the template are checked here. A target is from the
# root of the new system: it is read and not followed. Those in the profile have to be there.
while read -r link target; do
    # $(...) drops all line ends at the end, but one can belong to the target. The point keeps them.
    found=$(readlink "$new$link" && printf .) || found=
    if [ "$found" != "$target$line_end." ]; then
        echo "$link is not the link to $target."
        exit 1
    fi
    case $target in
        /*)
            if ! [ -L "$new$target" ]; then
                echo "$link leads to nothing: $target"
                exit 1
            fi
            ;;
    esac
done <<END
$links
END
umount "$new"

echo "Making the disk startable."
# The template has its loader under another name. So a disk that is not finished does not start, and the computer
# goes on to the medium. The kernel finds the disk by the identifier that `slopdisk write` has given to it.
bytes=$(xxd -p -c 1 -s 440 -l 4 "/dev/$disk")
{ read -r a; read -r b; read -r c; read -r d; } <<END
$bytes
END
mount -t vfat "${part}1" "$new"
options=
{ read -r title && read -r mode && read -r options; } <"$new/slopboot.conf" || true  # the next lines see it
case $options in
    *" root=PARTUUID="????????"-02 "*) ;;
    *)
        echo "The boot entry of this medium does not name its disk: $options"
        exit 1
        ;;
esac
options="${options%%PARTUUID=*}PARTUUID=$d$c$b$a-02 ${options#*PARTUUID=* }"
entry="$title$line_end$mode$line_end$options"
echo "$entry" >"$new/slopboot.conf"
umount "$new"
slopdisk flush "$disk"
mount -t vfat "${part}1" "$new"
if [ "$(cat "$new/slopboot.conf")" != "$entry" ]; then
    echo "The disk does not have the boot entry that was written to it."
    exit 1
fi
mv "$new/EFI/BOOT/BOOTX64.NEW" "$new/EFI/BOOT/BOOTX64.EFI"
umount "$new"
slopdisk flush "$disk"
mount -t vfat -o ro "${part}1" "$new"
if ! [ -s "$new/EFI/BOOT/BOOTX64.EFI" ]; then
    echo "The disk does not have its loader."
    exit 1
fi
umount "$new"

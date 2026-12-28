#!/bin/slopsh
# slopsh-version: 1
# The installer of a Slopinux medium: fills an empty disk with the packages on the medium
# (docs/slopinstall/README.md). slopinit starts it on the medium's console. Nothing is written
# before the exact answer, and nothing on the new disk is run.
set -eu -o pipefail

disk=vda
media=/media
new=/mnt
result="The disk was not changed."
line_end='
'

# However the script ends, it says how and switches off.
finish() {
    status=$?
    trap - EXIT
    set +e  # without a console nothing can be written, but the computer is still switched off
    if [ "$status" -ne 0 ]; then
        echo "Installation aborted. $result"
    else
        echo "Slopinux is installed and verified. Remove the medium and boot the disk."
    fi
    slopctl poweroff || echo "Switch the computer off now."
    exit "$status"
}
trap finish EXIT
trap 'exit 130' HUP INT QUIT TERM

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
slopdisk check "$media/disk.img" "$disk"
# `read` drops blanks around the answer and NUL bytes, and after Ctrl-C it waits for the end of the line.
# So this compares the bytes, with the end of the line. 64 are enough to see that a line is longer.
# The question comes from the process that Ctrl-C ends. If the script itself asked, a Ctrl-C before `head`
# has started would only count after the end of the line, as it still does just before the question. A
# question that could not be shown counts as no answer.
wanted=$(echo "INSTALL $disk" | xxd -p)
echo "Slopinux installer: all of the empty disk $disk will be used."
answer=$({
    printf 'Type INSTALL %s to confirm: ' "$disk" >&2 &&
    head -n 1
} | xxd -p -l 64) || answer=
if [ "$answer" != "$wanted" ]; then
    echo "Not confirmed."
    exit 1
fi

echo "Preparing the disk."
result="The disk may have been changed. It must be empty again before the next try."
slopdisk write "$media/disk.img" "$disk"
mount -t ext4 "/dev/${disk}2" "$new"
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
mount -t ext4 "/dev/${disk}2" "$new"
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

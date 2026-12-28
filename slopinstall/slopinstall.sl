#!/bin/slopsh
# slopsh-version: 1
# The installer of a Slopinux medium: fills an empty disk with the packages on the medium
# (docs/slopinstall/README.md). slopinit starts it on the medium's console. Nothing is written
# before the exact answer, and nothing on the new disk is run.
set -eu

disk=vda
media=/media
new=/mnt
tree=/var/lib/spam/profiles/default/current/tree
result="The disk was not changed."

# However the script ends, it says how and switches off.
finish() {
    status=$?
    trap - EXIT
    if [ "$status" -ne 0 ]; then
        echo "Installation aborted. $result"
    else
        echo "Slopinux is installed and verified. Remove the medium and boot the disk."
    fi
    slopctl poweroff || echo "Switch the computer off now."
    exit "$status"
}
trap finish EXIT
trap 'exit 130' INT QUIT

# Slopinux has no cmp yet, so this compares two files as text, line by line.
same() {
    base64 "$1" >/tmp/first
    base64 "$2" >/tmp/second
    {
        while read -r first <&3; do
            read -r second <&4 && [ "$first" = "$second" ] || return 1
        done
        ! read -r second <&4
    } 3</tmp/first 4</tmp/second
}

slopdisk check "$media/disk.img" "$disk"
echo "Slopinux installer: all of the empty disk $disk will be used."
printf 'Type INSTALL %s to confirm: ' "$disk"
read -r answer || answer=
if [ "$answer" != "INSTALL $disk" ]; then
    echo "Not confirmed."
    exit 1
fi

echo "Preparing the disk."
result="The disk may have been changed. It must be empty again before the next try."
slopdisk write "$media/disk.img" "$disk"
mount -t ext4 "/dev/${disk}2" "$new"
slopdisk grow "$new"

echo "Installing the packages."
# The normal output of these is for programs; errors are still shown.
spam --sysroot "$new" repo add core "$media/core" \
    --root-sha256 "$(cat "$media/core.sha256")" >/dev/null
spam bootstrap "$new" slopbase --locked-from "$media/base.lock.json" >/dev/null
# The repository on the medium will not be there. What the system trusts stays, so the online
# one can only be a newer state of it.
spam --sysroot "$new" repo remove core >/dev/null

# No package can have a set-user-ID program (D-243). The link names the store from the root of the
# new system, so it is read and not followed.
passwd=$new$(readlink "$new$tree/libexec/passwd")
cp "$passwd" "$new/bin/passwd"
chmod 4755 "$new/bin/passwd"

echo "Verifying the disk."
# Read everything back from the disk itself.
umount "$new"
slopdisk flush "$disk"
mount -t ext4 "/dev/${disk}2" "$new"
spam --sysroot "$new" check
spam --sysroot "$new" list
if ! same "$passwd" "$new/bin/passwd"; then
    echo "The copy of passwd is not the same as in its package."
    exit 1
fi
for link in "$new/init" "$new"/bin/*; do
    [ -L "$link" ] || continue
    target=$(readlink "$link")
    case $target in
        /*)
            if ! [ -L "$new$target" ]; then
                echo "$link leads to nothing: $target"
                exit 1
            fi
            ;;
    esac
done
umount "$new"

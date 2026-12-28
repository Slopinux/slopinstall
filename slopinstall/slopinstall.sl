#!/bin/slopsh
# slopsh-version: 1
# The installer of a Slopinux medium: fills an empty disk with the packages on the medium
# (docs/slopinstall/README.md). slopinit starts it on the medium's console. Nothing is written
# before the exact answer, and nothing on the new disk is run.
set -eu

disk=vda
media=/media
new=/mnt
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

# The normal output of spam is for programs, so it is dropped below. Its errors are shown.
# The metadata on the medium is valid for a month only. The installer's own system tries it first,
# before the disk is written.
key=$(cat "$media/core.sha256")
if ! spam repo add core "$media/core" --root-sha256 "$key" >/dev/null; then
    echo "The packages on this medium cannot be used. Is the date right? $(date)"
    exit 1
fi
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
# The template has a link for each program. It names the store from the root of the new system, so it
# is read and not followed.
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

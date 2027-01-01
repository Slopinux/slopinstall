#!/bin/slopsh
# slopsh-version: 1
# The installer of a Slopinux medium: fills an empty disk with the packages on the medium
# and, when online, optionally enables official repository channels and installs extra
# packages selected through an interactive archinstall-style menu (docs/slopinstall/README.md).
# slopinit starts it on the medium's console. Nothing is written before the exact answer,
# and nothing on the new disk is run.
set -eu -o pipefail

media=/media
new=/mnt
catalog=/etc/spam/channels.toml
resolv=/etc/resolv.conf
result="The disk was not changed."
person=yes  # who reads the last message
failed_repos=
deferred_repos=
failed_packages=
deferred_packages=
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

# Read one line from stdin with prompt $1. Sets $reply (without line end) and returns 0;
# returns 1 on EOF, Ctrl-C, or a console write error. On a terminal or pipe `head` is an
# external process so Ctrl-C ends the prompt immediately without waiting for Enter
# (slopinstall#10); on a regular file `read` reads up to the newline without buffering past it.
prompt_line() {
    reply=
    if [ -f /proc/self/fd/0 ]; then
        printf '%s' "$1" >&2 || return 1
        read -r reply || return 1
        [ -z "$stopped" ] || return 1
        return 0
    fi
    raw=$({
        printf '%s' "$1" >&2 &&
        head -n 1 &&
        printf .
    }) || return 1
    [ -z "$stopped" ] || return 1
    case $raw in
        *"$line_end".)
            reply=${raw%"$line_end".}
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# However the script ends, it says how and switches off.
finish() {
    status=$?
    trap - EXIT
    trap '' INT QUIT  # only Enter counts now
    set +e  # without a console nothing can be written, but the computer is still switched off
    if [ -n "$stopped" ] && [ "$status" -eq 0 ]; then status=130; fi
    stopped=
    if [ "$status" -ne 0 ]; then
        echo "Installation aborted. $result"
    else
        if [ -n "$failed_repos" ]; then
            echo "Warning: these repositories could not be enabled during installation:$failed_repos"
            echo "Enable them after booting with: spam repo enable <name>"
        fi
        if [ -n "$deferred_repos" ]; then
            echo "Warning: these lower-priority repositories were deferred after an earlier repository failed:$deferred_repos"
            echo "Enable them after booting with: spam repo enable <name>"
        fi
        if [ -n "$deferred_packages" ]; then
            echo "Warning: these extra packages were deferred because a repository could not be enabled:$deferred_packages"
            echo "Install them after booting with: spam install <name>"
        fi
        if [ -n "$failed_packages" ]; then
            echo "Warning: these extra packages could not be installed during installation:$failed_packages"
            echo "Install them after booting with: spam install <name>"
        fi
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

# Optional channel names from /etc/spam/channels.toml (excluding core, which is always configured).
available_channels() {
    [ -r "$catalog" ] || return 0
    while read -r line; do
        case $line in
            "["*"]")
                ch=${line#\[}
                ch=${ch%%\]*}
                case $ch in
                    "" | core | *" "* | *.* | */* | *\"* | *\'*) ;;
                    *) echo "$ch" ;;
                esac
                ;;
        esac
    done <"$catalog"
}

# Read a quoted string field (root_sha256, description or warning) from section [$1] of channels.toml.
channel_field() {
    [ -r "$catalog" ] || return 0
    in_section=
    while read -r line; do
        case $line in
            "[$1]") in_section=yes ;;
            "["*"]") in_section= ;;
            "$2 = \""*"\""*)
                if [ -n "$in_section" ]; then
                    val=${line#*\"}
                    echo "${val%%\"*}"
                    return 0
                fi
                ;;
        esac
    done <"$catalog"
}

network_online() {
    [ -s "$resolv" ]
}

# Validate a package name/spec entered by the user (rejects options, paths, and .slpkg files).
valid_pkg() {
    case $1 in
        "" | -* | */* | *.slpkg | *[!A-Za-z0-9._@\>=\<\^~*,+-]*) return 1 ;;
    esac
    return 0
}

has_word() {
    case " $1 " in
        *" $2 "*) return 0 ;;
        *) return 1 ;;
    esac
}

channels=$(available_channels)
catalog_core_key=$(channel_field core root_sha256)
catalog_matches_medium=
if [ -r "$catalog" ] && [ -n "$catalog_core_key" ] && [ "$catalog_core_key" = "$key" ]; then
    catalog_matches_medium=yes
fi
selected_disk=
case $disks in
    *"$line_end"*) ;;
    *) selected_disk=${disks%% *} ;;
esac
selected_repos=
selected_packages=

choose_disk() {
    echo "Available disks:"
    idx=0
    while read -r line; do
        idx=$((idx + 1))
        echo "  $idx. $line"
    done <<END
$disks
END
    if ! prompt_line "Select disk number or name (Enter to go back): "; then
        if [ -n "$stopped" ]; then exit 130; fi
        return 0
    fi
    [ -n "$reply" ] || return 0
    idx=0
    found=
    while read -r name _; do
        idx=$((idx + 1))
        if [ "$reply" = "$idx" ] || [ "$reply" = "$name" ]; then
            found=$name
        fi
    done <<END
$disks
END
    if [ -n "$found" ]; then
        selected_disk=$found
    else
        echo "Unknown disk: $reply"
    fi
}

choose_repos() {
    if [ -z "$channels" ]; then
        echo "No optional channel catalog ($catalog) is present; only core will be configured."
        return 0
    fi
    if [ -z "$catalog_matches_medium" ]; then
        echo "This medium's core repository differs from $catalog; official online channels are disabled on development or custom media."
        return 0
    fi
    while true; do
        echo "Optional repositories (core is always enabled):"
        idx=0
        while read -r ch; do
            [ -n "$ch" ] || continue
            idx=$((idx + 1))
            mark=" "
            if has_word "$selected_repos" "$ch"; then mark="x"; fi
            desc=$(channel_field "$ch" description)
            warn=$(channel_field "$ch" warning)
            info=
            [ -z "$desc" ] || info=" - $desc"
            [ -z "$warn" ] || info="$info [warning: $warn]"
            echo "  $idx. [$mark] $ch$info"
        done <<END
$channels
END
        if ! prompt_line "Toggle number or name (Enter to go back): "; then
            if [ -n "$stopped" ]; then exit 130; fi
            return 0
        fi
        [ -n "$reply" ] || return 0
        idx=0
        picked=
        while read -r ch; do
            [ -n "$ch" ] || continue
            idx=$((idx + 1))
            if [ "$reply" = "$idx" ] || [ "$reply" = "$ch" ]; then
                picked=$ch
            fi
        done <<END
$channels
END
        if [ -z "$picked" ]; then
            echo "Unknown repository: $reply"
            continue
        fi
        if has_word "$selected_repos" "$picked"; then
            next=
            rest="$selected_repos "
            while [ -n "$rest" ]; do
                ch=${rest%% *}
                rest=${rest#* }
                [ -n "$ch" ] || continue
                [ "$ch" = "$picked" ] || next="$next $ch"
            done
            selected_repos=${next# }
        else
            # Rebuild in fixed catalog order so display matches priority order.
            next=
            while read -r ch; do
                [ -n "$ch" ] || continue
                if [ "$ch" = "$picked" ] || has_word "$selected_repos" "$ch"; then
                    next="$next $ch"
                fi
            done <<END
$channels
END
            selected_repos=${next# }
            warn=$(channel_field "$picked" warning)
            [ -z "$warn" ] || echo "Warning ($picked): $warn"
        fi
    done
}

choose_packages() {
    if [ -n "$selected_packages" ]; then
        echo "Current additional packages: $selected_packages"
    else
        echo "Current additional packages: (none; base only)"
    fi
    echo "Enter space-separated package names (e.g. sled), 'clear' to reset, or Enter to keep:"
    if ! prompt_line "Packages: "; then
        if [ -n "$stopped" ]; then exit 130; fi
        return 0
    fi
    [ -n "$reply" ] || return 0
    if [ "$reply" = "clear" ]; then
        selected_packages=
        return 0
    fi
    next=$selected_packages
    rest="$reply "
    while [ -n "$rest" ]; do
        pkg=${rest%% *}
        rest=${rest#* }
        [ -n "$pkg" ] || continue
        if ! valid_pkg "$pkg"; then
            echo "Ignored invalid package name: $pkg"
            continue
        fi
        if ! has_word "$next" "$pkg"; then
            next="$next $pkg"
        fi
    done
    selected_packages=${next# }
}

check_network() {
    if network_online; then
        echo "Network: online ($resolv is configured)."
        return 0
    fi
    if [ -x /bin/slopnet ]; then
        echo "Network is offline. Waiting up to 5 seconds for DHCP..."
        tries=0
        while [ "$tries" -lt 5 ]; do
            if network_online; then
                echo "Network: online."
                return 0
            fi
            tries=$((tries + 1))
            sleep 1
        done
        echo "Network is still offline (installation will proceed offline with core only)."
    else
        echo "No network tool on this medium (offline core-only installation)."
    fi
}

echo "The disks of this computer:"
echo "$disks"
echo "Slopinux installer: all of one empty disk will be used."

first_menu=yes
while true; do
    if [ -r "$catalog" ] && [ -z "$catalog_matches_medium" ]; then
        net_status="offline (medium core differs from catalog; official channels disabled)"
    elif network_online; then
        net_status="online"
    else
        net_status="offline (core only)"
    fi
    if [ -n "$selected_disk" ]; then disk_show=$selected_disk; else disk_show="(choose a disk)"; fi
    if [ -n "$selected_repos" ]; then repo_show="core $selected_repos"; else repo_show="core (default)"; fi
    if [ -n "$selected_packages" ]; then pkg_show=$selected_packages; else pkg_show="(base only)"; fi
    echo ""
    echo "  1. Disk:         $disk_show"
    echo "  2. Repositories: $repo_show"
    echo "  3. Packages:     $pkg_show"
    echo "  4. Network:      $net_status"
    echo "  5. Install"
    echo "  6. Abort"
    if [ -n "$first_menu" ]; then
        drop_input
        first_menu=
    fi
    if ! prompt_line "Select [1-6]: "; then
        if [ -n "$stopped" ]; then exit 130; fi
        echo "Not confirmed."
        exit 1
    fi
    case $reply in
        1) choose_disk ;;
        2) choose_repos ;;
        3) choose_packages ;;
        4) check_network ;;
        5) break ;;
        6)
            echo "Not confirmed."
            exit 1
            ;;
        *)
            echo "Please enter a number from 1 to 6."
            ;;
    esac
done

echo ""
echo "Installation summary:"
if [ -n "$selected_disk" ]; then
    echo "  Disk:         $selected_disk"
    wanted=$selected_disk
else
    echo "  Disk:         (choose in confirmation below)"
    wanted="and the name of the disk"
fi
if [ -n "$selected_repos" ]; then
    echo "  Repositories: core $selected_repos"
else
    echo "  Repositories: core"
fi
if [ -n "$selected_packages" ]; then
    echo "  Packages:     slopbase $selected_packages"
else
    echo "  Packages:     slopbase"
fi
online_at_confirm=
if [ -r "$catalog" ] && [ -z "$catalog_matches_medium" ]; then
    echo "  Network:      offline (medium core differs from $catalog; official channels disabled)"
    if [ -n "$selected_repos" ] || [ -n "$selected_packages" ]; then
        echo "Warning: this medium's core repository differs from $catalog; official online channels and extra packages will be skipped."
    fi
elif network_online; then
    if [ -n "$catalog_matches_medium" ]; then
        echo "  Network:      online"
        online_at_confirm=yes
    else
        echo "  Network:      online (no $catalog; core only)"
        if [ -n "$selected_repos" ] || [ -n "$selected_packages" ]; then
            echo "Warning: no channel catalog ($catalog) is present; optional repositories and extra packages will be skipped."
        fi
    fi
else
    echo "  Network:      offline (core only)"
    if [ -n "$selected_repos" ] || [ -n "$selected_packages" ]; then
        echo "Warning: network is offline; optional repositories and extra packages will be skipped."
    fi
fi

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
if [ -n "$selected_disk" ]; then
    expected=$(echo "INSTALL $selected_disk" | xxd -p)
    if [ "$answer" = "$expected" ]; then disk=$selected_disk; fi
else
    while read -r name _; do
        expected=$(echo "INSTALL $name" | xxd -p)
        if [ "$answer" = "$expected" ]; then disk=$name; fi
    done <<END
$disks
END
fi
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

# Online phase: enable selected channels and install extra packages only if
# network was online and the catalog matched this medium at confirmation time.
if [ -n "$selected_repos" ] || [ -n "$selected_packages" ]; then
    if [ -n "$online_at_confirm" ] && network_online; then
        repo_failed=
        echo "Enabling online repository core."
        if spam --sysroot "$new" repo enable core >/dev/null; then
            mkdir -p "$new/var/lib/slop"
            echo "core" >"$new/var/lib/slop/core-added"
        else
            echo "Warning: could not enable online repository core."
            failed_repos="$failed_repos core"
            repo_failed=yes
        fi
        rest="$selected_repos "
        while [ -n "$rest" ]; do
            ch=${rest%% *}
            rest=${rest#* }
            [ -n "$ch" ] || continue
            if [ -n "$repo_failed" ]; then
                echo "Skipping repository $ch because a higher-priority repository failed."
                deferred_repos="$deferred_repos $ch"
                continue
            fi
            echo "Enabling repository $ch."
            if ! spam --sysroot "$new" repo enable "$ch"; then
                echo "Warning: could not enable repository $ch."
                failed_repos="$failed_repos $ch"
                repo_failed=yes
            fi
        done
        rest="$selected_packages "
        while [ -n "$rest" ]; do
            pkg=${rest%% *}
            rest=${rest#* }
            [ -n "$pkg" ] || continue
            if [ -n "$repo_failed" ]; then
                echo "Deferring package $pkg because a repository could not be enabled."
                deferred_packages="$deferred_packages $pkg"
                continue
            fi
            echo "Installing package $pkg."
            if ! spam --sysroot "$new" install -- "$pkg"; then
                echo "Warning: could not install package $pkg."
                failed_packages="$failed_packages $pkg"
            fi
        done
    elif [ -r "$catalog" ] && [ -z "$catalog_matches_medium" ]; then
        echo "Medium core differs from $catalog; skipping official online repositories and extra packages."
    elif [ -z "$online_at_confirm" ] && network_online; then
        echo "Network was offline at confirmation; skipping optional repositories and extra packages."
        echo "After booting, run 'spam repo enable <name>' and 'spam install <name>'."
    else
        echo "Network is offline; skipping optional repositories and extra packages."
        echo "After booting, run 'spam repo enable <name>' and 'spam install <name>'."
    fi
fi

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

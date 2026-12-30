# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/hardware.zsh, for both systems: a directory stands in for /proc and
# /sys, and stubs for the programs

local tmp=$(mktemp -d)

## _df_fields: mount points and file systems with spaces
mkdir -p $tmp/bin
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "/dev/disk4s1 1000 400 600 40% /Volumes/My Disk"' > $tmp/bin/df
chmod +x $tmp/bin/df
path=($tmp/bin $path)
_df_fields /x
assert_eq "${reply[*]}" "1024000 409600 614400" "mount point with spaces"
assert_eq "$REPLY" "/dev/disk4s1" "file system name: /dev/disk4s1"
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "map auto home 10 4 6 40% /home"' > $tmp/bin/df
_df_fields /x
assert_eq "${reply[*]}" "10240 4096 6144" "file system name with spaces"
assert_eq "$REPLY" "map auto home" "file system name: map auto home"
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "/dev/disk5 1000 400 600 40% /Volumes/Backup 100%"' > $tmp/bin/df
_df_fields /x
assert_eq "${reply[*]}" "1024000 409600 614400" "percent sign inside mount point"
assert_eq "$REPLY" "/dev/disk5" "file system name: /dev/disk5"
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "devfs 0 0 0 - /dev"' > $tmp/bin/df
_df_fields /x
assert_eq "${reply[*]}" "0 0 0" "capacity reported as -"
assert_eq "$REPLY" "devfs" "file system name: devfs"
print -rl -- '#!/bin/sh' 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' \
    'echo "/dev/sda1 100 105 -5 105% /"' > $tmp/bin/df
_df_fields /x
assert_eq "${reply[*]}" "102400 107520 -5120" "negative available blocks"
assert_eq "$REPLY" "/dev/sda1" "file system name: /dev/sda1"
path=(${path:#$tmp/bin})

print -rl -- '#!/bin/sh' 'case "$*" in *none*) exit 1 ;; esac' \
    'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"' 'echo "/dev/sda1 1000 400 600 40% /"' > $tmp/bin/df
path=($tmp/bin $path)
assert_out 1024000 get_disk_total /x
assert_out 409600 get_disk_used /x
assert_out 614400 get_disk_free
assert_fail get_disk_total /none
REPLY=old reply=(old)
_df_fields /none
assert_eq "$status:$REPLY:${reply[*]}" "1::" "_df_fields leaves no old values"

## Linux: /proc and /sys
_SYSTEM_ROOT=$tmp/root
OSTYPE=linux-gnu
mkdir -p $_SYSTEM_ROOT/proc/device-tree $_SYSTEM_ROOT/sys/class/power_supply/BAT0
print -rl -- "MemTotal:        1000 kB" "MemFree:          100 kB" "MemAvailable:     400 kB" \
    "SwapTotal:        500 kB" "SwapFree:         200 kB" > $_SYSTEM_ROOT/proc/meminfo
assert_out 1024000 get_ram_total
assert_out 614400 get_ram_used
assert_out 409600 get_ram_free
assert_out 512000 get_swap_total
assert_out 307200 get_swap_used
rm $_SYSTEM_ROOT/proc/meminfo
local getter
for getter in get_ram_total get_ram_used get_ram_free get_swap_total get_swap_used; do
    assert_fail $getter
done

# The model: x86, then Raspberry Pi, then only the device tree
print -rl -- $'processor\t: 0' $'model name\t: Intel(R) Core(TM) i7' $'processor\t: 1' $'model name\t: Intel(R) Core(TM) i7' > $_SYSTEM_ROOT/proc/cpuinfo
assert_out "Intel(R) Core(TM) i7" get_cpu_model
assert_eq "$(path=(/nonexistent); get_cpu_count)" 2 "get_cpu_count without nproc"
print -rl -- $'processor\t: 0' $'Model\t\t: Raspberry Pi 5' > $_SYSTEM_ROOT/proc/cpuinfo
assert_out "Raspberry Pi 5" get_cpu_model
print $'processor\t: 0' > $_SYSTEM_ROOT/proc/cpuinfo
assert_fail get_cpu_model
print -rn -- "Some Board"$'\0' > $_SYSTEM_ROOT/proc/device-tree/model
assert_out "Some Board" get_cpu_model
print -r -- '#!/bin/sh
printf "%s\n" 6' > $tmp/bin/nproc
print -r -- '#!/bin/sh
printf "%s\n" "00:01.0 Host bridge: Other"
printf "%s\n" "00:02.0 VGA compatible controller: Intel UHD 630"' > $tmp/bin/lspci
chmod +x $tmp/bin/*
rehash
assert_out 6 get_cpu_count
assert_out "Intel UHD 630" get_gpu_model
assert_fail is_apple_silicon
assert_fail get_battery_level
print 87 > $_SYSTEM_ROOT/sys/class/power_supply/BAT0/capacity
assert_out 87 get_battery_level

## macOS: sysctl, vm_stat, pmset and system_profiler
OSTYPE=darwin27.0
print -r -- '#!/bin/sh
case "$2" in
    machdep.cpu.brand_string) echo "Apple M3 Pro" ;;
    hw.ncpu) echo 11 ;;
    hw.optional.arm64) echo 1 ;;
    hw.memsize) echo 19327352832 ;;
    vm.swapusage)
        # A decimal comma, as in Polish, except in the C locale
        case "$LC_ALL" in
            C) echo "total = 2048.00M  used = 1024.50M  free = 1023.50M  (encrypted)" ;;
            *) echo "total = 2048,00M  used = 1024,50M  free = 1023,50M  (encrypted)" ;;
        esac ;;
esac' > $tmp/bin/sysctl
print -r -- '#!/bin/sh
cat <<END
Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free:                               10.
Pages active:                            100.
Pages inactive:                           20.
Pages speculative:                         5.
Pages wired down:                         30.
Pages occupied by compressor:              7.
END' > $tmp/bin/vm_stat
print -r -- '#!/bin/sh
printf "%s\n" " -InternalBattery-0 (id=1)	64%; discharging; 3:21 remaining"' > $tmp/bin/pmset
print -r -- '#!/bin/sh
printf "%s\n" "      Chipset Model: Apple M3 Pro"' > $tmp/bin/system_profiler
chmod +x $tmp/bin/*
rehash
assert_out "Apple M3 Pro" get_cpu_model
assert_out 11 get_cpu_count
assert_ok is_apple_silicon
assert_out 19327352832 get_ram_total
assert_out $(( 137 * 16384 )) get_ram_used
assert_out $(( 35 * 16384 )) get_ram_free
assert_out 2147483648 get_swap_total
assert_out 1074266112 get_swap_used
assert_out 64 get_battery_level
assert_out "Apple M3 Pro" get_gpu_model
print -r -- '#!/bin/sh
printf "%s\n" "Now drawing from AC Power"' > $tmp/bin/pmset
assert_fail get_battery_level

## The architecture has one name on every system
local arch
for arch in x86_64:x64 amd64:x64 aarch64:arm64 arm64:arm64 i686:x86 riscv64:riscv64; do
    assert_eq "$(CPUTYPE=${arch%:*}; get_cpu_arch)" ${arch#*:} "get_cpu_arch: ${arch%:*}"
done

rm -rf -- $tmp

# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/system.zsh, for both systems on either of them: a directory stands
# in for /etc and /proc, and stubs for the programs of macOS

local root=$(mktemp -d) bin=""
mkdir -p $root/etc $root/proc/{sys/kernel,1,device-tree} $root/bin
bin=$root/bin
print -r -- '#!/bin/sh
printf "%s\n" "${PRODUCT:-26.1}"' > $bin/sw_vers
print -r -- '#!/bin/sh
case "$2" in
    kern.boottime) echo "{ sec = $BOOT, usec = 0 } Mon Jan  1 00:00:00 2024" ;;
    # A decimal comma, as in Polish, except in the C locale
    vm.loadavg)    case "$LC_ALL" in C) echo "{ 1.50 1.20 1.00 }" ;; *) echo "{ 1,50 1,20 1,00 }" ;; esac ;;
esac' > $bin/sysctl
chmod +x $bin/*
path=($bin $path)
# The runner replaces is_debian_based; here is the real one
source $REPO_DIR/lib/system.zsh
_SYSTEM_ROOT=$root

## Linux: Ubuntu, from os-release with its quotes
OSTYPE=linux-gnu
print -rl -- 'NAME="Ubuntu"' ID=ubuntu ID_LIKE=debian 'VERSION_ID="24.04"' VERSION_CODENAME=noble > $root/etc/os-release
print trixie > $root/etc/debian_version
assert_ok _os_release_load
assert_ok is_linux
assert_fail is_macos
assert_ok is_ubuntu
assert_fail is_debian
assert_ok is_debian_based
assert_out ubuntu os_name
assert_out Noble os_codename
assert_out 24.04 os_version
assert_out $'\Uf31b' os_icon

## Debian, and a system without os-release
print -rl -- ID=debian 'VERSION_ID="13"' 'PRETTY_NAME="Debian 13"' > $root/etc/os-release
_os_release_load
assert_ok is_debian
assert_fail is_ubuntu
assert_out "Debian 13" os_codename
rm $root/etc/os-release $root/etc/debian_version
assert_fail _os_release_load
assert_fail is_debian_based
assert_out linux os_name
assert_fail os_version
assert_fail os_codename

## Kernel, uptime and load from /proc
print 6.8.0-45-generic > $root/proc/sys/kernel/osrelease
print "187200.50 1000.00" > $root/proc/uptime
print "0.42 0.30 0.20 1/100 999" > $root/proc/loadavg
assert_out 6.8.0-45-generic get_kernel_version
assert_out "$(format_duration 187200)" get_uptime
assert_out 0.42 get_load_average
rm $root/proc/uptime $root/proc/loadavg
assert_fail get_uptime
assert_fail get_load_average

## WSL, containers and Raspberry Pi
print "Linux version 6.8 (gcc)" > $root/proc/version
assert_fail is_wsl
print "Linux version 5.15-microsoft-standard-WSL2" > $root/proc/version
assert_ok is_wsl
assert_out $'\Uf17a' os_icon
rm $root/proc/version
unset container
print "0::/init.scope" > $root/proc/1/cgroup
assert_fail is_container
print "1:cpu:/docker/abc" > $root/proc/1/cgroup
assert_ok is_container
rm $root/proc/1/cgroup
: > $root/.dockerenv
assert_ok is_container
assert_fail is_raspberry_pi
print -rn -- "Raspberry Pi 5 Model B" > $root/proc/device-tree/model
assert_ok is_raspberry_pi

## macOS
OSTYPE=darwin27.0
assert_ok is_macos
assert_fail is_linux
assert_out macos os_name
assert_out 26.1 os_version
assert_out Tahoe os_codename
assert_eq "$(export PRODUCT=10.14.6; os_codename)" Mojave "os_codename of macOS 10"
assert_eq "$(export PRODUCT=99.0; os_codename)" "Unknown (99.0)" "os_codename of a future macOS"
assert_eq "$(export BOOT=$(( EPOCHSECONDS - 187200 )); get_uptime)" "$(format_duration 187200)" "get_uptime: macOS"
assert_out 1.50 get_load_average
assert_rc 2 is_macos extra

rm -rf -- $root

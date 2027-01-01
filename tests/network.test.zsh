# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/network.zsh and myip, without a network: stubs stand in for the
# programs, and a directory for /proc, /sys and /etc

## IP / domain / URL predicates share _FN_TYPES patterns
assert_ok is_valid_ip 192.168.1.1
assert_fail is_valid_ip 192.168.1.256
assert_ok is_valid_ipv6 2001:db8::1
assert_fail is_valid_ipv6 2001:db8:::1
assert_ok is_valid_domain example.com
assert_ok is_domain_valid example.com
assert_fail is_valid_domain -bad.com
assert_ok is_valid_url "https://example.com:8080/path?q=1"
assert_fail is_valid_url example.com
local url
for url in "https://en.wikipedia.org/wiki/Foo_(bar)" "https://a.example/x,y;z" "https://a.example/it's!" \
    'https://a.example/?a=$b*' "http://[::1]:8080/" "http://[2001:db8::1]"; do
    assert_ok is_valid_url $url
done
for url in "https://a.example/a b" "http://[zz]/" "http://[::1/" "https://a.example/<x>" "https://"; do
    assert_fail is_valid_url $url
done

## ports and timeouts
assert_rc 2 is_port_open localhost 70000
assert_rc 2 is_port_open localhost

## Public IP: answers are parsed from DNS TXT and HTTP text formats
_public_ip_parse 4 '"89.77.161.22"'
assert_eq "$REPLY" 89.77.161.22 "public ip: quoted DNS TXT answer"
_public_ip_parse 4 "IP Address: 1.2.3.4"$'\r'
assert_eq "$REPLY" 1.2.3.4 "public ip: labelled HTTP answer"
assert_fail _public_ip_parse 4 "999.1.1.1"
assert_fail _public_ip_parse 4 ";; connection timed out; no servers could be reached"
assert_fail _public_ip_parse 4 ""
assert_ok _public_ip_filter6 "2001:db8::1"
assert_fail _public_ip_filter6 "89.77.161.22"
assert_rc 2 _public_ip_parse 4

## Public IP: invalid usage, and no tools to ask with
assert_rc 2 get_public_ip extra
assert_rc 2 get_public_ip -t 0
assert_rc 2 get_public_ip -t abc
# In a subshell, so the emptied path does not leak into the next tests
assert_eq "$(path=(/nonexistent); get_public_ip; print -r -- $status)" 127 "get_public_ip: no dig, curl nor wget"

## Local IP: invalid usage and unknown interfaces
assert_rc 2 get_local_ips a b
assert_rc 2 get_local_ips -x
assert_fail get_local_ips no_such_iface0
assert_fail get_local_ip no_such_iface0
assert_fail get_local_ip6 no_such_iface0
assert_eq "$REPLY" "" "get_local_ip6: empty REPLY when not found"

## myip: LAN-only and WAN-only options are rejected for the other part
fpath=($REPO_DIR/functions $fpath)
autoload -Uz myip
assert_rc 2 myip -w -i en0
assert_rc 2 myip -w -a
assert_rc 2 myip -l -t 5
assert_rc 2 myip -l -V
assert_rc 2 myip -t 0
assert_fail myip -l -i no_such_iface0
assert_eq "$(myip -l -i no_such_iface0 2>/dev/null)" "" "myip -l: no label, nothing on stdout"

## Local IP on Linux: "dev <iface>" reaches ip as two words (fake ip, any OS;
## each argument is matched separately, because "$*" would hide a joined word)
local fake=$(mktemp -d)
cat > $fake/ip <<'IP'
#!/bin/sh
case "$1|$2|$3|$4|$5|$6|$7|$8|$9" in
    "-4|route|show|default|||||") printf '%s\n' "default via 192.168.1.1 dev ens18 proto dhcp metric 100" ;;
    "-4|-o|addr|show|dev|ens18|scope|global|")
        printf '%s\n' '2: ens18    inet 192.168.1.108/24 metric 100 brd 192.168.1.255 scope global dynamic ens18\       valid_lft 56649sec' ;;
    "-6|-o|addr|show|dev|ens18|scope|global|")
        printf '%s\n' '2: ens18    inet6 fd9f::9bee/64 scope global dynamic mngtmpaddr noprefixroute \       valid_lft 1685sec' ;;
esac
IP
chmod +x $fake/ip
assert_eq "$(is_macos() { return 1 }; path=($fake $path); get_local_ips)" 192.168.1.108 \
    "get_local_ips: Linux, active interface"
assert_eq "$(is_macos() { return 1 }; path=($fake $path); get_local_ip ens18)" 192.168.1.108 \
    "get_local_ip: Linux, given interface"
assert_eq "$(is_macos() { return 1 }; path=($fake $path); get_local_ip6)" fd9f::9bee \
    "get_local_ip6: Linux, active interface"
command rm -rf -- $fake

## get_host_ip: system resolver, an IP address is returned unchanged
get_host_ip localhost >/dev/null
assert_eq "${REPLY:-none}" 127.0.0.1 "get_host_ip: localhost"
assert_eq "$(get_host_ip 192.0.2.7)" 192.0.2.7 "get_host_ip: IPv4 unchanged"
assert_eq "$(get_host_ip 2001:db8::1)" 2001:db8::1 "get_host_ip: IPv6 unchanged"
assert_fail get_host_ip no-such-host.invalid
assert_rc 2 get_host_ip
assert_rc 2 get_host_ip ""

## is_cert_name_match: RFC 6125 rules
assert_ok is_cert_name_match www.example.com "*.example.com"
assert_ok is_cert_name_match WWW.Example.COM. "*.example.com"
assert_ok is_cert_name_match example.com example.com
assert_fail is_cert_name_match example.com "*.example.com"
assert_fail is_cert_name_match a.b.example.com "*.example.com"
assert_fail is_cert_name_match wwwexample.com "*.example.com"
assert_fail is_cert_name_match example.com other.com
assert_fail is_cert_name_match "x.example.com" "x*.example.com"
assert_rc 2 is_cert_name_match example.com

## The rest runs with stubs only: $bin has those of one system, $_SYSTEM_ROOT its files
local net=$(mktemp -d) bin=""
local -a real_path=($path)
_SYSTEM_ROOT=$net/root
mkdir -p $net/{mac,linux,nm,none} $_SYSTEM_ROOT/{etc,proc/net}
# Usage: _stub <file> <shell code>
_stub() {
    print -r -- "#!/bin/sh"$'\n'"$2" > $1
    ( path=($real_path); chmod +x $1 )
    rehash
}

## macOS: route, ifconfig, scutil, lsof and ipconfig
OSTYPE=darwin27.0
_stub $net/mac/route 'echo "    gateway: 192.168.1.1"; echo "  interface: en0"'
_stub $net/mac/ifconfig 'case "$1" in
    -l) echo "lo0 en0" ;;
    en0) echo "en0: flags=8863"; echo "	ether aa:bb:cc:dd:ee:ff" ;;
    *) exit 1 ;;
esac'
_stub $net/mac/scutil 'echo "  nameserver[0] : 1.1.1.1"; echo "  nameserver[1] : 9.9.9.9"; echo "  nameserver[0] : 1.1.1.1"'
_stub $net/mac/ipconfig 'echo "  BSSID : x"; echo "  SSID : My Net"'
_stub $net/mac/lsof 'echo "COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME"
printf "%s\n" "node 42 me 20u IPv4 0x1 0t0 TCP *:8080 (LISTEN)"; echo "sshd 7 me 3u IPv6 0x1 0t0 TCP [::1]:22 (LISTEN)"'
path=($net/mac)
assert_out en0 get_active_interface
assert_ok is_connected
assert_out 192.168.1.1 get_gateway
assert_out $'lo0\nen0' get_interfaces
assert_out aa:bb:cc:dd:ee:ff get_mac_address en0
assert_fail get_mac_address en9
assert_out $'1.1.1.1\n9.9.9.9' get_dns_servers
assert_out "My Net" get_wifi_ssid
assert_out $'22: sshd (7)\n8080: node (42)' get_open_ports
_stub $net/mac/ipconfig 'echo "  SSID : <redacted>"'
assert_fail get_wifi_ssid en0
assert_eq "$(get_wifi_ssid en0 2>/dev/null)" "" "get_wifi_ssid: the hint is not the SSID"
_stub $net/mac/route 'echo "route: writing to routing socket: not in table"'
assert_fail get_active_interface
assert_fail is_connected
assert_fail get_gateway

## Linux with ip, ss and iwgetid
OSTYPE=linux-gnu
_stub $net/linux/ip 'echo "default via 10.0.0.1 dev eth0 proto dhcp metric 100"'
_stub $net/linux/ss 'echo "LISTEN 0 128 0.0.0.0:22 0.0.0.0:* users:((\"sshd\",pid=7,fd=3))"; echo "LISTEN 0 128 [::]:8080 [::]:*"'
_stub $net/linux/iwgetid 'case "$*" in "-r wlan1") echo "Second Net" ;; -r) echo "Linux Net" ;; esac'
_stub $net/linux/resolvectl 'echo "Global: 1.1.1.1"; echo "Link 2 (eth0): 10.0.0.1 1.1.1.1"'
( path=($real_path); mkdir -p $_SYSTEM_ROOT/sys/class/net/{lo,eth0} )
print 11:22:33:44:55:66 > $_SYSTEM_ROOT/sys/class/net/eth0/address
path=($net/linux)
assert_out eth0 get_active_interface
assert_out 10.0.0.1 get_gateway
# The gateway is that of the active interface: a VPN can have a route without one
_stub $net/linux/ip 'echo "default dev tun0 scope link"; echo "default via 10.0.0.1 dev eth0 metric 100"'
assert_out tun0 get_active_interface
assert_out "" get_gateway
assert_fail get_gateway
# A multipath route takes several lines, or one with -o
_stub $net/linux/ip 'case " $* " in *" -o "*) sep="\\" ;; *) sep="
" ;; esac
printf "%s" "default proto static metric 100 $sep"
printf "\t%s" "nexthop via 10.0.0.1 dev eth0 weight 1 $sep"
printf "\t%s\n" "nexthop via 10.0.1.1 dev eth1 weight 1"'
assert_out eth0 get_active_interface
assert_out 10.0.0.1 get_gateway
assert_out $'eth0\nlo' get_interfaces
assert_out 11:22:33:44:55:66 get_mac_address eth0
assert_fail get_mac_address eth9
assert_out "Linux Net" get_wifi_ssid
assert_out "Second Net" get_wifi_ssid wlan1
_stub $net/nm/nmcli 'case "$*" in
    *"list ifname wlan1") printf "%s\n" "no:Other" "yes:Second" ;;
    *list) printf "%s\n" "no:Other" "yes:a\\:b\\\\c" ;;
esac'
path=($net/nm)
assert_out 'a:b\c' get_wifi_ssid
assert_out Second get_wifi_ssid wlan1
path=($net/linux)
assert_out $'22: sshd (7)\n8080: ? (?)' get_open_ports
_stub $net/linux/ss ''
assert_out "" get_open_ports
assert_ok get_open_ports
# The stub resolver of systemd is replaced by the real servers
print "nameserver 127.0.0.53" > $_SYSTEM_ROOT/etc/resolv.conf
assert_out $'1.1.1.1\n10.0.0.1' get_dns_servers
print -l "# comment" "nameserver 8.8.8.8" "search lan" > $_SYSTEM_ROOT/etc/resolv.conf
assert_out 8.8.8.8 get_dns_servers
_SYSTEM_ROOT=$net/empty assert_fail get_dns_servers

## Linux without any tool: /proc/net/route, with the address as a little-endian number
path=($net/none)
print -l $'Iface\tDestination\tGateway\tFlags' $'wlan0\t0001A8C0\t00000000\t0001' $'wlan0\t00000000\t0101A8C0\t0003' > $_SYSTEM_ROOT/proc/net/route
assert_out wlan0 get_active_interface
assert_out 192.168.1.1 get_gateway
assert_fail get_open_ports
assert_fail get_wifi_ssid

## The host name
assert_eq "$(HOST=mac.example.com; get_hostname)" mac "get_hostname"
assert_eq "$(HOST=mac.local; get_fqdn)" mac.local "get_fqdn without an answer of hostname"
_stub $net/linux/hostname 'echo host.example.com'
path=($net/linux)
assert_out host.example.com get_fqdn

## Ports: a local listener on a port chosen by trial, and a closed one. Each check has
## its own listener: a connection that nobody accepts fills the queue of ztcp
path=($real_path)
local -i port=47112 listener=0
# Usage: _listen   Sets port and listener
_listen() {
    while (( ++port < 47200 )); do
        ztcp -l $port 2>/dev/null && { listener=$REPLY; return 0 }
    done
    return 1
}
_listen
assert_ok is_port_open 127.0.0.1 $port 1
ztcp -c $listener
_listen
assert_ok wait_for_port 127.0.0.1 $port 2
ztcp -c $listener
assert_fail is_port_open 127.0.0.1 $port 1
assert_fail wait_for_port 127.0.0.1 $port 1
unfunction _listen
# From here on no connection is made
_tcp_probe() { [[ "$1 $2" == ("1.1.1.1 53"|"host 22"|"host 443") ]] }
assert_ok is_online
assert_rc 2 is_online 0
assert_ok scan_ports host
local -a open=(${(M)${(f)"$(scan_ports host)"}:#*OPEN*})
assert_eq "${#open}:${(j: :)open}" "2:Port 22: OPEN Port 443: OPEN" "scan_ports"
assert_fail scan_ports other
assert_ok eval '[[ $(scan_ports other) == *"None of the common ports is open." ]]'

## HTTP and downloads
_stub $net/linux/curl 'echo "curl $*" >> '$net/log'
case "$*" in *http_code*) echo "$CODE" | tr -d "\n" ;; *) test -z "$FAIL" ;; esac'
_stub $net/linux/wget 'echo "wget $*" >> '$net/log
path=($net/linux $real_path)
rehash
assert_eq "$(export CODE=404; http_status https://example.com)" 404 "http_status"
assert_eq "$(export CODE=000; http_status https://example.com; print $status)" 1 "http_status without a connection"
assert_ok download https://example.com/f "$net/a file"
assert_ok eval '[[ $(tail -1 $net/log) == "curl"*"-o $net/a file -- https://example.com/f" ]]'
assert_eq "$(export FAIL=1; download https://example.com/f $net/f; print $status)" 1 "download fails"
rm $net/linux/curl
path=($net/linux)
rehash
assert_rc 127 http_status https://example.com
path=($net/none)
rehash
assert_rc 127 download https://example.com/f $net/f

## flush_dns asks only the tool of the system
_stub $net/none/sudo 'echo "$*"'
OSTYPE=darwin27.0
assert_ok eval '[[ $(flush_dns) == *"dscacheutil -flushcache"*"killall -HUP mDNSResponder"* ]]'
OSTYPE=linux-gnu
assert_fail flush_dns
_stub $net/none/resolvectl ''
assert_ok eval '[[ $(flush_dns) == *"resolvectl flush-caches"* ]]'
_stub $net/none/sudo 'exit 1'
assert_fail flush_dns
assert_ok eval '[[ $(flush_dns 2>&1) == *"Failed to flush"* ]]'
path=($real_path)
_SYSTEM_ROOT=""
unfunction _stub
rm -rf -- $net

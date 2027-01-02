#!/bin/zsh
# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Shell files tracking - keep at the top
zfile_track_start ${0:A}

##
# Network functions: connectivity checks, interface and address info,
# validation and small utilities (url_encode/url_decode live in strings.zsh)
# Depends on: system.zsh (is_macos, is_linux), print.zsh (output),
#             fn.zsh (_FN_TYPES regex patterns, single source for validation),
#             varia.zsh (race_first for get_public_ip),
#             getent (Linux) or dscacheutil (macOS) for get_host_ip,
#             zsh/net/tcp (ztcp), zsh/zselect
# TCP checks use a timeout (default ZSH_NET_TIMEOUT=2 seconds), because ztcp
# itself has none and may hang on filtered ports.
##

# Default timeout in seconds for TCP checks
: ${ZSH_NET_TIMEOUT:=2}

## Internal helpers

# Try a TCP connection with a timeout (internal)
# ztcp runs in a background subshell; the parent polls it with zselect.
# Usage: _tcp_probe <host> <port> [timeout_seconds]
# Returns: 0 connected, 1 refused or timed out
_tcp_probe() {
    setopt localoptions nomonitor nonotify
    local host=$1 port=$2
    local -i timeout_cs=$(( ${3:-$ZSH_NET_TIMEOUT} * 100 )) waited=0
    ( ztcp "$host" "$port" 2>/dev/null && ztcp -c $REPLY ) &
    local -i pid=$!
    while (( waited < timeout_cs )); do
        if ! kill -0 $pid 2>/dev/null; then
            wait $pid
            return
        fi
        zselect -t 5
        (( waited += 5 ))
    done
    kill $pid 2>/dev/null
    wait $pid 2>/dev/null
    return 1
}

## Connectivity checks

# Check if network is connected (a default route exists)
# Usage: is_connected
# Returns: 0 true, 1 false, 2 invalid usage
is_connected() {
    (( ARGC == 0 )) || return 2
    get_active_interface >/dev/null
}

# Check if internet is reachable (TCP check to Cloudflare DNS 1.1.1.1:53)
# Usage: is_online [timeout_seconds]
# Returns: 0 true, 1 false, 2 invalid usage
is_online() {
    (( ARGC <= 1 )) || return 2
    [[ -z $1 || $1 == <1-> ]] || return 2
    _tcp_probe 1.1.1.1 53 $1
}

# Check if a TCP port is open
# Usage: is_port_open <host> <port> [timeout_seconds]
# Example: is_port_open localhost 80
# Returns: 0 open, 1 closed or timed out, 2 invalid usage
is_port_open() {
    (( ARGC >= 2 && ARGC <= 3 )) || return 2
    [[ $2 == <1-65535> && ( -z $3 || $3 == <1-> ) ]] || return 2
    _tcp_probe "$1" "$2" $3
}

# Wait until a TCP port becomes open
# Usage: wait_for_port <host> <port> [timeout_seconds]   (default: 30)
# Example: wait_for_port localhost 5432 60 && psql ...
# Returns: 0 port open, 1 timed out, 2 invalid usage
wait_for_port() {
    (( ARGC >= 2 && ARGC <= 3 )) || { _lib_usage "wait_for_port <host> <port> [timeout]"; return }
    [[ $2 == <1-65535> && ( -z $3 || $3 == <1-> ) ]] || return 2
    local -i deadline=$(( EPOCHSECONDS + ${3:-30} ))
    while (( EPOCHSECONDS < deadline )); do
        _tcp_probe "$1" "$2" 1 && return 0
        zselect -t 50
    done
    return 1
}

## Host and interface info

# Get hostname (short)
# Usage: get_hostname
# Output: e.g. "macbook" (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_hostname() {
    (( ARGC == 0 )) || return 2
    REPLY=${HOST%%.*}
    print -r -- "$REPLY"
}

# Get fully qualified domain name
# Usage: get_fqdn
# Output: e.g. "macbook.local" or "server.example.com" (stdout); also sets REPLY
# Returns: 0 success, 2 invalid usage
get_fqdn() {
    (( ARGC == 0 )) || return 2
    # macOS/BSD hostname -f may fail; fall back to $HOST
    REPLY=$(command hostname -f 2>/dev/null)
    [[ -n $REPLY ]] || REPLY=$HOST
    print -r -- "$REPLY"
}

# Resolve a host name to an IP address with the system resolver
# This is the getaddrinfo answer that openssl, curl and browsers use: getent
# on Linux, dscacheutil on macOS. It can differ from dig and host, which ask
# a DNS server directly and only for the given record type: under split DNS
# a CNAME returned for AAAA makes the system resolver follow it, also for A.
# IPv4 is preferred; an IP address is returned unchanged.
# Usage: get_host_ip <host>
# Example: get_host_ip localhost -> 127.0.0.1
# Output: IP address (stdout); also sets REPLY
# Returns: 0 success, 1 not resolved, 2 invalid usage
get_host_ip() {
    (( ARGC == 1 )) && [[ -n $1 ]] || return 2
    REPLY=""
    local -a lines v4 v6
    if is_valid_ip "$1" || is_valid_ipv6 "$1"; then
        REPLY=$1
    elif (( ${+commands[getent]} )); then
        lines=(${(f)"$(getent ahostsv4 "$1" 2>/dev/null)"})
        (( ${#lines} )) || lines=(${(f)"$(getent ahosts "$1" 2>/dev/null)"})
        REPLY=${lines[1]%%[[:space:]]*}
    elif (( ${+commands[dscacheutil]} )); then
        lines=(${(f)"$(dscacheutil -q host -a name "$1" 2>/dev/null)"})
        v4=(${${(M)lines:#ip_address: *}#ip_address: })
        v6=(${${(M)lines:#ipv6_address: *}#ipv6_address: })
        REPLY=${v4[1]:-$v6[1]}
    fi
    [[ -n $REPLY ]] || return 1
    print -r -- "$REPLY"
}

# Get active (default route) network interface
# Usage: get_active_interface
# Output: e.g. "en0" or "eth0" (stdout); also sets REPLY
# Returns: 0 success, 1 no default route, 2 invalid usage
get_active_interface() {
    (( ARGC == 0 )) || return 2
    REPLY=""
    if is_macos; then
        local route_info
        route_info=$(command route -n get default 2>/dev/null)
        [[ $route_info =~ 'interface: ([^[:space:]]+)' ]] && REPLY=$match[1]
    elif (( ${+commands[ip]} )); then
        # "default via X dev Y ..." -> word after "dev"
        local -a parts=($(command ip -4 route show default 2>/dev/null))
        local -i idx=${parts[(i)dev]}
        (( idx < ${#parts} )) && REPLY=$parts[idx+1]
    elif [[ -r $_SYSTEM_ROOT/proc/net/route ]]; then
        # Destination 00000000 marks the default route
        local line
        for line in "${(@f)$(<$_SYSTEM_ROOT/proc/net/route)}"; do
            [[ ${line[(w)2]} == 00000000 ]] && { REPLY=${line[(w)1]}; break }
        done
    fi
    [[ -n $REPLY ]] || return 1
    print -r -- "$REPLY"
}

# Get list of network interfaces
# Usage: get_interfaces
# Output: interface names, one per line (stdout); also sets reply
# Returns: 0 success, 2 invalid usage
get_interfaces() {
    (( ARGC == 0 )) || return 2
    if [[ -d $_SYSTEM_ROOT/sys/class/net ]]; then
        reply=($_SYSTEM_ROOT/sys/class/net/*(N:t))
    else
        reply=(${(s: :)"$(command ifconfig -l 2>/dev/null)"})
    fi
    print -rl -- $reply
}

# Get MAC address of an interface
# Usage: get_mac_address <interface>
# Output: e.g. "aa:bb:cc:dd:ee:ff" (stdout); also sets REPLY
# Returns: 0 success, 1 unknown interface, 2 invalid usage
get_mac_address() {
    (( ARGC == 1 )) || return 2
    REPLY=""
    if [[ -r $_SYSTEM_ROOT/sys/class/net/$1/address ]]; then
        # Linux: read sysfs directly (no fork)
        REPLY=$(<$_SYSTEM_ROOT/sys/class/net/$1/address)
    elif is_macos; then
        local -a words=(${=$(command ifconfig "$1" 2>/dev/null)})
        local -i idx=${words[(i)ether]}
        (( idx < ${#words} )) && REPLY=$words[idx+1]
    fi
    [[ -n $REPLY ]] || return 1
    print -r -- "$REPLY"
}

# Get all local IP addresses (LAN) of an interface
# Without an interface, the active (default route) one is used. Loopback,
# link-local (fe80::) and temporary IPv6 addresses are skipped.
# Usage: get_local_ips [-6] [interface]
# Output: addresses, one per line (stdout); also sets reply
# Returns: 0 success, 1 none found, 2 invalid usage
get_local_ips() {
    local -a v6
    zparseopts -D -F -- 6=v6 2>/dev/null || return 2
    (( ARGC <= 1 )) || return 2
    local iface=$1 family=inet ver=4 line
    local -a words
    (( ${#v6} )) && family=inet6 ver=6
    reply=()
    [[ -n $iface ]] || { get_active_interface >/dev/null && iface=$REPLY }

    if is_macos; then
        # "inet 192.168.1.10 netmask ..." or "inet6 fe80::1%en0 prefixlen ..."
        for line in "${(@f)$(command ifconfig "${iface:-en0}" 2>/dev/null)}"; do
            words=(${=line})
            [[ $words[1] == $family && $line != *temporary* ]] && reply+=(${words[2]%%\%*})
        done
    elif (( ${+commands[ip]} )); then
        # An array, because ${iface:+dev $iface} would be one word "dev eth0"
        local -a dev=()
        [[ -n $iface ]] && dev=(dev $iface)
        # One line per address: "2: eth0    inet 192.168.1.10/24 brd ..."
        for line in "${(@f)$(command ip -$ver -o addr show $dev scope global 2>/dev/null)}"; do
            words=(${=line})
            local -i idx=${words[(i)$family]}
            (( idx < ${#words} )) && [[ $line != *temporary* ]] && reply+=(${words[idx+1]%%/*})
        done
    elif (( ver == 4 )) && [[ -z $iface ]] && (( ${+commands[hostname]} )); then
        # Without ip, hostname -I lists the addresses of all interfaces
        for line in ${=$(command hostname -I 2>/dev/null)}; do
            is_valid_ip $line && reply+=($line)
        done
    fi
    reply=(${${reply:#fe80:*}:#127.*})
    (( ${#reply} )) || return 1
    print -rl -- $reply
}

# Get local IPv4 address (LAN), the first one of get_local_ips
# Usage: get_local_ip [interface]
# Output: IP address (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_local_ip() {
    (( ARGC <= 1 )) || return 2
    REPLY=""
    get_local_ips "$@" >/dev/null || return
    REPLY=$reply[1]
    print -r -- "$REPLY"
}

# Get local global-scope IPv6 address, the first one of get_local_ips -6
# Usage: get_local_ip6 [interface]
# Output: IPv6 address (stdout); also sets REPLY
# Returns: 0 success, 1 not found, 2 invalid usage
get_local_ip6() {
    (( ARGC <= 1 )) || return 2
    REPLY=""
    get_local_ips -6 "$@" >/dev/null || return
    REPLY=$reply[1]
    print -r -- "$REPLY"
}

# Extract a public IP address from one line of a service answer (internal)
# DNS TXT answers are quoted, and some HTTP services answer with text such as
# "IP Address: 1.2.3.4", so quotes are removed and the last word is checked.
# Usage: _public_ip_parse <4|6> <line>
# Output: sets REPLY to the address
# Returns: 0 valid address, 1 otherwise, 2 invalid usage
_public_ip_parse() {
    (( ARGC == 2 )) || return 2
    local -a words=(${=${2//[\"$'\r']/}})
    REPLY=${words[-1]:-}
    if (( $1 == 6 )); then
        is_valid_ipv6 "$REPLY"
    else
        is_valid_ip "$REPLY"
    fi
}

# race_first filter for IPv4 answers in get_public_ip (internal)
# Usage: _public_ip_filter4 <line>
# Returns: 0 valid address (in REPLY), 1 otherwise
_public_ip_filter4() { _public_ip_parse 4 "$1" }

# race_first filter for IPv6 answers in get_public_ip (internal)
# Usage: _public_ip_filter6 <line>
# Returns: 0 valid address (in REPLY), 1 otherwise
_public_ip_filter6() { _public_ip_parse 6 "$1" }

# Get public IP address (WAN), asking DNS and HTTP services in parallel
# All services are queried at once with race_first: the first valid answer
# wins and the other queries are cancelled, so a dead service costs nothing.
# DNS needs dig; HTTP uses curl, or wget when curl is missing.
# Usage: get_public_ip [-6] [-t seconds]
# Output: IP address (stdout); also sets REPLY, and reply=(address service)
# Returns: 0 success, 1 no answer within the timeout (default ZSH_NET_TIMEOUT),
#          2 invalid usage, 127 neither dig, curl nor wget is installed
get_public_ip() {
    local -A o
    zparseopts -D -A o 6 t: || return 2
    (( ARGC == 0 )) || return 2
    local t=${o[-t]:-$ZSH_NET_TIMEOUT} v=4
    [[ $t == (<->|<->.<->|.<->) ]] && (( t > 0 )) || return 2
    (( ${+o[-6]} )) && v=6
    # dig accepts only whole seconds
    local -i dig_time=$(( t < 1 ? 1 : int(t) ))

    local -a dns http
    if (( v == 4 )); then
        dns=(
            "Cloudflare (DNS)|TXT CH whoami.cloudflare @1.1.1.1"
            "Google (DNS)|TXT o-o.myaddr.l.google.com @ns1.google.com"
            "Akamai (DNS)|whoami.akamai.net @ns1-1.akamaitech.net"
            "OpenDNS (DNS)|myip.opendns.com @resolver1.opendns.com"
        )
        http=(
            icanhazip.com ifconfig.me/ip ipinfo.io/ip api.ipify.org
            ipcomet.com/api/ip checkip.amazonaws.com ifconfig.co
            ipecho.net/plain ip.me api.getpublicip.com/ip
        )
    else
        dns=(
            "Cloudflare (DNS)|TXT CH whoami.cloudflare @2606:4700:4700::1111"
            "Google (DNS)|TXT o-o.myaddr.l.google.com @ns1.google.com"
            "OpenDNS (DNS)|AAAA myip.opendns.com @resolver1.opendns.com"
        )
        http=(icanhazip.com ifconfig.me/ip api6.ipify.org ifconfig.co)
    fi

    local -a services
    local entry url
    if (( ${+commands[dig]} )); then
        for entry in $dns; do
            services+=("${entry%%|*}|dig +short +time=$dig_time +tries=1 -$v ${entry#*|}")
        done
    fi
    for url in $http; do
        if (( ${+commands[curl]} )); then
            services+=("${url%%/*}|curl -$v -fsS -m $t https://$url")
        elif (( ${+commands[wget]} )); then
            services+=("${url%%/*}|wget -$v -qO- -T $t --tries=1 https://$url")
        fi
    done
    (( ${#services} )) || { REPLY=""; reply=(); return 127 }

    race_first -t $t -f _public_ip_filter$v $services
}

# Get default gateway IP
# Usage: get_gateway
# Output: gateway IP (stdout); also sets REPLY
# Returns: 0 success, 1 no default route or it has no gateway, 2 invalid usage
get_gateway() {
    (( ARGC == 0 )) || return 2
    REPLY=""
    if is_macos; then
        local out
        out=$(command route -n get default 2>/dev/null)
        [[ $out =~ 'gateway: ([^[:space:]]+)' ]] && REPLY=$match[1]
    elif (( ${+commands[ip]} )); then
        # The first route only, as in get_active_interface: a later one can have a gateway
        # of another interface. -o keeps the "nexthop" lines of a multipath route in it
        local -a routes=("${(@f)$(command ip -o -4 route show default 2>/dev/null)}")
        local -a parts=(${=routes[1]})
        local -i idx=${parts[(i)via]}
        (( idx < ${#parts} )) && REPLY=$parts[idx+1]
    elif [[ -r $_SYSTEM_ROOT/proc/net/route ]]; then
        # Gateway is a little-endian hex number, e.g. 0101A8C0 = 192.168.1.1
        local line hex
        for line in "${(@f)$(<$_SYSTEM_ROOT/proc/net/route)}"; do
            [[ ${line[(w)2]} == 00000000 ]] || continue
            hex=${line[(w)3]}
            (( 16#$hex )) && REPLY="$(( 16#${hex[7,8]} )).$(( 16#${hex[5,6]} )).$(( 16#${hex[3,4]} )).$(( 16#${hex[1,2]} ))"
            break
        done
    fi
    [[ -n $REPLY ]] || return 1
    print -r -- "$REPLY"
}

# Get DNS servers
# With systemd-resolved, /etc/resolv.conf points to the 127.0.0.53 stub,
# so resolvectl is asked for the real upstream servers.
# Usage: get_dns_servers
# Output: DNS server IPs, one per line (stdout); also sets reply
# Returns: 0 success, 1 none found, 2 invalid usage
get_dns_servers() {
    (( ARGC == 0 )) || return 2
    reply=()
    local line key value
    if is_macos; then
        for line in "${(@f)$(command scutil --dns 2>/dev/null)}"; do
            [[ $line == *nameserver\[* ]] && reply+=("${line##* : }")
        done
    else
        if [[ -r $_SYSTEM_ROOT/etc/resolv.conf ]]; then
            while read -r key value; do
                [[ $key == nameserver ]] && reply+=("$value")
            done < $_SYSTEM_ROOT/etc/resolv.conf
        fi
        if [[ ${reply[*]} == 127.0.0.53 ]] && (( ${+commands[resolvectl]} )); then
            reply=()
            for line in "${(@f)$(command resolvectl dns 2>/dev/null)}"; do
                # "Global: 1.1.1.1" or "Link 2 (eth0): 192.168.1.1 1.1.1.1"
                [[ $line == *": "* ]] && reply+=(${=line#*: })
            done
        fi
    fi
    reply=(${(u)reply})
    (( ${#reply} )) || return 1
    print -rl -- $reply
}

# Get current Wi-Fi SSID
# Usage: get_wifi_ssid [interface]   (default: the active one)
# Output: SSID (stdout); also sets REPLY
# Returns: 0 success, 1 not available, 2 invalid usage
get_wifi_ssid() {
    (( ARGC <= 1 )) || return 2
    local iface=$1
    REPLY=""
    if is_macos; then
        [[ -n $iface ]] || iface=$(get_active_interface) || iface=en0
        local line
        for line in "${(@f)$(command ipconfig getsummary "$iface" 2>/dev/null)}"; do
            [[ $line == *" SSID : "* ]] && { REPLY=${line#* : }; break }
        done
        if [[ -z $REPLY || $REPLY == *[Rr]edacted* ]]; then
            REPLY=""
            printe "Could not retrieve SSID (result empty or redacted)."
            # Not to stdout, which is the SSID
            printi "Try running: sudo ipconfig sethidewifiinfo 0" >&2
            return 1
        fi
    elif (( ${+commands[iwgetid]} )); then
        REPLY=$(command iwgetid -r $iface 2>/dev/null)
    elif (( ${+commands[nmcli]} )); then
        local line
        local -a ifname=(${iface:+ifname} $iface)
        for line in "${(@f)$(command nmcli -t -f active,ssid dev wifi list $ifname 2>/dev/null)}"; do
            [[ $line == yes:* ]] || continue
            # nmcli -t writes ":" and "\" with a backslash before them
            REPLY=${${${line#yes:}//\\:/:}//\\\\/\\}
            break
        done
    fi
    [[ -n $REPLY ]] || return 1
    print -r -- "$REPLY"
}

# List TCP ports listening on this system
# Runs without sudo, so process names of other users' sockets may be missing.
# Usage: get_open_ports
# Output: "PORT: COMMAND (PID)" lines, sorted by port (stdout); also sets reply
# Returns: 0 success, 1 no tool available, 2 invalid usage
get_open_ports() {
    (( ARGC == 0 )) || return 2
    reply=()
    local line addr port proc pid
    local -a fields
    if (( ${+commands[ss]} )); then
        # ss -ltnpH: State Recv-Q Send-Q Local:Port Peer:Port Process
        for line in "${(@f)$(command ss -ltnpH 2>/dev/null)}"; do
            [[ -n $line ]] || continue
            fields=(${=line})
            addr=${fields[4]}
            port=${addr##*:}          # works for [::1]:8080 and 0.0.0.0:22
            proc="?" pid="?"
            [[ $line =~ 'users:\(\("([^"]+)",pid=([0-9]+)' ]] && { proc=$match[1]; pid=$match[2] }
            reply+=("$port: $proc ($pid)")
        done
    elif (( ${+commands[lsof]} )); then
        # lsof: COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME (LISTEN)
        local -a lines=("${(@f)$(command lsof -iTCP -sTCP:LISTEN -n -P 2>/dev/null)}")
        for line in "${(@)lines[2,-1]}"; do
            [[ -n $line ]] || continue
            fields=(${=line})
            addr=${fields[-2]}
            reply+=("${addr##*:}: ${fields[1]} (${fields[2]})")
        done
    else
        return 1
    fi
    # (n) numeric sort, (u) unique
    reply=(${(nu)reply})
    (( ${#reply} )) && print -rl -- $reply
    return 0
}

## Validation

# Check if string is a valid IPv4 address
# Usage: is_valid_ip <string>
# Returns: 0 valid, 1 invalid, 2 invalid usage
is_valid_ip() {
    (( ARGC == 1 )) || return 2
    [[ $1 =~ ${_FN_TYPES[ipv4]} ]]
}

# Check if string is a valid IPv6 address
# Usage: is_valid_ipv6 <string>
# Returns: 0 valid, 1 invalid, 2 invalid usage
is_valid_ipv6() {
    (( ARGC == 1 )) || return 2
    [[ $1 =~ ${_FN_TYPES[ipv6]} ]]
}

# Check if string is a valid domain name
# Usage: is_valid_domain <string>
# Returns: 0 valid, 1 invalid, 2 invalid usage
is_valid_domain() {
    (( ARGC == 1 )) || return 2
    [[ $1 =~ ${_FN_TYPES[domain]} ]]
}
# Alias: is_domain_valid (old name)
functions[is_domain_valid]=$functions[is_valid_domain]

# Check if string is a valid URL (http, https, ftp, ftps)
# Usage: is_valid_url <string>
# Example: is_valid_url "https://example.com:8080/path"
# Returns: 0 valid, 1 invalid, 2 invalid usage
is_valid_url() {
    (( ARGC == 1 )) || return 2
    local scheme='(https?|ftps?)'
    # A name or an IPv4 address with an optional user, or an IPv6 address in brackets
    local host='([-a-zA-Z0-9@:%._+~#=]+|[[][0-9a-fA-F:.]+[]])'
    local port='(:[0-9]+)?'
    # All characters that RFC 3986 allows there without encoding
    local resource="([/?#][-a-zA-Z0-9@:%_+.~#?&/=!\$'()*,;]*)?"
    [[ $1 =~ ^$scheme://$host$port$resource$ ]]
}
# Alias: is_url_valid (old name)
functions[is_url_valid]=$functions[is_valid_url]

# Check if a host name matches a certificate name (a SAN entry or CN)
# Follows RFC 6125: case-insensitive, a trailing dot is ignored, and a
# wildcard is allowed only as the whole leftmost label, where it matches
# exactly one label, so *.example.com matches neither example.com nor a.b.example.com
# Usage: is_cert_name_match <host> <name>
# Example: is_cert_name_match www.example.com '*.example.com'
# Returns: 0 match, 1 no match, 2 invalid usage
is_cert_name_match() {
    (( ARGC == 2 )) || return 2
    local host=${(L)1%.} name=${(L)2%.}
    [[ -n $host && -n $name ]] || return 1
    if [[ $name == \*.* ]]; then
        # Unquoted $rest on the right of == would be a pattern; here it is literal
        local rest=${name#\*.}
        [[ $host == *."$rest" ]] || return 1
        local label=${host%."$rest"}
        [[ -n $label && $label != *.* ]]
    else
        [[ $host == "$name" ]]
    fi
}

## Utilities

# Get HTTP status code of a URL (GET request, follows redirects)
# Usage: http_status <url> [timeout_seconds]   (default: 10)
# Output: status code, e.g. 200 (stdout); also sets REPLY
# Returns: 0 success, 1 request failed, 2 invalid usage, 127 curl not found
http_status() {
    (( ARGC >= 1 && ARGC <= 2 )) || return 2
    (( ${+commands[curl]} )) || return 127
    REPLY=$(command curl -sL -o /dev/null -m ${2:-10} -w '%{http_code}' -- "$1" 2>/dev/null)
    [[ $REPLY == <1-> ]] || { REPLY=""; return 1 }
    print -r -- "$REPLY"
}

# Download a file with a progress bar
# Usage: download <url> <output_file>
# Returns: 0 success, 1 failure, 2 invalid usage, 127 no download tool
download() {
    (( ARGC == 2 )) || { _lib_usage "download <url> <output_file>"; return }
    if (( ${+commands[curl]} )); then
        command curl -fL -# -o "$2" -- "$1"
    elif (( ${+commands[wget]} )); then
        command wget -q --show-progress -O "$2" -- "$1"
    else
        printe "No download tool found (curl or wget)."
        return 127
    fi
}

# Get the file name to save a downloaded URL under
# The name from the server comes first; it is untrusted, so directories and
# leading dots are removed from it
# Usage: get_url_filename <url> [content_disposition_header_value]
# Example: get_url_filename "https://example.com/a%20b.png?w=800" -> a b.png
# Output: file name (stdout); also sets REPLY
# Returns: 0 success, 1 the URL has no file name, 2 invalid usage
get_url_filename() {
    (( ARGC >= 1 && ARGC <= 2 )) || return 2
    setopt localoptions extendedglob
    local disposition=${2:-} name="" encoded=""
    local -a match mbegin mend
    local key='(|*[;[:space:]])filename' eq='[[:space:]]#=[[:space:]]#'

    # The filename* form carries non-ASCII names and wins over filename
    if [[ $disposition == (#bi)${~key}\*${~eq}utf-8\'[^\']#\'([^\;[:space:]]##)* ]]; then
        encoded=$match[2]
    elif [[ $disposition == (#bi)${~key}${~eq}\"([^\"]##)\"* ||
            $disposition == (#bi)${~key}${~eq}([^\"\;[:space:]]##)* ]]; then
        name=$match[2]
    fi
    if [[ -n $encoded ]]; then
        # In a file name "+" is not a space
        url_decode "${encoded//+/%2B}" >/dev/null
        name=$REPLY
    fi
    name=${${${name##*[/\\]}//[[:cntrl:]]/}##.#}

    if [[ -z $name ]]; then
        # A slash after "?" or "#" does not belong to the path
        name=${${1%%\#*}%%\?*}
        name=${name#*://}
        [[ $name == */* ]] && name=${name##*/} || name=""
        url_decode "${name//+/%2B}" >/dev/null
        name=${${REPLY##*/}//[[:cntrl:]]/}
        [[ $name == (.|..) ]] && name=""
    fi
    REPLY=$name
    [[ -n $name ]] || return 1
    print -r -- "$REPLY"
}

# Scan common TCP ports on a host (one after another, each for at most 1 second)
# Usage: scan_ports <host>
# Output: open ports (stdout)
# Returns: 0 at least one port open, 1 none open, 2 invalid usage
scan_ports() {
    (( ARGC == 1 )) || { _lib_usage "scan_ports <host>"; return }
    local host=$1 port
    local -i found=0
    local -a common_ports=(21 22 23 25 53 80 443 3000 3306 5432 8000 8080)
    printi "Scanning $host..."
    for port in $common_ports; do
        if _tcp_probe "$host" $port 1; then
            printc -r -- "Port $port: ${g}OPEN${x}"
            (( found++ ))
        fi
    done
    (( found )) && return 0
    printi "None of the common ports is open."
    return 1
}

# Flush the DNS cache (requires sudo)
# Usage: flush_dns
# Returns: 0 success, 1 failure, 2 invalid usage
flush_dns() {
    (( ARGC == 0 )) || return 2
    if is_macos; then
        sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder || {
            printe "Failed to flush macOS DNS cache."
            return 1
        }
        prints "macOS DNS cache flushed."
    elif (( ${+commands[resolvectl]} )); then
        sudo resolvectl flush-caches || {
            printe "Failed to flush the systemd-resolved cache."
            return 1
        }
        prints "systemd-resolved cache flushed."
    else
        printe "No known DNS flush method found for this system."
        return 1
    fi
}

# Shell files tracking - keep at the end
zfile_track_end ${0:A}

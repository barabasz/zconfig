# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/sslinfo; certificates are made here and served by a
# local openssl s_server, so no network is needed

fpath=($REPO_DIR/functions $fpath)
autoload -Uz sslinfo

local tmp=$(mktemp -d)
local out
local -a ol
local -i rc port server_pid=0

# Plain icons, so the expected lines are readable
typeset -g ICO_OK=OK ICO_WARN=WARN ICO_ERROR=ERR

# Run sslinfo; set out, its lines in ol, and rc
_ssl_run() {
    out=$(sslinfo "$@" 2>&1)
    rc=$status
    ol=("${(@f)out}")
}

# Free local port: random, then checked to be closed
_ssl_port() {
    local -i p
    repeat 20; do
        p=$(( 20000 + RANDOM % 20000 ))
        is_port_open 127.0.0.1 $p 1 || { REPLY=$p; return 0 }
    done
    return 1
}

# Serve a certificate on a new port; set port and server_pid
# Usage: _ssl_serve <cert> <key> [chain]
_ssl_serve() {
    _ssl_port || return 1
    port=$REPLY
    local -a cmd=(openssl s_server -accept $port -cert $1 -key $2 -www -quiet)
    [[ -n ${3:-} ]] && cmd+=(-cert_chain $3)
    $cmd </dev/null >/dev/null 2>&1 &
    server_pid=$!
    wait_for_port 127.0.0.1 $port 10
}

_ssl_stop() {
    (( server_pid )) && { kill $server_pid 2>/dev/null; wait $server_pid 2>/dev/null }
    server_pid=0
}

# Request config, portable to OpenSSL 1.1, 3.x and LibreSSL (no -addext)
print -r -- "[req]
distinguished_name = dn
prompt = no
[dn]
CN = localhost
[leaf]
subjectAltName = DNS:localhost
basicConstraints = CA:FALSE
[ca]
basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign" > $tmp/req.cnf

## Certificates: a self-signed one valid 5 days, and a CA with a leaf valid 60 days
openssl req -x509 -newkey rsa:2048 -nodes -days 5 -config $tmp/req.cnf -extensions leaf \
    -keyout $tmp/self.key -out $tmp/self.pem >/dev/null 2>&1
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 400 \
    -config $tmp/req.cnf -extensions ca -subj "/CN=zconfig Test Root" \
    -keyout $tmp/ca.key -out $tmp/ca.pem >/dev/null 2>&1
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -config $tmp/req.cnf \
    -keyout $tmp/leaf.key -out $tmp/leaf.csr >/dev/null 2>&1
openssl x509 -req -in $tmp/leaf.csr -CA $tmp/ca.pem -CAkey $tmp/ca.key -CAcreateserial \
    -days 60 -extfile $tmp/req.cnf -extensions leaf -out $tmp/leaf.pem >/dev/null 2>&1
assert_ok test -s $tmp/self.pem
assert_ok test -s $tmp/leaf.pem

## File mode: summary without connection, verification or host name check
_ssl_run -F $tmp/leaf.pem
assert_eq $rc 0 "file: valid 60 days is OK"
assert_eq "${(@M)ol:#Key*}" "Key      EC P-256" "file: EC key and curve"
assert_eq "${(@M)ol:#SAN*}" "SAN      localhost" "file: SAN without DNS: prefix"
# 59 or 60, depending on the seconds between signing and reading
assert_eq "${#${(@M)ol:#Expires  OK  in <59-60> days}}" 1 "file: days left"
assert_eq "${#${(@M)ol:#Verify*}}" 0 "file: no verification line"
assert_eq "${${(@M)ol:#Chain*}}" "Chain    0  localhost" "file: chain entry"

_ssl_run -F $tmp/self.pem
assert_eq $rc 4 "file: expires within 30 days returns 4"
assert_eq "${(@M)ol:#Key*}" "Key      RSA 2048" "file: RSA key size"
assert_eq "${#${(@M)ol:#*Leaf certificate is self-signed*}}" 1 "file: self-signed warning"

assert_rc 1 sslinfo -F $tmp/missing.pem
print "not a certificate" > $tmp/bad.pem
assert_rc 1 sslinfo -F $tmp/bad.pem
assert_rc 2 sslinfo -F $tmp/leaf.pem localhost
assert_rc 2 sslinfo -C $tmp/ca.pem -F $tmp/leaf.pem
assert_rc 2 sslinfo -C $tmp/missing.pem -F $tmp/missing.pem
assert_rc 1 sslinfo -C $tmp/missing.pem localhost

## --warn moves the threshold of code 4
assert_rc 0 sslinfo -w 3 -F $tmp/self.pem
assert_rc 4 sslinfo -w 90 -F $tmp/leaf.pem
assert_rc 2 sslinfo -w 0 -F $tmp/leaf.pem

## DER file is detected and read
openssl x509 -in $tmp/leaf.pem -outform DER -out $tmp/leaf.der 2>/dev/null
_ssl_run -F $tmp/leaf.der
assert_eq $rc 0 "der: valid certificate is OK"
assert_eq "${(@M)ol:#*\(DER\)}" "$tmp/leaf.der  (DER)" "der: format in the header"
assert_eq "${(@M)ol:#Key*}" "Key      EC P-256" "der: key read"

## Bundles: order, damaged lines and blocks
cat $tmp/leaf.pem $tmp/ca.pem > $tmp/bundle.pem
_ssl_run -F $tmp/bundle.pem
assert_eq $rc 0 "bundle: leaf and CA read"
assert_eq "${#${(@M)ol:#Chain    0  localhost}}" 1 "bundle: leaf first"
assert_eq "${#${(@M)ol:#*Wrong order*}}" 0 "bundle: leaf then CA is in order"
cat $tmp/ca.pem $tmp/leaf.pem > $tmp/reversed.pem
_ssl_run -F $tmp/reversed.pem
assert_eq "${#${(@M)ol:#*Wrong order: \#0 is not issued by \#1*}}" 1 "bundle: reversed order warning"
# Line numbers from a pager in front of one copy: that copy is skipped, not half-read
print -rl -- "${(@)${(@f)$(cat $tmp/ca.pem)}/#/   1 '|' }" "$(cat $tmp/leaf.pem)" > $tmp/damaged.pem
_ssl_run -F $tmp/damaged.pem
assert_eq $rc 1 "damaged: returns 1"
assert_eq "${#${(@M)ol:#*1 damaged BEGIN CERTIFICATE line*}}" 1 "damaged: skipped line reported"
# Broken base64 inside valid markers
print -rl -- "-----BEGIN CERTIFICATE-----" "AAAAnotbase64!!" "-----END CERTIFICATE-----" > $tmp/broken.pem
_ssl_run -F $tmp/broken.pem
assert_eq $rc 1 "broken block: returns 1"
assert_eq "${#${(@M)ol:#*unreadable certificate*}}" 1 "broken block: reported"

## Weak parameters are warnings only
openssl req -x509 -newkey rsa:1024 -sha1 -nodes -days 100 -subj /CN=weak \
    -keyout $tmp/weak.key -out $tmp/weak.pem >/dev/null 2>&1
_ssl_run -F $tmp/weak.pem
assert_eq $rc 0 "weak: no change of the exit code"
assert_eq "${(@M)ol:#Key*}" "Key      WARN  RSA 1024 (below 2048 bits)" "weak: small RSA key"
assert_eq "${(@M)ol:#Sign*}" "Sign     WARN  sha1WithRSAEncryption (weak signature)" "weak: SHA-1 signature"

## Single-field modes read the same certificate
assert_eq "$(sslinfo -A -F $tmp/leaf.pem)" "DNS:localhost" "mode -A: SANs"
assert_eq "$(sslinfo -c -F $tmp/self.pem)" "localhost" "mode -c: common name"

## Server with a self-signed certificate: verification fails, name matches
if _ssl_serve $tmp/self.pem $tmp/self.key; then
    _ssl_run localhost:$port
    assert_eq $rc 1 "server: self-signed returns 1"
    assert_eq "${(@M)ol:#localhost:*}" "localhost:$port  127.0.0.1" "server: host, port and IP"
    assert_eq "${#${(@M)ol:#Verify*1[89] *}}" 1 "server: verify code 18 or 19"
    assert_eq "${(@M)ol:#Name*}" "Name     OK  localhost matches localhost" "server: name matches"
    assert_eq "${#${(@M)ol:#TLS      1.[23]  ?*}}" 1 "server: TLS version and cipher"
    # --port gives the same result as host:port
    assert_rc 1 sslinfo -p $port localhost
    # --resolve: the given address, with SNI and name check for the host
    _ssl_run -r 127.0.0.1 -p $port localhost
    assert_eq "${(@M)ol:#Name*}" "Name     OK  localhost matches localhost" "resolve: name checked for the host"
    assert_eq "${(@M)ol:#localhost:*}" "localhost:$port  127.0.0.1" "resolve: given IP shown"
else
    assert_eq "no server" "server" "server: s_server started"
fi
_ssl_stop

## Server sending its root: trusted through --cafile, root warning shown
if _ssl_serve $tmp/leaf.pem $tmp/leaf.key $tmp/ca.pem; then
    _ssl_run -C $tmp/ca.pem localhost:$port
    assert_eq $rc 0 "chain: trusted and valid is OK"
    assert_eq "${(@M)ol:#Verify*}" "Verify   OK  0 (ok)" "chain: verified"
    assert_eq "${#${(@M)ol:#*Root certificate sent \(\#1\)*}}" 1 "chain: root warning"
    # 127.0.0.1 is not in the SANs (DNS:localhost only)
    _ssl_run -C $tmp/ca.pem 127.0.0.1:$port
    assert_eq $rc 1 "chain: IP not in SANs returns 1"
    assert_eq "${(@M)ol:#Name*}" "Name     ERR  127.0.0.1 is not in the certificate's SANs" "chain: name mismatch"
else
    assert_eq "no server" "server" "chain: s_server started"
fi
_ssl_stop

## Without the intermediate: one certificate sent, not trusted
if _ssl_serve $tmp/leaf.pem $tmp/leaf.key; then
    _ssl_run localhost:$port
    assert_eq "${#${(@M)ol:#*Only one certificate sent*}}" 1 "chain: missing intermediate warning"
else
    assert_eq "no server" "server" "single: s_server started"
fi
_ssl_stop

## Connection errors: refused and silent ports end quickly with 1
if _ssl_port; then
    port=$REPLY
    assert_rc 1 sslinfo -t 2 localhost:$port
    # A listener that accepts and never answers: the timeout stops openssl;
    # it accepts in a loop, because wait_for_port takes the first connection
    zsh -fc "zmodload zsh/net/tcp; ztcp -l $port || exit; local -i l=\$REPLY; while ztcp -a \$l; do :; done" &
    server_pid=$!
    wait_for_port 127.0.0.1 $port 5
    local -F start=$EPOCHREALTIME
    _ssl_run -t 1 localhost:$port
    assert_eq $rc 1 "timeout: returns 1"
    assert_eq $(( EPOCHREALTIME - start < 3 )) 1 "timeout: done in under 3 s"
    assert_eq "${#${(@M)ol:#*\(127.0.0.1, from system resolver\) timed out after 1 s*}}" 1 "timeout: message with IP"
    _ssl_stop
fi
assert_rc 1 sslinfo -t 2 no-such-host.invalid

## Invalid usage
assert_rc 2 sslinfo
assert_rc 2 sslinfo -p 8443 localhost:443
assert_rc 2 sslinfo -p 70000 localhost
assert_rc 2 sslinfo localhost:0
assert_rc 2 sslinfo -r not-an-ip localhost
assert_rc 2 sslinfo -r 127.0.0.1 -F $tmp/leaf.pem

unfunction _ssl_run _ssl_port _ssl_serve _ssl_stop
command rm -rf -- $tmp

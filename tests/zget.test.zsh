# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for functions/zget and get_url_filename; files are served by a small
# local HTTP server written in zsh, so no network is needed

## File names from URLs and headers

# Usage: _name_check <expected> <url> [content_disposition]
_name_check() { assert_eq "$(get_url_filename "${@:2}")" "$1" "file name: ${*:2}" }
_name_check image.png 'https://example.com/a/image.png'
_name_check image.png 'https://example.com/image.png?w=8&u=/x/y.jpg#top'
_name_check 'a b+c.png' 'https://example.com/a%20b+c.png'
_name_check żaba.png 'https://example.com/%C5%BCaba.png'
_name_check b.png 'https://example.com/a%2Fb.png'
_name_check .gitignore 'https://example.com/.gitignore'
_name_check r.pdf 'https://example.com/x' 'attachment; filename="r.pdf"'
_name_check r.pdf 'https://example.com/x' 'attachment; FileName = r.pdf; size=3'
_name_check żaba.pdf 'https://example.com/x' "attachment; filename=\"zaba.pdf\"; filename*=UTF-8''%C5%BCaba.pdf"
_name_check passwd 'https://example.com/x' 'attachment; filename="../../etc/passwd"'
_name_check zshrc 'https://example.com/x' 'attachment; filename=".zshrc"'
_name_check x.zip 'https://example.com/x.zip' 'inline'
assert_rc 1 get_url_filename 'https://example.com'
assert_rc 1 get_url_filename 'https://example.com/?file=/a.png'
assert_rc 1 get_url_filename 'https://example.com/..'
assert_rc 2 get_url_filename

## Local HTTP server

fpath=($REPO_DIR/functions $fpath)
autoload -Uz zget

# Without symlinks (/var on macOS), to compare it with REPLY
local tmp=$(mktemp -d)
tmp=${tmp:A}
local out
local -i rc port server_pid=0

# Usage: _zget_serve <port>   Request headers go to $tmp/request
_zget_serve() {
    local -i fd
    local line target type extra code body
    ztcp -l $1 || return 1
    local -i listener=$REPLY
    while ztcp -a $listener; do
        fd=$REPLY target="" type=image/jpeg extra="" code="200 OK" body=data
        : > $tmp/request
        while IFS= read -r -u $fd line; do
            line=${line%$'\r'}
            [[ -z $line ]] && break
            [[ -z $target ]] && target=${line[(w)2]}
            print -r -- "$line" >> $tmp/request
        done
        case $target in
            /missing*) code="404 Not Found" ;;
            /moved*) code="302 Found" extra=$'Location: /real.jpg\r\n' ;;
            /hidden*) code="302 Found" extra=$'Location: /.zlogin\r\n' ;;
            /cdn*) code="302 Found" extra=$'Location: /0a1b2c\r\n' ;;
            /named*) extra=$'Content-Disposition: attachment; filename="report.pdf"\r\n' type=application/pdf ;;
            # The declared type is wrong on purpose: the content decides
            /webp*) type=image/png body=$'RIFF\x04\0\0\0WEBPVP8 ' ;;
            /status/*) code="${target:t} Test" ;;
            /login*|/wiki/*) type="text/html; charset=utf-8" ;;
            /short*) extra=$'Content-Length: 100\r\n' ;;
        esac
        print -rn -u $fd -- "HTTP/1.1 $code"$'\r\n'"Content-Type: $type"$'\r\n'"${extra}Connection: close"$'\r\n\r\n'"$body" 2>/dev/null
        ztcp -c $fd
    done
}

repeat 20; do
    port=$(( 20000 + RANDOM % 20000 ))
    is_port_open 127.0.0.1 $port 1 || break
done
_zget_serve $port >/dev/null 2>&1 &
server_pid=$!
wait_for_port 127.0.0.1 $port 5 >/dev/null 2>&1
local base=http://127.0.0.1:$port

# Usage: _zget_run <zget arguments>   Runs in $tmp/dir; sets out and rc
# The answer to a question is taken from $answer
local answer=1
_zget_run() {
    out=$(
        confirm() { print -r -- "ASKED"; return $answer }
        export no_proxy=127.0.0.1
        cd $tmp/dir && zget "$@" 2>&1
        rc=$status
        print -r -- "REPLY=${REPLY#$tmp/dir/}"
        exit $rc
    )
    rc=$status
}
# Usage: _zget_files   Prints all files and directories in $tmp/dir
_zget_files() { ( cd $tmp/dir && print -r -- **/*(DN) ) }
_zget_reset() { rm -rf $tmp/dir; mkdir $tmp/dir }

## Names

_zget_reset
_zget_run "$base/image.jpg?w=8&h=6"
assert_eq "$rc $(_zget_files) $(cat $tmp/dir/image.jpg)" "0 image.jpg data" "file from a URL"
assert_eq "${out##*REPLY=}" image.jpg "REPLY is the path of the file"
assert_eq "${${(M)out:#*Saved image.jpg*4 B*}:+ok}" ok "summary"
assert_eq "$(grep -i '^accept:' $tmp/request)" "Accept: */*" "no browser headers, which make servers send WebP"
( umask 022; _zget_run -f $base/image.jpg )
assert_eq "$(cd $tmp/dir && print -r -- *(f644N))" image.jpg "permissions follow umask"
_zget_reset
_zget_run $base/moved
assert_eq "$(_zget_files)" real.jpg "name after a redirect"
_zget_reset
_zget_run $base/hidden
assert_eq "$(_zget_files)" zlogin "a server cannot create a hidden file"
_zget_reset
_zget_run $base/cdn/cat.jpg
assert_eq "$(_zget_files)" cat.jpg "redirect to an address without an extension"
_zget_reset
_zget_run $base/named
assert_eq "$(_zget_files)" report.pdf "name from Content-Disposition"
_zget_reset
_zget_run $base
assert_eq "$(_zget_files)" index.html "URL without a file name"
_zget_reset
_zget_run "$base/a_[1]{b}.jpg"
assert_eq "$(_zget_files)" "a_[1]{b}.jpg" "brackets and braces are literal"

## Option --output

_zget_reset
_zget_run -o cat.jpg $base/image.jpg
assert_eq "$(_zget_files)" cat.jpg "output file"
_zget_run -o new/sub/ $base/image.jpg
assert_eq "$rc $(cat $tmp/dir/new/sub/image.jpg)" "0 data" "output to a new directory"
_zget_run -o new $base/image.jpg
assert_eq "$rc $(cat $tmp/dir/new/image.jpg)" "0 data" "output to an existing directory"
_zget_run -o cat.jpg/x/ $base/image.jpg
assert_eq "$rc" 1 "a file in place of a directory"

## Existing files

_zget_reset
print -n old > $tmp/dir/image.jpg
_zget_run $base/image.jpg
assert_eq "$rc $(cat $tmp/dir/image.jpg) $(_zget_files)" "1 old image.jpg" "answer no keeps the file"
: > $tmp/request
_zget_run -o image.jpg $base/image.jpg
assert_eq "$rc $(cat $tmp/request)" "1 " "a known name is checked before the download"
answer=0
_zget_run $base/image.jpg
assert_eq "$rc $(cat $tmp/dir/image.jpg)" "0 data" "answer yes overwrites"
print -n old > $tmp/dir/image.jpg
_zget_run -f $base/image.jpg
assert_eq "$rc $(cat $tmp/dir/image.jpg) ${${(M)out:#*ASKED*}:+asked}" "0 data " "--force does not ask"
_zget_run -f -o /dev/null $base/image.jpg
assert_eq "$rc" 1 "a device is not replaced"

## Failures leave nothing behind

_zget_reset
_zget_run -o new/ $base/missing.jpg
assert_eq "$rc $(_zget_files)" "1 " "error 404"
_zget_run $base/short.jpg
assert_eq "$rc $(_zget_files)" "1 " "interrupted download"
_zget_run file:///etc/hosts
assert_eq "$rc $(_zget_files)" "2 " "only http, https and ftp"

## Format and extension

_zget_reset
_zget_run "$base/webp/cat.jpg?w=8"
assert_eq "$rc $(_zget_files) ${${(M)out:#*sent WebP instead of .jpg*}:+warned}" "0 cat.webp warned" "real extension of an image"
assert_eq "${${(M)out:#*asks for this format*}:+hint}" "" "no hint if the URL does not ask for WebP"
_zget_run -f "$base/webp/cat.jpg?q=w_8/f_webp"
assert_eq "${${(M)out:#*asks for this format*}:+hint}" hint "hint if the URL asks for WebP"
_zget_reset
_zget_run -o cat.png $base/webp/cat.jpg
assert_eq "$(_zget_files) ${${(M)out:#*sent WebP, not a .png*}:+warned}" "cat.png warned" "the name from --output is kept"
_zget_reset
_zget_run -o cat $base/webp/cat.jpg
assert_eq "$rc $(_zget_files) ${${(M)out:#*sent*}:+warned}" "0 cat " "--output without an extension"
_zget_reset
_zget_run $base/webp/123
assert_eq "$(_zget_files)" 123.webp "missing extension of an image"
_zget_reset
_zget_run "$base/wiki/User:Chepry?skin=x"
assert_eq "$(_zget_files)" User:Chepry.html "missing extension of a web page"
_zget_reset
_zget_run $base/wiki/Dr._House
assert_eq "$(_zget_files)" Dr._House.html "a dot does not always start an extension"
_zget_reset
_zget_run $base/login.zip
assert_eq "$(_zget_files) ${${(M)out:#*sent a web page, not a .zip*}:+warned}" "login.zip warned" "web page instead of a file"

## Error messages

# Usage: _error_check <expected text> <url>   One line, without messages of curl
_error_check() {
    _zget_run $2
    assert_eq "${out%$'\n'REPLY=*}" "ERR $1" "message for $2"
}
local ICO_ERROR=ERR PRINT_ICON_SPACE=" "
_error_check "Access denied (403): $base/status/403" $base/status/403
_error_check "Not found (404): $base/status/404" $base/status/404
_error_check "Too many requests, try again later (429): $base/status/429" $base/status/429
_error_check "The server refused the request (400): $base/status/400" $base/status/400
_error_check "Server error (503): $base/status/503" $base/status/503
_error_check "Download interrupted: $base/short.jpg" $base/short.jpg
_error_check "Cannot connect to: 127.0.0.1:1" http://127.0.0.1:1/a
_error_check "Not a URL: wwfwdwd (zget accepts only http, https, ftp and ftps)" wwfwdwd
_error_check "Not a URL: example.com/a.png. Did you mean https://example.com/a.png?" example.com/a.png

_zget_reset
_zget_run -q $base/image.jpg
assert_eq "$rc $out" "0 REPLY=image.jpg" "--quiet prints nothing"
_zget_run -q $base/webp.jpg
assert_eq "${${(M)out:#*WebP*}:+warned}" warned "--quiet keeps warnings"

## Clipboard

_CLIP_COPY_CMD=(true) _CLIP_PASTE_CMD=(print -r -- " $base/image.jpg ")
_zget_reset
_zget_run
assert_eq "$rc $(_zget_files)" "0 image.jpg" "URL from the clipboard"
_CLIP_PASTE_CMD=(print -r -- secret)
_zget_run
assert_eq "$rc ${${(M)out:#*secret*}:+shown}" "1 " "other clipboard content is not used or shown"

kill $server_pid 2>/dev/null
wait $server_pid 2>/dev/null
rm -rf $tmp
unfunction _error_check _name_check _zget_serve _zget_run _zget_files _zget_reset
_CLIP_COPY_CMD=() _CLIP_PASTE_CMD=()

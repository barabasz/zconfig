# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/strings.zsh

## trim family keeps backslashes literally
assert_eq "$(trim '  a\tb  ')" 'a\tb' "trim raw"
assert_eq "$(ltrim '  ab ')" 'ab ' "ltrim"
assert_eq "$(rtrim ' ab  ')" ' ab' "rtrim"

## case conversion
assert_eq "$(lowercase ABC)" abc "lowercase"
assert_eq "$(uppercase abc)" ABC "uppercase"
assert_eq "$(capitalize hello)" Hello "capitalize"
assert_eq "$(to_snake_case 'Hello World')" hello_world "snake"
assert_eq "$(to_kebab_case 'Hello World')" hello-world "kebab"
assert_eq "$(to_camel_case 'hello big world')" helloBigWorld "camel"
assert_eq "$(slugify 'Hello, World!')" hello-world "slugify"

## edge cases that used to hang or crash
assert_rc 2 str_split abc "" out
assert_rc 2 str_count abc ""
assert_eq "$(str_count banana an)" 2 "str_count"
assert_eq "$(str_pad Hi 6 ab left)" "ababHi" "str_pad multi-char"
assert_eq "$(str_pad_left 7 3 0)" 007 "str_pad_left"

## search
assert_ok str_contains "hello world" "o w"
assert_fail str_contains "hello" "x"
assert_ok str_starts_with "hello" "he"
assert_ok str_ends_with "hello" "lo"
assert_eq "$(str_index_of hello l)" 3 "str_index_of (1-based)"

## misc
assert_eq "$(str_reverse abc)" cba "reverse"
assert_eq "$(str_repeat ab 3)" ababab "repeat"
assert_eq "$(str_plural 1 function)" "1 function" "plural: one"
assert_eq "$(str_plural 2 function)" "2 functions" "plural: regular"
assert_eq "$(str_plural 0 file)" "0 files" "plural: zero is plural"
assert_eq "$(str_plural 2 library libraries)" "2 libraries" "plural: irregular"
assert_eq "$(str_plural 1 library libraries)" "1 library" "plural: irregular singular"
assert_eq "$(str_plural 3 "app config")" "3 app configs" "plural: words with spaces"
assert_eq "$(str_plural -1 degree)" "-1 degree" "plural: minus one"
str_plural 5 day >/dev/null
assert_eq "$REPLY" "5 days" "plural: REPLY"
assert_rc 2 str_plural x file
assert_rc 2 str_plural 1
assert_rc 2 str_plural 1 a b c
assert_eq "$(substring 'hello world' 6 5)" world "substring"
assert_eq "$(str_replace_all a-b-c - +)" a+b+c "replace_all"
assert_eq "$(get_version 'zsh 5.9 (x86_64)')" 5.9 "get_version"
assert_eq "$(extract_url 'see https://example.com/x now')" https://example.com/x "extract_url"

## unicode escape uses surrogate pairs outside BMP
assert_eq "$(str_to_unicode 😀)" '\uD83D\uDE00' "surrogates"

## URL encoding
assert_eq "$(url_encode 'a b&ż')" 'a%20b%26%C5%BC' "url_encode"
assert_eq "$(url_decode 'a%20b%26%C5%BC+c')" 'a b&ż c' "url_decode"
assert_eq "$(url_decode '100%')" '100%' "url_decode lone percent"

## predicates
assert_ok is_numeric -1.5
assert_fail is_numeric abc
assert_ok is_integer 42
assert_fail is_integer 4.2
assert_ok is_empty ""

## str_json_flatten
str_json_flatten '{"a": [true, {"b c": "x\ny \"z\""}], "e": {}, "n": -1.5, "u": null, "s": "[1, {"}'
assert_eq "$status" 0 "str_json_flatten"
local -A flat=("${(@)reply}")
local key
key='a[0]';        assert_eq "${flat[$key]}" true "an item of an array"
key='a[1].b c';    assert_eq "${flat[$key]}" $'x\ny "z"' "a field in an array, with escapes"
key='a#';          assert_eq "${flat[$key]}" array "a type"
key='a#count';     assert_eq "${flat[$key]}" 2 "the size of an array"
key='#keys';       assert_eq "${(j:,:)${(f)flat[$key]}}" "a,e,n,u,s" "the fields of the root"
key='e#keys';      assert_eq "${flat[$key]}" "" "an empty object"
assert_eq "${flat[n]}|${flat[s]}|${flat[u]:-none}" "-1.5|[1, {|none" "scalars"
key='n#';          assert_eq "${flat[$key]}" number "a number"
for key in '' '{' '{"a"}' '{"a": 1,}' '[1 2]' '1 2' '{"a": x}' '"a'; do
    assert_fail str_json_flatten "$key"
done
assert_rc 2 str_json_flatten

## extraction and cleaning
assert_out /usr/local/bin/script.sh extract_filepath "Error in /usr/local/bin/script.sh at line 5"
assert_fail extract_filepath "no path"
assert_out "hello world" clean_string $'  hello \t\n  world  '
assert_out "a b" clean_ansi $'\e[1;31ma\e[0m b'
assert_out "Nothing to Be Afraid Of" titlecase "nothing to be afraid of"
assert_out "Don't Panic, It's O'Clock" titlecase "don't panic, it's o'clock"
assert_out "We’ll See (They've)" titlecase "we’ll see (they've)"
assert_out 4 str_length żółw
assert_out "hello world" str_unquote '"hello world"'
assert_out "a:b c" str_replace "a*b c" "*" ":"
assert_out 'a&\1' str_replace 'a*' '*' '&\1'

## JSON strings, with escapes and surrogate pairs
assert_out plain str_json_decode '"plain"'
assert_out $'hello\nworld' str_json_decode '"hello\nworld"'
assert_out '😀 ż/\"' str_json_decode '"\ud83d\ude00 \u017c\/\\\""'
assert_fail str_json_decode plain

## padding, cutting and wrapping by display width
assert_out "Hi--------" str_pad_right Hi 10 -
assert_out "----Hi----" str_pad_center Hi 10 -
assert_out "Hello w…" str_truncate "Hello world" 8
assert_out "Hello" str_truncate Hello 5
assert_out "日…" str_truncate 日本語 4
assert_out ".." str_truncate Hello 2 ...
assert_out "" str_truncate Hello 0
assert_out $'aa bb\ncc' str_wrap "aa bb cc" 5
assert_eq "$(COLUMNS=0; str_wrap "aa bb")" "aa bb" "str_wrap without a terminal"
local -a parts=(a "b c" d)
assert_out "a:b c:d" str_join : parts

## character classes
assert_ok is_alphanumeric abc1
assert_fail is_alphanumeric "a b"
assert_fail is_alphanumeric ""
assert_ok is_upper ABC1
assert_fail is_upper aB
assert_ok is_lower abc
assert_fail is_lower 123

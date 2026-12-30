# Part of zconfig · https://github.com/barabasz/zconfig · MIT License
#
# Tests for lib/date.zsh (runner sets TZ=UTC)

## days_in_month handles leading zeros from strftime
assert_eq "$(days_in_month 04 2024)" 30 "April with leading zero"
assert_eq "$(days_in_month 2 2024)" 29 "leap February"
assert_eq "$(days_in_month 2 2023)" 28 "February"
assert_rc 2 days_in_month 13 2024
assert_ok is_leap_year 2000
assert_fail is_leap_year 1900

## conversions (2024-03-15 00:00:00 UTC = 1710460800)
assert_eq "$(date_to_timestamp 2024-03-15)" 1710460800 "date_to_timestamp"
assert_eq "$(format_timestamp 1710460800 %Y-%m-%d)" 2024-03-15 "format_timestamp"
assert_eq "$(add_days 1 1710460800)" 1710547200 "add_days"
assert_eq "$(format_timestamp $(add_months 1 $(date_to_timestamp 2024-01-31)) %Y-%m-%d)" 2024-02-29 "add_months clamps to month end"
assert_eq "$(days_between 1710460800 1710547200)" 1 "days_between"
assert_eq "$(time_between hours 1710460800 1710547200)" 24 "time_between hours"

## calendar helpers
assert_eq "$(get_quarter 1710460800)" 1 "quarter"
assert_eq "$(weekday_number 1710460800)" 5 "weekday_number (Friday, ISO)"
assert_fail is_weekend 1710460800
assert_ok is_weekend $(add_days 1 1710460800)
assert_eq "$(format_timestamp $(start_of_month 1710460800) %d)" 01 "start_of_month"

## durations
assert_eq "$(format_duration 93784)" "1d 2h 3m" "format_duration days"
assert_eq "$(format_duration 65)" "1m 5s" "format_duration minutes"
assert_rc 2 format_duration abc

## REPLY stays a scalar after parsing (strftime -r -s would make it an integer)
unset REPLY
date_to_timestamp 2027-01-01 >/dev/null
assert_eq "${(t)REPLY}" scalar "date_to_timestamp: REPLY is a scalar"
REPLY="a:b"
assert_eq "$REPLY" "a:b" "date_to_timestamp: REPLY takes a string afterwards"
unset REPLY
iso2utime 2024-01-06T16:00:00Z >/dev/null
assert_eq "${(t)REPLY}" scalar "iso2utime: REPLY is a scalar"
LC_ALL=C date_to_timestamp "Jun  4 13:59:09 2027 GMT" "%b %d %H:%M:%S %Y GMT" >/dev/null
assert_eq "$REPLY" 1812117549 "date_to_timestamp: openssl date, day with leading space"

## A date that does not exist, or with more text, is an error and leaves no old value
REPLY=stale
assert_eq "$(iso2utime 2024-13-45T99:99:99Z 2>/dev/null)" "" "iso2utime: no output for a wrong date"
assert_rc 2 iso2utime 2024-13-45T99:99:99Z
assert_rc 2 iso2utime 2024-02-31T00:00:00Z
assert_out 1709164800 iso2utime 2024-02-29T00:00:00Z
assert_rc 1 date_to_timestamp 2024-02-31
assert_rc 1 date_to_timestamp 2023-02-29
assert_rc 1 date_to_timestamp 2024-01-06abc
assert_rc 1 date_to_timestamp "31.02.2024 12:30" "%d.%m.%Y %H:%M"
assert_out 1704544200 date_to_timestamp "06.01.2024 12:30" "%d.%m.%Y %H:%M"
assert_out 1704499200 date_to_timestamp 2024-1-6
assert_out 1704499200 date_to_timestamp 20240106 %Y%m%d
# An hour skipped by a change of time is still a time
assert_ok eval '(TZ=Europe/Warsaw; date_to_timestamp "2026-03-29 02:30" "%Y-%m-%d %H:%M")'

## Now: the same as date(1) says
local field
for field in "now_iso %Y-%m-%d" "current_year %Y" "current_weekday %A" "current_month_name %B"; do
    assert_eq "$(LC_ALL=C; ${field%% *})" "$(LC_ALL=C date +${field#* })" "${field%% *}"
done
assert_out "$(( 10#$(date +%m) ))" current_month
assert_out "$(( 10#$(date +%d) ))" current_day
assert_out "$(date +%Y/%m)" now_format %Y/%m
assert_ok eval '[[ $(now_timestamp) == <-> && $(now_iso_full) == <->-<->-<->T<->:<->:<-> ]]'
assert_ok eval '(( $(current_hour) < 24 && $(current_minute) < 60 && $(current_second) < 61 ))'

## Differences and sums
local -i day0=1710460800
assert_out 1709856000 sub_days 7 $day0
assert_out 2 hours_between 0 7200
assert_out 2 hours_between 7200 0
assert_out 2 minutes_between 0 120
assert_out 5 seconds_between 0 5
assert_out 2024-01-06T16:00:00Z utime2iso 1704556800
assert_rc 2 utime2iso x
assert_out 0 days_until $(now_iso)
assert_out 7 days_until $(strftime %Y-%m-%d $(( EPOCHSECONDS + 7 * 86400 )))
assert_rc 2 days_until tomorrow
assert_rc 2 days_until 2026-02-31
assert_out 30 age_from_date $(( $(current_year) - 30 ))-01-01
assert_rc 2 age_from_date 1990
assert_rc 2 age_from_date 1990-99-99

## Boundaries of a day, a week and a year; 2024-03-31 has 23 hours in Warsaw
assert_out $day0 start_of_day $(( day0 + 5000 ))
assert_out $(( day0 + 86399 )) end_of_day $day0
assert_out 1710115200 start_of_week $day0
assert_out 1704067200 start_of_year $day0
assert_out 11 get_week_number $day0
assert_out 75 get_day_of_year $day0
assert_eq "$(TZ=Europe/Warsaw; start_of_day 1711900000; end_of_day 1711900000; start_of_week 1711900000)" \
    $'1711839600\n1711922399\n1711321200' "a day with a change of time"

## Relative to now
assert_ok is_today $EPOCHSECONDS
assert_fail is_today 0
assert_ok is_past 0
assert_ok is_future $(( EPOCHSECONDS + 99 ))
assert_out "just now" relative_time $EPOCHSECONDS
assert_out "2 hours ago" relative_time $(( EPOCHSECONDS - 7200 ))
assert_out "1 minute ago" relative_time $(( EPOCHSECONDS - 61 ))
assert_out "in 3 days" relative_time $(( EPOCHSECONDS + 3 * 86400 + 5 ))
assert_out "500 μs" format_time 0.0005
assert_out "50.0 ms" format_time 0.05
assert_out "2.50 s" format_time 2.5
assert_out "1.00 s" format_time 0.99999
assert_out "1.0 ms" format_time 0.0009999
# As zsh arithmetic prints numbers
assert_out "2.00 s" format_time 2.
assert_out "50 μs" format_time $(( 0.05 / 1000 ))
assert_out "500.0 ms" format_time .5
assert_rc 2 format_time .
assert_rc 2 format_time 1e

#!/usr/bin/env fish

if test (count $argv) -ne 2
    echo "Usage: ./timer.fish <time> <s|m|h>"
    exit 1
end

set duration $argv[1]
set unit $argv[2]

# validate before doing any math
if not string match -rq '^[0-9]+$' -- $duration; or test $duration -le 0
    echo "Enter a positive integer."
    exit 1
end

switch $unit
    case s
        set total $duration
    case m
        set total (math $duration \* 60)
    case h
        set total (math $duration \* 3600)
    case '*'
        echo "Invalid unit. Use s, m, or h."
        exit 1
end

set end_time (math (date +%s) + $total)

while true
    set remaining (math $end_time - (date +%s))
    test $remaining -le 0; and break

    set hours (math -s0 $remaining / 3600)
    set minutes (math -s0 $remaining % 3600 / 60)
    set seconds (math $remaining % 60)

    printf "\r                    %02d:%02d:%02d" $hours $minutes $seconds
    sleep 0.2
end

printf "\r                    00:00:00\n"
notify-send -u critical "Timer finished!" "Time is up."

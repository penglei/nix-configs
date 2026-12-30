#!/bin/sh

# Give macOS time to transfer focus after a close. In the usual case there is
# already a focused window, so skip enumerating the windows on this space.
sleep 0.15
yabai -m query --windows id --window >/dev/null 2>&1 && exit 0

id=$(yabai -m query --windows id --space | jq -er '.[0].id // empty') || exit 0
exec yabai -m window --focus "$id"

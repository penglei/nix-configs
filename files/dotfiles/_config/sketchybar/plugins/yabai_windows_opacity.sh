#!/usr/bin/env sh

opacity=$(yabai -m config window_opacity) || exit 1

if [ "$opacity" = "on" ]; then
  sketchybar -m --set window_opacity label=""
else
  sketchybar -m --set window_opacity label=""
fi

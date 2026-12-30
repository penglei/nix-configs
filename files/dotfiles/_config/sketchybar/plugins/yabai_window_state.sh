#!/bin/sh

# No focused window (e.g. an empty space) is a normal state.
label=$(yabai -m query --windows is-floating,has-fullscreen-zoom --window 2>/dev/null | jq -r '
  if ."is-floating" then ""
  elif ."has-fullscreen-zoom" then ""
  else "" end')
exec sketchybar --set window_mode label="${label:-}"

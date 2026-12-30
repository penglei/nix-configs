#!/bin/sh

# --update on initial load has no front_app_switched payload.
case "$SENDER" in
  front_app_switched) app=$INFO ;;
  forced) app=$(/usr/bin/osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSWorkspace.sharedWorkspace.frontmostApplication.localizedName.js') || exit 1 ;;
  *) exit 0 ;;
esac
[ -n "$app" ] || exit 0

# SketchyBar processes the batch in order. On exit only an enabled controller
# receives kitty_leave; subsequent non-Kitty switches launch no tab scripts.
case "$app" in
  kitty|Kitty)
    exec sketchybar --set "$NAME" label="$app" --set kitty_tabs updates=on --trigger title_change
    ;;
  *)
    exec sketchybar --set "$NAME" label="$app" --trigger kitty_leave --set kitty_tabs updates=off
    ;;
esac

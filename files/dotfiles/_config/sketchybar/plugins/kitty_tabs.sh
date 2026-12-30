#!/usr/bin/env bash

# The front_app item enables this controller only for Kitty. On --update,
# front_app handles initialization, so ignore the controller's forced update.
count=0
case "$SENDER" in
  title_change)
    state="$HOME/.local/state/kitty/data.json"
    [[ -r $state ]] || exit 0
    # Read both values from the same atomic snapshot of the watcher file.
    read -r count active < <(jq -r '[.curr_num_tabs, .curr_tab_index] | @tsv' "$state") || exit 0
    [[ $count =~ ^[0-9]+$ && $active =~ ^[0-9]+$ ]] || exit 0
    ;;
  kitty_leave) ;;
  *) exit 0 ;;
esac

existing=$(sketchybar --query bar | jq -r '.items[] | select(test("^kitty_tab\\.[1-9][0-9]*$"))') || exit 1
icons=("" ⓵ ⓶ ⓷ ⓸ ⓹ ⓺ ⓻ ⓼ ⓽ ⓾ ⑪ ⑫ ⑬ ⑭ ⑮ ⑯ ⑰ ⑱ ⑲ ⑳)
args=()
present=()
for name in $existing; do
  idx=${name#kitty_tab.}
  present[idx]=1
  if ((idx > count)); then args+=(--remove "$name"); fi
done
for ((i = 1; i <= count; i++)); do
  name=kitty_tab.$i
  if [[ -z ${present[i]} ]]; then
    args+=(--add item "$name" left)
  fi
  args+=(--set "$name" "icon=${icons[i]:-$i}")
  if ((i == 1)); then args+=(icon.padding_left=10); fi
  if ((i == active)); then
    args+=("icon.font=MonaspiceNe Nerd Font:Bold:18.0" icon.color=0xffb2ebf2)
  else
    args+=("icon.font=MonaspiceNe Nerd Font:Bold:14.0" icon.color=0xffa3c6d4)
  fi
done
((${#args[@]})) || exit 0

# A slow refresh must not recreate tabs after the user has already left Kitty.
updates=$(sketchybar --query kitty_tabs | jq -r '.scripting.updates') || exit 1
case "$SENDER:$updates" in
  title_change:on|kitty_leave:off) exec sketchybar "${args[@]}" ;;
esac

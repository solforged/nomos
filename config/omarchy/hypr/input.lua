-- Personal Hyprland input overrides loaded after Omarchy defaults.
-- See https://wiki.hypr.land/Configuring/Basics/Variables/#input

-- Match macOS keyboard repeat (key_repeat = 1 -> 15 ms / ~67 Hz, initial_key_repeat = 10 -> 150 ms).
hl.config({
  input = {
    repeat_rate = 67,
    repeat_delay = 150,
  },
})

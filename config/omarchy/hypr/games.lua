-- Game window rules loaded after Omarchy defaults.
-- Proton and Wine games (steam_app_*) ask for activation when they lose focus,
-- which pulls focus and the cursor back from windows placed over them.
-- Keep activation enabled for Battle.net's own launcher windows.
o.window({ class = "^steam_app_.*$", title = "negative:^Battle\\.net.*" }, { focus_on_activate = false })

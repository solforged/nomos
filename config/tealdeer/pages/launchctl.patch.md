- Inspect a user LaunchAgent's full runtime state, exit code, and environment:

`launchctl print gui/$(id -u)/{{label}}`

- Inspect a system LaunchDaemon:

`sudo launchctl print system/{{label}}`

- Force-restart a loaded user LaunchAgent immediately:

`launchctl kickstart -k gui/$(id -u)/{{label}}`

- Bootstrap (load) or bootout (unload) a user LaunchAgent with modern syntax:

`launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/{{label}}.plist`

- Invoke the standalone macOS Tailscale app CLI directly:

`/Applications/Tailscale.app/Contents/MacOS/Tailscale status`

- Show services currently published over the tailnet:

`/Applications/Tailscale.app/Contents/MacOS/Tailscale serve status`

- Publish the tailnet-only SSH daemon on port 22:

`/Applications/Tailscale.app/Contents/MacOS/Tailscale serve --bg --tcp=22 tcp://127.0.0.1:22022`

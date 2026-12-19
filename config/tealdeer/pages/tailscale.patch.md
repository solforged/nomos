- Show peer status over the tailnet:

`tailscale status`

- Show services currently published over the tailnet:

`tailscale serve status`

- Publish the tailnet-only SSH daemon on port 22:

`tailscale serve --bg --tcp=22 tcp://127.0.0.1:22022`

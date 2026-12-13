# Configure online multiplayer

The Render directory stores room listings and maps private five digit codes to
relay room IDs. NodeTunnel carries the actual match traffic, so players do not
need router port forwarding. The directory and relay are separate services.

## 1. Register a NodeTunnel app ID

Create an app ID at [NodeTunnel](https://www.nodetunnel.io/). The same app ID
must be in every copy of the game. It identifies the game to the relay; it is
not a player password.

## 2. Set the game configuration

In `project.godot`, keep the directory URL and paste the app ID between the
quotes on `nodetunnel_app_id`:

```ini
[gravity_void]
directory_url="https://gravity-void-service.onrender.com"
nodetunnel_app_id="PASTE_YOUR_APP_ID_HERE"
```

Use your actual Render URL. Save and export a new game build. All players need
that build with the same two settings.

## 3. Deploy the updated directory

The directory code now returns relay room IDs instead of host IP addresses.
Push the updated `online_directory/master_server.py` to the repository Render
deploys, then wait for Render to finish deploying. Confirm `<your service
URL>/health` returns `{"ok":true}`.

## 4. Play

The host creates a server. The game connects to NodeTunnel and publishes the
room ID to the directory. Other players can then use the server list or the
host's five digit lobby code. No player needs to configure their router.

NodeTunnel's free relay is a beta service, so availability and latency depend
on that relay. The game needs internet access to both the directory and
NodeTunnel. If hosting reports a relay error, verify the app ID and that the
new game build includes the NodeTunnel addon.

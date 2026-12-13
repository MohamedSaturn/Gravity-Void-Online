# Gravity Void Online directory

This HTTPS service stores temporary server listings and resolves five digit
codes to NodeTunnel relay room IDs. It does not carry game traffic; the
NodeTunnel relay does that. Internet matches use the relay and do not require
router port forwarding. LAN discovery remains available for local play.

The API provides `POST /api/servers/heartbeat`, `GET /api/servers`,
`POST /api/servers/lookup`, `DELETE /api/servers/{code}`, and `GET /health`.
Listings expire when the host stops sending heartbeats. Deploy this directory
with the included Dockerfile and set `gravity_void/directory_url` in
`project.godot` to the public HTTPS base URL.

See [DEPLOY_RENDER.md](DEPLOY_RENDER.md) for the game and Render setup steps.

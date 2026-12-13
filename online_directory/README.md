# Gravity Void Online directory

This small service keeps temporary listings for player-hosted ENet servers. It
does not relay match traffic. Deploy it on an internet-reachable host with HTTPS
(a TLS reverse proxy or a platform that provides HTTPS), then set the game's
`gravity_void/directory_url` project setting to the public base URL, for example
`https://games.example.com`.

The API is intentionally small:

- `POST /api/servers/heartbeat` registers or refreshes a host listing.
- `GET /api/servers` returns public server names, player counts, IP addresses,
  and ports. It never returns join codes or host tokens.
- `POST /api/servers/lookup` resolves a five-digit code to a public endpoint.
- `DELETE /api/servers/{code}` removes a listing using its host-only token.
- `GET /health` is a health check.

Listings expire automatically when the host stops sending heartbeats. Run the
container with port 8080 exposed to the deployment platform. If placing it
behind a reverse proxy, forward the original client address in
`X-Forwarded-For` and accept that header only from the trusted proxy.

## Host connectivity

The game attempts to create a UDP port mapping through UPnP when a player hosts.
If the router does not support or allow UPnP, manually forward the selected UDP
game port (7777–7796) to the host computer and allow it through the firewall.
Some ISPs use carrier-grade NAT; those connections cannot accept direct ENet
traffic and need a separate game relay or dedicated server.

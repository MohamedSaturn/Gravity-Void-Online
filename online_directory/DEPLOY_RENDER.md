# Deploy the public directory on Render

The directory is a small HTTPS web service. It helps game clients find a
hosted server; it does **not** carry the game traffic. The host still accepts
direct UDP connections from players.

## 1. Put the project on GitHub

Render deploys from a Git repository. Push this project to a GitHub repository
that Render can access. Do not publish private keys or passwords in it; this
directory service has no secrets to configure.

## 2. Create the web service

1. Sign in to the [Render Dashboard](https://dashboard.render.com/).
2. Choose **New → Web Service**, then connect the repository containing this
   game.
3. Set **Root Directory** to `online_directory` so Render uses that folder's
   Dockerfile.
4. Choose a service name such as `gravity-void-directory` and a region.
5. Choose **Free** to try it without a paid instance, if that option is shown.
   Free web services sleep after 15 minutes without incoming traffic and take
   about a minute to start again. The game keeps retrying the public server
   list; a code lookup can wait for the service to wake. An always-on service
   avoids that delay. If the site asks for payment details, get a parent's or
   guardian's help before entering them.
6. Create the service and wait for its deploy to finish.

Render's Docker service setup is documented
[here](https://render.com/docs/docker); its free service behavior is described
[here](https://render.com/docs/free).

## 3. Check that it is online

Copy the service's HTTPS URL from Render, for example
`https://gravity-void-directory.onrender.com`. Open `<that URL>/health`; it
should return `{"ok":true}`.

## 4. Point the game at it

In the project's `project.godot`, set the existing directory setting:

```ini
[gravity_void]
directory_url="https://gravity-void-directory.onrender.com"
```

Use your actual Render URL. Save the file, reopen the game, and export a new
build before sharing it. Every player's build must use the same directory URL.

## 5. Allow internet game connections

When hosting, the game tries to open its selected UDP game port through UPnP.
If that fails, forward the selected UDP port (7777–7796) on the router to the
host computer and allow the game through its firewall. Test with the host and
player on different networks, such as one device using a phone hotspot.

Some routers disable UPnP, and some ISPs place users behind carrier-grade NAT.
In those cases, direct player-hosted connections may not work; this setup
needs a reachable dedicated game server or a game traffic relay. The Render
directory alone cannot relay the match.

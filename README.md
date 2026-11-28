# ToolServ

ToolServ is a native macOS menu bar app for local development services. It lets you add and edit services in the app, shows their status, and starts or stops them through user LaunchAgents in `~/Library/LaunchAgents`.

## Install

```sh
Scripts/build-dmg.sh
open dist/ToolServ.dmg
```

Drag `ToolServ.app` into `Applications`, then open it from Applications. ToolServ runs as a menu bar app and creates its local service store on first launch.

The package uses `ToolServ.png` from the project root as the app icon.

For development, you can still run from source:

```sh
swift run ToolServ
```

## Build Outputs

- `dist/ToolServ.app`: generated app bundle
- `dist/ToolServ.dmg`: generated installer image

Both are recreated by `Scripts/build-dmg.sh`.

## Add Services

Click **Add Service** in the menu bar window and fill in:

- `name`: display name
- `command`: shell command, such as `python app.py` or `npm run dev`
- `workingDirectory`: directory where the command should run
- `pythonVirtualEnv`: optional venv directory, such as `~/dev/api/.venv`
- `endpointURL`: optional browser endpoint, such as `http://localhost:3000`
- `autoStart`: starts at login
- `keepAlive`: asks launchd to restart the command if it exits
- `port`: optional TCP port used to detect externally started services and create a default `http://localhost:<port>` endpoint
- `environment`: optional environment variables

Service definitions are stored at `~/.toolserv/services.json` so they can be backed up or inspected, but normal setup happens in the app. If an older `~/.toolsev/services.json` exists, ToolServ copies it on first launch.

## Status Detection

ToolServ checks service status through:

- current `com.toolserv...` LaunchAgents
- legacy `com.toolsev...` LaunchAgents from earlier builds
- configured TCP port, if present
- running process command plus working directory

For running services, each row also shows total CPU and resident memory usage for the matched process and its child processes. If a service has a configured endpoint, that URL is shown as the clickable link. Otherwise, ToolServ checks the matched process tree for listening TCP ports and shows one detected `http://localhost:<port>` link, preferring frontend dev servers when a command exposes multiple ports. Set `endpointURL` when a service has more than one web endpoint and you want an exact target. Metrics refresh every four seconds.

## Start ToolServ At Login

After installing `ToolServ.app`, install the login item:

```sh
Scripts/install-login-item.sh
```

Remove the login item:

```sh
Scripts/uninstall-login-item.sh
```

Logs are written to `~/.toolserv/logs`.

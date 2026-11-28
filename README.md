# Auto Service

Auto Service is a native macOS menu bar app for local development services. It lets you add and edit services in the app, shows their status, and starts or stops them through user LaunchAgents in `~/Library/LaunchAgents`.

## Install

```sh
Scripts/build-dmg.sh
open "dist/Auto Service.dmg"
```

Drag `Auto Service.app` into `Applications`, then open it from Applications. Auto Service runs as a menu bar app and creates its local service store on first launch.

The package uses `AutoService.png` from the project root as the app icon.

For development, you can still run from source:

```sh
swift run AutoService
```

## Build Outputs

- `dist/Auto Service.app`: generated app bundle
- `dist/Auto Service.dmg`: generated installer image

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

The menu bar and CLI share `~/.toolserv/services.json`. The menu reloads changes on its four-second refresh. If an older `~/.toolsev/services.json` exists, Auto Service copies it on first launch.

## Configure services from a coding agent

The CLI ships inside the app and works with the menu bar closed. An agent can discover the commands and input fields with:

```sh
"/Applications/Auto Service.app/Contents/Helpers/autoservice" --help
```

For a short command, link the executable into a directory already on your PATH. For example, if you use `~/.local/bin`:

```sh
mkdir -p ~/.local/bin
ln -s "/Applications/Auto Service.app/Contents/Helpers/autoservice" ~/.local/bin/autoservice
```

If you previously linked the ToolServ CLI, update that link to point to the helper inside `Auto Service.app`. After upgrading, rerun the login-item installer if you used it previously.

From a project directory, register a service, start it, and inspect the result:

```sh
autoservice apply <<'JSON'
{"id":"my-web","name":"My Web","command":"npm run dev","workingDirectory":".","port":5173}
JSON
autoservice start my-web
autoservice status my-web --json
autoservice logs my-web
```

`apply` reads one JSON object from stdin or a named file. A new service requires a stable `id` and a `command`. Include a project-specific ID for each frontend, API or worker. Relative working directories resolve from the CLI's current directory. A relative Python virtual environment resolves from the service's working directory.

Reapply the same ID to update only the supplied fields. For example, `echo '{"id":"my-web","autoStart":true}' | autoservice apply` enables login startup. An explicit `environment` replaces the entire environment map. Use `{}` to clear it, or `null` to clear a port, endpoint or optional path. Applying a configuration writes the LaunchAgent without starting or restarting the process. Use `autoservice restart ID` to activate changes in an already running service.

`status --json` returns an array with service ID, name, state, and available PID, endpoint and error detail. State is one of `running`, `external`, `loaded`, `stopped` or `failed`. Probe the returned URL if the user asks to verify that the website responds. `logs ID` reads the last 80 lines from each log. CLI errors go to stderr with a nonzero exit status. For development, run `swift run AutoService --cli --help`.

## Status Detection

Auto Service checks service status through:

- current `com.toolserv...` LaunchAgents
- legacy `com.toolsev...` LaunchAgents from earlier builds
- configured TCP port, if present
- running process command plus working directory

For running services, each row also shows total CPU and resident memory usage for the matched process and its child processes. If a service has a configured endpoint, that URL is shown as the clickable link. Otherwise, Auto Service checks the matched process tree for listening TCP ports and shows one detected `http://localhost:<port>` link, preferring frontend dev servers when a command exposes multiple ports. Set `endpointURL` when a service has more than one web endpoint and you want an exact target. Metrics refresh every four seconds.

## Start Auto Service at Login

After installing `Auto Service.app`, install the login item:

```sh
Scripts/install-login-item.sh
```

Remove the login item:

```sh
Scripts/uninstall-login-item.sh
```

Logs are written to `~/.toolserv/logs`.

## License

Auto Service is available under the [MIT License](LICENSE).

#!/bin/sh
# Bridge Firefox native messaging to FDM\x27s Flatpak-bundled native host.
exec /usr/bin/flatpak run --command=/app/extra/opt/freedownloadmanager/wenativehost org.freedownloadmanager.Manager "$@"
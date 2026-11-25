#!/bin/sh
exec /usr/bin/flatpak run --command=/app/extra/opt/freedownloadmanager/wenativehost org.freedownloadmanager.Manager "$@"

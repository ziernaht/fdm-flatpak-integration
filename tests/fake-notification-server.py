"""Minimal org.freedesktop.Notifications server for the watcher test.

Prints one line per Notify/CloseNotification call with a millisecond timestamp.
"""
from gi.repository import Gio, GLib

XML = """<node><interface name='org.freedesktop.Notifications'>
<method name='Notify'><arg type='s' direction='in'/><arg type='u' direction='in'/>
<arg type='s' direction='in'/><arg type='s' direction='in'/><arg type='s' direction='in'/>
<arg type='as' direction='in'/><arg type='a{sv}' direction='in'/><arg type='i' direction='in'/>
<arg type='u' direction='out'/></method>
<method name='CloseNotification'><arg type='u' direction='in'/></method>
</interface></node>"""
last_id = 0


def now_ms():
    return GLib.get_monotonic_time() // 1000


def on_call(conn, sender, path, iface, method, params, invocation):
    global last_id
    if method == "Notify":
        app, replaces = params[0], params[1]
        if replaces:
            nid = replaces
        else:
            last_id += 1
            nid = last_id
        print(f"NOTIFY {nid} {now_ms()} {app}", flush=True)
        invocation.return_value(GLib.Variant("(u)", (nid,)))
    else:
        nid = params[0]
        print(f"CLOSE {nid} {now_ms()}", flush=True)
        conn.emit_signal(None, "/org/freedesktop/Notifications",
                         "org.freedesktop.Notifications", "NotificationClosed",
                         GLib.Variant("(uu)", (nid, 3)))
        invocation.return_value(None)


node = Gio.DBusNodeInfo.new_for_xml(XML)


def on_bus(conn, name):
    conn.register_object("/org/freedesktop/Notifications", node.interfaces[0], on_call, None, None)


def on_name(conn, name):
    print("READY", flush=True)


Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.Notifications",
                 Gio.BusNameOwnerFlags.NONE, on_bus, on_name, None)
GLib.MainLoop().run()

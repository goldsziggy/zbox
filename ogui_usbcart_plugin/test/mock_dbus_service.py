#!/usr/bin/env python3
"""
Mock DBus service for the USB Cartridge plugin.
Simulates cartridge insert/remove events for UI testing without hardware.
"""

import sys
from gi.repository import GLib  # type: ignore
import dbus  # type: ignore
import dbus.service  # type: ignore
from dbus.mainloop.glib import DBusGMainLoop  # type: ignore


class MockCartridgeService(dbus.service.Object):
    def __init__(self):
        bus_name = dbus.service.BusName(
            "org.opengamepadui.Cartridge",
            bus=dbus.SessionBus(),
        )
        super().__init__(bus_name, "/org/opengamepadui/Cartridge")
        self.cartridges = {}

    @dbus.service.method("org.opengamepadui.Cartridge", out_signature="a(ss)")
    def GetCartridges(self):
        return list(self.cartridges.values())

    @dbus.service.method(
        "org.opengamepadui.Cartridge",
        in_signature="s",
        out_signature="(ss)",
    )
    def GetCartridge(self, yaml_path):
        if yaml_path in self.cartridges:
            return self.cartridges[yaml_path]
        raise dbus.exceptions.DBusException(
            "Cartridge not found",
            name="org.freedesktop.DBus.Error.Failed",
        )

    @dbus.service.signal("org.opengamepadui.Cartridge", signature="ss")
    def CartridgeInserted(self, yaml_path, mount_point):
        pass

    @dbus.service.signal("org.opengamepadui.Cartridge", signature="ss")
    def CartridgeRemoved(self, yaml_path, mount_point):
        pass

    def insert(self, yaml_path, mount_point):
        self.cartridges[yaml_path] = (yaml_path, mount_point)
        self.CartridgeInserted(yaml_path, mount_point)
        print(f"[INSERT] {yaml_path} @ {mount_point}")

    def remove(self, yaml_path):
        mount_point = self.cartridges.get(yaml_path, (yaml_path, ""))[1]
        self.cartridges.pop(yaml_path, None)
        self.CartridgeRemoved(yaml_path, mount_point)
        print(f"[REMOVE] {yaml_path}")


def main():
    DBusGMainLoop(set_as_default=True)
    service = MockCartridgeService()
    loop = GLib.MainLoop()

    test_yaml = "/tmp/test-cart/cartridge.yaml"
    test_mount = "/tmp/test-cart"

    GLib.timeout_add_seconds(1, lambda: service.insert(test_yaml, test_mount) or False)
    GLib.timeout_add_seconds(5, lambda: service.remove(test_yaml) or False)

    print("Mock DBus service ready: org.opengamepadui.Cartridge")
    print("Auto-insert at 1s, auto-remove at 5s. Ctrl+C to exit.")

    try:
        loop.run()
    except KeyboardInterrupt:
        print("\nExiting mock service")
        loop.quit()
        sys.exit(0)


if __name__ == "__main__":
    main()

#!/usr/bin/python3
"""A pretend Bluetooth service, for tests on a bus of their own (DBUS_SYSTEM_BUS_ADDRESS).

Like the real one it refuses to pair a device when no agent answers its question.
Prints what happens, one line each.
"""
import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SystemBus()
PROPS = "org.freedesktop.DBus.Properties"
ADAPTER = "/org/bluez/hci0"
agent = None


def say(*words):
    print(*words, flush=True)


class Failed(dbus.DBusException):
    _dbus_error_name = "org.bluez.Error.AuthenticationFailed"


class Thing(dbus.service.Object):
    def __init__(self, path, interface, values):
        self.interface, self.values = interface, values
        super().__init__(bus, path)

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.values[name]

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.values if interface == self.interface else {}

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, interface, name, value):
        self.change(name, value)
        if name == "Trusted":
            say("TRUSTED" if value else "NOT TRUSTED", self.name)

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, gone):
        pass

    def change(self, name, value):
        if self.values.get(name) != value:
            self.values[name] = value
            self.PropertiesChanged(self.interface, {name: value}, [])


class Adapter(Thing):
    @dbus.service.method("org.bluez.Adapter1")
    def StartDiscovery(self):
        self.change("Discovering", True)

    @dbus.service.method("org.bluez.Adapter1")
    def StopDiscovery(self):
        self.change("Discovering", False)


class Device(Thing):
    def __init__(self, address, name, icon, question, trusted=False):
        self.question, self.name = question, name
        super().__init__(ADAPTER + "/dev_" + address.replace(":", "_"), "org.bluez.Device1", {
            "Address": address, "Name": name, "Alias": name, "Icon": icon, "Adapter": dbus.ObjectPath(ADAPTER),
            "Paired": False, "Bonded": False, "Trusted": trusted, "Blocked": False, "Connected": False,
            "WakeAllowed": False, "LegacyPairing": False})

    @dbus.service.method("org.bluez.Device1", async_callbacks=("done", "fail"))
    def Pair(self, done, fail):
        self.change("Connected", True)

        def good(answer=None):
            right = {"RequestPinCode": "1234", "RequestPasskey": 4711}.get(self.question)
            if right is not None and answer != right:
                return bad("wrong code " + str(answer))
            self.change("Bonded", True)
            self.change("Paired", True)
            say("PAIRED", self.name)
            done()

        def bad(why):
            self.change("Connected", False)
            say("REFUSED", self.name, "-", why)
            fail(Failed("Authentication Failed"))
        if self.question is None:
            return GLib.timeout_add(300, good)
        if agent is None:
            return bad("No agent available")
        args = [dbus.ObjectPath(self._object_path)]
        if self.question == "RequestConfirmation":
            args.append(dbus.UInt32(42137))
        dbus.Interface(bus.get_object(*agent), "org.bluez.Agent1").get_dbus_method(self.question)(
            *args, reply_handler=good, error_handler=lambda e: bad(e.get_dbus_name()), timeout=60)

    @dbus.service.method("org.bluez.Device1")
    def Connect(self):
        self.change("Connected", True)
        say("CONNECTED", self.name)

    @dbus.service.method("org.bluez.Device1")
    def Disconnect(self):
        self.change("Connected", False)

    @dbus.service.method("org.bluez.Device1")
    def CancelPairing(self):
        pass


class Root(dbus.service.Object):
    @dbus.service.method("org.bluez.AgentManager1", in_signature="os", sender_keyword="sender")
    def RegisterAgent(self, path, capability, sender=None):
        self.known = (sender, path)
        say("AGENT", capability)

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o")
    def RequestDefaultAgent(self, path):
        global agent
        agent = self.known
        say("DEFAULT AGENT")

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o")
    def UnregisterAgent(self, path):
        global agent
        agent = None


class Manager(dbus.service.Object):
    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return {thing._object_path: {thing.interface: thing.values} for thing in things} if plugged else {}

    # Like the real service: whoever was there before it hears of every device.
    @dbus.service.signal("org.freedesktop.DBus.ObjectManager", signature="oa{sa{sv}}")
    def InterfacesAdded(self, path, interfaces):
        pass


plugged = False
things = [
    Adapter(ADAPTER, "org.bluez.Adapter1", {
        "Address": "00:11:22:33:44:55", "Name": "test", "Alias": "test", "Powered": True, "Discoverable": False,
        "DiscoverableTimeout": dbus.UInt32(180), "Pairable": True, "PairableTimeout": dbus.UInt32(0),
        "Discovering": False, "PowerState": "on"}),
    # The mouse was trusted but never paired, as the old menu left it behind.
    Device("AA:00:00:00:00:01", "Test Mouse", "input-mouse", "RequestAuthorization", trusted=True),
    Device("AA:00:00:00:00:02", "Test Speaker", "audio-headphones", None),
    Device("AA:00:00:00:00:03", "Test Phone", "phone", "RequestConfirmation"),
    Device("AA:00:00:00:00:04", "Test Keyboard", "input-keyboard", "RequestPinCode"),
]
root = Root(bus, "/org/bluez")
manager = Manager(bus, "/")
name = dbus.service.BusName("org.bluez", bus)
say("READY")


# The service runs without a stick first; the stick is plugged in some seconds later.
def plug():
    global plugged
    plugged = True
    for thing in things:
        manager.InterfacesAdded(thing._object_path, {thing.interface: thing.values})
    say("PLUGGED IN")


GLib.timeout_add_seconds(8, plug)
GLib.MainLoop().run()

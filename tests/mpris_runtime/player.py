"""Minimal disposable MPRIS service for an isolated session bus."""
import os
from pathlib import Path

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
name = dbus.service.BusName("org.mpris.MediaPlayer2.IslandTest", bus)


class Player(dbus.service.Object):
    def __init__(self):
        super().__init__(name, "/org/mpris/MediaPlayer2")
        self.playback_status = "Paused"

    @dbus.service.signal("org.freedesktop.DBus.Properties", signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface == "org.mpris.MediaPlayer2":
            return {"CanQuit": False, "CanRaise": False, "HasTrackList": False,
                    "Identity": "Island Test", "SupportedUriSchemes": dbus.Array([], signature="s"),
                    "SupportedMimeTypes": dbus.Array([], signature="s")}
        if interface == "org.mpris.MediaPlayer2.Player":
            return {"PlaybackStatus": self.playback_status, "LoopStatus": "None", "Rate": 1.0, "Shuffle": False,
                    "Metadata": dbus.Dictionary({"mpris:trackid": dbus.ObjectPath("/test/track"),
                                                 "mpris:length": dbus.Int64(180000000),
                                                 "xesam:title": "Synthetic Track",
                                                 "xesam:artist": dbus.Array(["Synthetic Artist"], signature="s")}, signature="sv"),
                    "Volume": 1.0, "Position": dbus.Int64(30000000), "MinimumRate": 1.0, "MaximumRate": 1.0,
                    "CanGoNext": True, "CanGoPrevious": True, "CanPlay": True, "CanPause": True,
                    "CanSeek": True, "CanControl": True}
        return {}

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ssv", out_signature="")
    def Set(self, interface, property_name, value):
        if interface != "org.mpris.MediaPlayer2.Player" or property_name not in ("Shuffle", "LoopStatus"):
            raise dbus.exceptions.DBusException("Unsupported property")
        self.record(property_name + ":" + str(value))
        self.PropertiesChanged(interface, {property_name: value}, [])

    def record(self, message):
        with Path(os.environ["ISLAND_MPRIS_LOG"]).open("a") as log:
            log.write(message + "\n")

    @dbus.service.method("org.mpris.MediaPlayer2.Player", in_signature="", out_signature="")
    def PlayPause(self): self.record("PlayPause")

    @dbus.service.method("org.mpris.MediaPlayer2.Player", in_signature="", out_signature="")
    def Play(self):
        self.record("Play")
        self.playback_status = "Playing"
        self.PropertiesChanged("org.mpris.MediaPlayer2.Player", {"PlaybackStatus": "Playing"}, [])

    @dbus.service.method("org.mpris.MediaPlayer2.Player", in_signature="", out_signature="")
    def Pause(self):
        self.record("Pause")
        self.playback_status = "Paused"
        self.PropertiesChanged("org.mpris.MediaPlayer2.Player", {"PlaybackStatus": "Paused"}, [])

    @dbus.service.method("org.mpris.MediaPlayer2.Player", in_signature="", out_signature="")
    def Next(self): self.record("Next")

    @dbus.service.method("org.mpris.MediaPlayer2.Player", in_signature="", out_signature="")
    def Previous(self): self.record("Previous")

    @dbus.service.method("org.mpris.MediaPlayer2.Player", in_signature="x", out_signature="")
    def Seek(self, offset): self.record("Seek:" + str(offset))

    @dbus.service.method("org.mpris.MediaPlayer2.Player", in_signature="ox", out_signature="")
    def SetPosition(self, track, position):
        # Leave the reported position unchanged to simulate a pending seek.
        self.record(f"SetPosition:{track}:{position}")


player = Player()
GLib.MainLoop().run()

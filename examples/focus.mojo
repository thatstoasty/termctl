from std.sys import CompilationTarget

from termctl.event import EventReader, KeyCode
from termctl.terminal import FocusChange, TTY, Mode
from termctl.multiplex import KQueueSelector, SelectSelector, Selector


def handle_events[T: Selector, //](mut reader: EventReader[T]) raises:
    while True:
        var event = reader.read()
        match event:
            case .key(key_event):
                print(key_event.code, end="\r\n")
                if key_event.code == KeyCode.from_string("q"):
                    print("Exiting on 'q' key press.", end="\r\n")
                    break
            case .focus_gained():
                print("Focus gained", end="\r\n")
            case .focus_lost():
                print("Focus lost", end="\r\n")
            case _:
                print("Received event:", event, end="\r\n")


def main() raises -> None:
    print("Enabling focus change tracking...")
    var focus_change = FocusChange.enable()
    print("Focus change tracking enabled. Try switching to another window and back to see the effect.")
    print("Reading events from terminal. Press keys or click mouse (press 'q' to exit)...")
    try:
        var tty = TTY[Mode.RAW]()
        try:
            comptime if CompilationTarget.is_macos():
                var reader = EventReader(KQueueSelector())
                handle_events(reader)
            else:
                var reader = EventReader(SelectSelector())
                handle_events(reader)
        finally:
            tty^.restore()
    finally:
        print("Disabling focus change tracking...")
        focus_change^.disable()
        print("Focus change tracking disabled.")

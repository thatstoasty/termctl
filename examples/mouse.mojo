from std.sys import CompilationTarget

from termctl.event import EventReader, KeyCode
from termctl.multiplex import Selector, SelectSelector, KQueueSelector
from termctl.terminal import TTY, Mode, Mouse


def handle_events[T: Selector, //](mut reader: EventReader[T]) raises -> None:
    while True:
        var event = reader.read()
        match event:
            case .key(key_event):
                print(key_event.code, end="\r\n")
                if key_event.code == KeyCode.from_string("q"):
                    print("Exiting on 'q' key press.", end="\r\n")
                    break
            case .mouse(mouse_event):
                print(mouse_event, end="\r\n")
            case _:
                print(t"Received event: {event}", end="\r\n")


def main() raises -> None:
    print("Reading events from terminal. Press keys or click mouse (press 'q' to exit)...")
    var mouse_capture = Mouse.enable_capture()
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
        mouse_capture^.disable()

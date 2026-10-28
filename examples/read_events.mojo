from std.sys import CompilationTarget

from termctl.event import EventReader, KeyCode
from termctl.terminal import TTY, Mode
from termctl.multiplex import DefaultSelector


def main() raises -> None:
    print("Reading events from terminal. Press keys or click mouse (press 'q' to exit)...")
    var tty = TTY[Mode.RAW]()
    try:
        var reader = EventReader(DefaultSelector())
        while True:
            var event = reader.read()
            match event:
                case .key(key_event):
                    print(key_event.code, end="\r\n")
                    if key_event.code == KeyCode.from_string("q"):
                        print("Exiting on 'q' key press.", end="\r\n")
                        break
                case _:
                    print("Received event:", event, end="\r\n")
    finally:
        tty^.restore()

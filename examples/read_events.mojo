from std.sys import CompilationTarget

from termctl.event import EventReader, Char, KeyEvent
from termctl.terminal import TTY, Mode
from termctl.multiplex import DefaultSelector


def main() raises -> None:
    print("Reading events from terminal. Press keys or click mouse (press 'q' to exit)...")
    var tty = TTY[Mode.RAW]()
    try:
        var reader = EventReader(DefaultSelector())
        while True:
            var event = reader.read()
            if event.isa[KeyEvent]():
                print(event[KeyEvent].code, end="\r\n")
                if event[KeyEvent].code.isa[Char]() and event[KeyEvent].code[Char] == "q":
                    print("Exiting on 'q' key press.", end="\r\n")
                    break
            else:
                print("Received event:", event, end="\r\n")
    finally:
        tty^.restore()

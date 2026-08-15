from mist.color import RGBColor
from termctl.terminal.query import get_background_color, get_terminal_size, has_dark_background
from termctl.terminal.tty import TTY, Mode


def main() raises -> None:
    var color: RGBColor
    var rows: UInt16
    var columns: UInt16
    var is_dark_background: Bool

    var tty = TTY[Mode.RAW]()
    try:
        color = get_background_color()
        columns, rows = get_terminal_size()
        is_dark_background = has_dark_background()
    finally:
        tty^.restore()

    print(t"Parsed color: {color}. Is dark background: {is_dark_background}.")
    print(t"Terminal dimensions: {rows}x{columns}")

from mist.color import Color
from termctl.terminal import TTY, Mode, Cursor, set_cursor_color, get_cursor_color


def main() raises:
    var color: Color
    var tty = TTY[Mode.RAW]()
    try:
        color = get_cursor_color()
    finally:
        tty^.restore()

    print(t"Current cursor color: {color}")
    set_cursor_color(Color.rgb(0x1793D0))
    print("The cursor is blue now!")
    print("Resetting cursor color...")
    set_cursor_color(color)

    # alternatively, using Cursor struct to enforce resetting the color
    var cursor_color = Cursor.set_color(Color.rgb(0xD01793), initial_color=color)
    print("The cursor is pink now!", end="\r\n")
    print("Resetting cursor color...", end="\r\n")
    cursor_color^.reset()

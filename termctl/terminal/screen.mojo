"""Terminal screen, line, and scroll control sequences."""
from mist.color import AnyColor
from termctl.terminal.cursor import clear_screen, cursor_up_sequence
from termctl.terminal.sgr import BEL, CSI, OSC

# Explicit values for EraseLineSeq.
comptime CLEAR_LINE_RIGHT = CSI + "0K"
"""Clears the line to the right of the cursor `CSI + 0 + K = \\x1b[0K`."""
comptime CLEAR_LINE_LEFT = CSI + "1K"
"""Clears the line to the left of the cursor `CSI + 1 + K = \\x1b[1K`."""
comptime CLEAR_LINE = CSI + "2K"
"""Clears the entire line `CSI + 2 + K = \\x1b[2K`."""


def clear_line() -> None:
    """Clears the current line."""
    print(CLEAR_LINE, sep="", end="")


def clear_line_left() -> None:
    """Clears the line to the left of the cursor."""
    print(CLEAR_LINE_LEFT, sep="", end="")


def clear_line_right() -> None:
    """Clears the line to the right of the cursor."""
    print(CLEAR_LINE_RIGHT, sep="", end="")


def clear_lines(n: UInt16) -> None:
    """Clears a given number of lines.

    Args:
        n: The number of lines to CLEAR.
    """
    var movement = (cursor_up_sequence(1) + CLEAR_LINE) * Int(n)
    print(CLEAR_LINE + movement, sep="", end="")


comptime RESTORE_SCREEN = CSI + "?47l"
"""Restores the screen state `CSI + ?47 + l = \\x1b[?47l`."""
comptime SAVE_SCREEN = CSI + "?47h"
"""Saves the screen state `CSI + ?47 + h = \\x1b[?47h`."""


def restore_screen() -> None:
    """Restores a previously saved screen state.

    Pairs with `save_screen`. Do not mix this with the alternate screen
    functions - see the note on `save_screen`.
    """
    print(RESTORE_SCREEN, sep="", end="")


def save_screen() -> None:
    """Saves the screen state.

    This uses the legacy `?47` private mode, which on most terminals also
    switches to the alternate screen buffer. It is therefore a *separate*
    mechanism from `enable_alternate_screen`/`disable_alternate_screen`, which
    use `?1049`. Pair `save_screen` only with `restore_screen`, and
    `enable_alternate_screen` only with `disable_alternate_screen` - crossing
    the two leaves the terminal on the wrong buffer. Prefer `?1049` (the
    alternate screen functions) for new code: it saves the cursor position and
    clears the alternate buffer on entry, which `?47` does not.
    """
    print(SAVE_SCREEN, sep="", end="")


def change_scrolling_region_sequence(top: UInt16, bottom: UInt16) -> String:
    """Sets the scrolling region of the terminal.

    Args:
        top: The top of the scrolling region.
        bottom: The bottom of the scrolling region.

    Returns:
        A string representing the ANSI sequence to change the scrolling region.
    """
    return String(CSI, top, ";", bottom, "r")


def change_scrolling_region(top: UInt16, bottom: UInt16) -> None:
    """Sets the scrolling region of the terminal.

    Args:
        top: The top of the scrolling region.
        bottom: The bottom of the scrolling region.
    """
    print(CSI, top, ";", bottom, "r", sep="", end="")


comptime RESET_SCROLLING_REGION = CSI + "r"
"""Resets the scrolling region to the full screen `CSI + r = \\x1b[r`."""


def reset_scrolling_region() -> None:
    """Resets the scrolling region to cover the full screen."""
    print(RESET_SCROLLING_REGION, sep="", end="")


def insert_lines_sequence(n: UInt16) -> String:
    """Inserts the given number of lines at the top of the scrollable
    region, pushing lines below down.

    Args:
        n: The number of lines to insert.

    Returns:
        A string representing the ANSI sequence to insert lines.
    """
    return String(CSI, n, "L")


def insert_lines(n: UInt16) -> None:
    """Inserts the given number of lines at the top of the scrollable
    region, pushing lines below down.

    Args:
        n: The number of lines to insert.
    """
    print(CSI, n, "L", sep="", end="")


def delete_lines_sequence(n: UInt16) -> String:
    """Deletes the given number of lines, pulling any lines in
    the scrollable region below up.

    Args:
        n: The number of lines to delete.

    Returns:
        A string representing the ANSI sequence to delete lines.
    """
    return String(CSI, n, "M")


def delete_lines(n: UInt16) -> None:
    """Deletes the given number of lines, pulling any lines in
    the scrollable region below up.

    Args:
        n: The number of lines to delete.
    """
    print(CSI, n, "M", sep="", end="")


def set_window_title(title: StringSlice) -> None:
    """Sets the terminal window title.

    Args:
        title: The title to set.
    """
    print(OSC, "2;", title, BEL, sep="", end="")


def resize_terminal(width: UInt, height: UInt) -> None:
    """Resize the terminal to the specified width and height.

    Args:
        width: The new width of the terminal in columns.
        height: The new height of the terminal in rows.
    """
    print(CSI, "8;", height, ";", width, "t", sep="", end="")


comptime RESET_STYLE = CSI + "0m"
"""Resets the terminal style `CSI + 0 + m = \\x1b[0m`."""


def reset_terminal() -> None:
    """Reset the terminal to its default style, removing any active style."""
    print(RESET_STYLE, sep="", end="")


def set_foreground_color(color: AnyColor) -> None:
    """Sets the terminal foreground color.

    Args:
        color: The color to set.
    """
    print(OSC, "10;", color.sequence[False](), BEL, sep="", end="")


def set_background_color(color: AnyColor) -> None:
    """Sets the terminal background color.

    Args:
        color: The color to set.
    """
    print(OSC, "11;", color.sequence[True](), BEL, sep="", end="")


comptime ENABLE_ALTERNATE_SCREEN = CSI + "?1049h"
"""Switches to the alternate screen buffer `CSI + ?1049 + h = \\x1b[?1049h`."""
comptime EXIT_ALTERNATE_SCREEN = CSI + "?1049l"
"""Exits the alternate screen buffer `CSI + ?1049 + l = \\x1b[?1049l`."""


def enable_alternate_screen() -> None:
    """Switches to the alternate screen buffer. The former view can be restored with `disable_alternate_screen`."""
    print(ENABLE_ALTERNATE_SCREEN, sep="", end="")


def disable_alternate_screen() -> None:
    """Exits the alternate screen buffer and returns to the former terminal view."""
    print(EXIT_ALTERNATE_SCREEN, sep="", end="")


@fieldwise_init
@explicit_destroy("Calling `disable()` is required to exit the alternate screen and restore normal terminal behavior.")
struct AlternateScreen(Deinitable where False, Movable):
    """Linear struct to enable the alternate screen on creation and guarantee exit on destruction."""

    def disable(deinit self) -> None:
        """Disables the alternate screen and returns to the former terminal view."""
        disable_alternate_screen()


struct Screen(ImplicitlyCopyable):
    """A namespace for screen-related functions."""

    @staticmethod
    def enable_alternate_screen() -> AlternateScreen:
        """Enables the alternate screen and returns an `AlternateScreen` instance, which will disable the alternate screen on destruction.

        Returns:
            An `AlternateScreen` instance that disables it when destroyed.
        """
        enable_alternate_screen()
        return AlternateScreen()

    @staticmethod
    def save() -> None:
        """Saves the screen state."""
        save_screen()

    @staticmethod
    def restore() -> None:
        """Restores the screen state."""
        restore_screen()

    @staticmethod
    def change_scrolling_region(top: UInt16, bottom: UInt16) -> None:
        """Sets the scrolling region of the terminal.

        Args:
            top: The top of the scrolling region.
            bottom: The bottom of the scrolling region.
        """
        change_scrolling_region(top, bottom)

    @staticmethod
    def insert_lines(n: UInt16) -> None:
        """Inserts the given number of lines at the top of the scrollable
        region, pushing lines below down.

        Args:
            n: The number of lines to insert.
        """
        insert_lines(n)

    @staticmethod
    def delete_lines(n: UInt16) -> None:
        """Deletes the given number of lines, pulling any lines in
        the scrollable region below up.

        Args:
            n: The number of lines to delete.
        """
        delete_lines(n)

    @staticmethod
    def set_foreground_color(color: AnyColor) -> None:
        """Sets the terminal foreground color.

        Args:
            color: The color to set.
        """
        set_foreground_color(color)

    @staticmethod
    def set_background_color(color: AnyColor) -> None:
        """Sets the terminal background color.

        Args:
            color: The color to set.
        """
        set_background_color(color)

    @staticmethod
    def reset() -> None:
        """Resets the terminal style to default, removing any active style."""
        reset_terminal()

    @staticmethod
    def clear_line() -> None:
        """Clears the current line."""
        clear_line()

    @staticmethod
    def clear_lines(n: UInt16) -> None:
        """Clears a given number of lines.

        Args:
            n: The number of lines to CLEAR.
        """
        clear_lines(n)

    @staticmethod
    def disable_alternate_screen() -> None:
        """Exits the alternate screen buffer and returns to the former terminal view.

        Prefer `Screen.enable_alternate_screen`, which returns an
        `AlternateScreen` value the compiler requires you to `disable()`. This
        is the unguarded counterpart, for when the enable and exit happen in
        places that cannot share a value.
        """
        disable_alternate_screen()

    @staticmethod
    def clear() -> None:
        """Clears the visible portion of the terminal and homes the cursor."""
        clear_screen()

    @staticmethod
    def clear_line_left() -> None:
        """Clears the line to the left of the cursor."""
        clear_line_left()

    @staticmethod
    def clear_line_right() -> None:
        """Clears the line to the right of the cursor."""
        clear_line_right()

    @staticmethod
    def reset_scrolling_region() -> None:
        """Resets the scrolling region to cover the full screen."""
        reset_scrolling_region()

    @staticmethod
    def set_window_title(title: StringSlice) -> None:
        """Sets the terminal window title.

        Args:
            title: The title to set.
        """
        set_window_title(title)

    @staticmethod
    def resize(width: UInt, height: UInt) -> None:
        """Resize the terminal to the specified width and height.

        Args:
            width: The new width of the terminal in columns.
            height: The new height of the terminal in rows.
        """
        resize_terminal(width, height)

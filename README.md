# termctl

`termctl` is a Terminal application toolkit that enables you to:

* Control terminal screen and cursor behavior.
* Read terminal events such as key presses and mouse events.

![Mojo Version](https://img.shields.io/badge/Mojo%F0%9F%94%A5-1.0.0-orange)
![Build Status](https://github.com/thatstoasty/termctl/actions/workflows/build.yml/badge.svg)
![Test Status](https://github.com/thatstoasty/termctl/actions/workflows/test.yml/badge.svg)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

![Example](https://github.com/thatstoasty/termctl/blob/main/doc/images/hello_world.png)

## Attributions

This project was inspired by:

* [Crossterm](https://github.com/crossterm-rs/crossterm)

## Adding the `termctl` package to your project

First, you'll need to enable the `pixi-build` preview by adding this to the `workspace` section of your `pixi.toml` file.

```bash
preview = ["pixi-build"]
```

### Building it from source

There's two ways to build `termctl` from source: directly from the Git repository or by cloning the repository locally.

#### Building from source: Git

Run the following commands in your terminal:

```bash
pixi add termctl --git "https://github.com/thatstoasty/termctl.git" --tag "v0.1.3" && pixi install
```

#### Building from source: Local

```bash
# Clone the repository to your local machine
git clone https://github.com/thatstoasty/termctl.git

# Add the package to your project from the local path
pixi add -s ./path/to/termctl && pixi install
```

## Terminal Control

### TTY

In the `termctl.terminal` package, you can use `TTY` as a high-level interface to manage terminal settings rather than using the `termios` module directly. It captures the terminal's attributes on construction, applies the mode you ask for, and tracks every feature you toggle through it.

`TTY` is a linear type: `restore()` consumes it, and the compiler *requires* you to call it. Anything you turned on - the alternate screen, a hidden cursor, mouse tracking, bracketed paste, a scrolling region - is undone before the original terminal attributes are put back, so an early return or a raised error cannot leave the terminal in raw mode or stuck on the alternate screen.

```mojo
from termctl.terminal.tty import TTY, Mode, Area

def main() raises -> None:
    var area: Area
    var tty = TTY[Mode.RAW]()
    try:
        area = tty.terminal_size()
    finally:
        tty^.restore()
    print("Terminal dimensions:", area.columns, "x", area.rows)
```

`TTY` can also be used as a context manager, where `restore()` runs on block exit. `__enter__` yields a *pointer* to the `TTY` rather than a copy - `with` binds `__enter__`'s result by value, and a copy's mutations would be invisible to `__exit__` - so members are reached through `tty[]`:

```mojo
from termctl.terminal.tty import TTY, Mode

def main() raises -> None:
    with TTY[Mode.RAW]() as tty:
        tty[].alt_screen()
        tty[].hide_cursor()
        # ... draw ...
    # alternate screen exited, cursor shown, terminal attributes restored
```

### Cursor Positioning

The `cursor` module provides functions to control the cursor's position on the terminal. You can alternatively use the `Cursor` struct which provides the same functionality with a more object-oriented interface. It doesn't store any state, it just groups the functions into a commonm namespace for ease of use.

```mojo
from termctl.terminal.cursor import Cursor, move_cursor, save_cursor_position, restore_cursor_position, hide_cursor, show_cursor, cursor_up, cursor_down, cursor_forward, cursor_back, cursor_next_line, cursor_prev_line

def main() raises:
    var row: UInt16 = 5
    var column: UInt16 = 10
    var n: UInt16 = 2

    # Move the cursor to a given position
    move_cursor(row, column)
    Cursor.move_to(row, column)

    # Move the cursor up a given number of lines
    cursor_up(n)
    Cursor.up(n)

    # Move the cursor down a given number of lines
    cursor_down(n)
    Cursor.down(n)

    # Move the cursor forward a given number of cells
    cursor_forward(n)
    Cursor.forward(n)

    # Move the cursor backwards a given number of cells
    cursor_back(n)
    Cursor.back(n)

    # Move the cursor down a given number of lines and place it at the beginning
    # of the line
    cursor_next_line(n)
    Cursor.next_line(n)

    # Move the cursor up a given number of lines and place it at the beginning of
    # the line
    cursor_prev_line(n)
    Cursor.previous_line(n)

    # Save the cursor position
    save_cursor_position()
    Cursor.save_position()

    # Restore a saved cursor position
    restore_cursor_position()
    Cursor.restore_position()

    # Hide and show the cursor
    hide_cursor()
    Cursor.hide()
    show_cursor()
    Cursor.show()
```

### Screen

The `screen` module provides functions to control the terminal screen, such as clearing the screen, changing the scrolling region, and more. You can also use the `Screen` struct, which provides the same functionality with a more object-oriented interface. The one difference is `Screen.enable_alternate_screen`, which returns a linear `AlternateScreen` value that the compiler requires you to `disable()`.

```mojo
from termctl.terminal.cursor import clear_screen
from termctl.terminal.screen import Screen, reset_terminal, restore_screen, save_screen, enable_alternate_screen, disable_alternate_screen, clear_line, clear_line_left, clear_line_right, clear_lines, change_scrolling_region, reset_scrolling_region, insert_lines, delete_lines, set_window_title, resize_terminal

def main() raises:
    var n: UInt16 = 3
    var top: UInt16 = 1
    var bottom: UInt16 = 20

    # Reset the terminal to its default style, removing any active styles
    reset_terminal()
    Screen.reset()

    # Saves the screen state
    save_screen()
    Screen.save()

    # Restores a previously saved screen state
    restore_screen()
    Screen.restore()

    # Switch to the alternate screen and return to the former terminal view
    enable_alternate_screen()
    disable_alternate_screen()
    Screen.disable_alternate_screen()

    # `Screen.enable_alternate_screen` returns a linear `AlternateScreen` value
    # instead, which the compiler requires you to `disable()`
    var alternate_screen = Screen.enable_alternate_screen()
    alternate_screen^.disable()

    # Clear the visible portion of the terminal
    clear_screen()
    Screen.clear()

    # Clear the current line
    clear_line()
    Screen.clear_line()

    # Clear the line to either side of the cursor
    clear_line_left()
    Screen.clear_line_left()
    clear_line_right()
    Screen.clear_line_right()

    # Clear a given number of lines
    clear_lines(n)
    Screen.clear_lines(n)

    # Set the scrolling region of the terminal, then reset it to the full screen
    change_scrolling_region(top, bottom)
    Screen.change_scrolling_region(top, bottom)
    reset_scrolling_region()
    Screen.reset_scrolling_region()

    # Insert the given number of lines at the top of the scrollable region, pushing
    # lines below down
    insert_lines(n)
    Screen.insert_lines(n)

    # Delete the given number of lines, pulling any lines in the scrollable region
    # below up
    delete_lines(n)
    Screen.delete_lines(n)

    # Set the window title, and resize the terminal
    set_window_title("My Application")
    Screen.set_window_title("My Application")
    resize_terminal(80, 24)
    Screen.resize(80, 24)
```

## Example using cursor and screen operations

```mojo
from termctl.terminal.cursor import cursor_back
from termctl.terminal.screen import clear_line_right

def main():
    print("hello", end="")
    cursor_back(2)
    clear_line_right()
```

![Cursor](https://github.com/thatstoasty/termctl/blob/main/doc/tapes/cursor.gif)

### Session

```mojo
from mist.color import RGBColor
from termctl.terminal.cursor import set_cursor_color
from termctl.terminal.screen import set_window_title, set_foreground_color, set_background_color

def main() raises:
    var title = "My Application"
    var color = RGBColor(0x1793D0)

    # Sets the terminal window title
    set_window_title(title)

    # Sets the default foreground color
    set_foreground_color(color)

    # Sets the default background color
    set_background_color(color)

    # Sets the cursor color
    set_cursor_color(color)
```

### Mouse

```mojo
from termctl.terminal.mouse import Mouse, enable_mouse_press, disable_mouse_press, enable_mouse, disable_mouse, enable_mouse_hilite, disable_mouse_hilite, enable_mouse_cell_motion, disable_mouse_cell_motion, enable_mouse_all_motion, disable_mouse_all_motion

def main() raises:
    # Enable X10 mouse mode, only button press events are sent
    enable_mouse_press()

    # Disable X10 mouse mode
    disable_mouse_press()

    # Enable Mouse Tracking mode
    enable_mouse()

    # Disable Mouse Tracking mode
    disable_mouse()

    # Enable Hilite Mouse Tracking mode
    enable_mouse_hilite()

    # Disable Hilite Mouse Tracking mode
    disable_mouse_hilite()

    # Enable Cell Motion Mouse Tracking mode
    enable_mouse_cell_motion()

    # Disable Cell Motion Mouse Tracking mode
    disable_mouse_cell_motion()

    # Enable All Motion Mouse mode
    enable_mouse_all_motion()

    # `Mouse.enable_capture` enables all-motion tracking *and* SGR extended mode,
    # and returns a linear value the compiler requires you to `disable()`.
    # Without SGR mode the terminal uses the X10 encoding, which cannot report
    # positions past column/row 223.
    var mouse_capture = Mouse.enable_capture()

    # Disable All Motion Mouse mode
    disable_mouse_all_motion()
    mouse_capture^.disable()
```

### Bracketed Paste

```mojo
from termctl.terminal.paste import BracketedPaste, enable_bracketed_paste, disable_bracketed_paste

def main() raises:
    # Enables bracketed paste mode
    enable_bracketed_paste()
    var paste = BracketedPaste.enable()

    # Disables bracketed paste mode
    disable_bracketed_paste()
    paste^.disable()
```

### Terminal Querying

The `termctl.terminal.query` module provides functions to query terminal properties such as size, color support, and more.

```mojo
from termctl.terminal.query import query_osc
from termctl.terminal.tty import TTY, Mode

def main() raises -> None:
    var tty = TTY[Mode.RAW]()
    try:
        var xterm_background_color = query_osc("11;?")
    finally:
        tty^.restore()
```

## Reading Terminal Events

`termctl` provides an `EventReader` struct that allows you to read events from the terminal, such as key presses, mouse events, and focus gained/lost.

```mojo
from std.sys import CompilationTarget

from termctl.event.read import EventReader
from termctl.terminal.tty import TTY, Mode
from termctl.event.event import Char, KeyEvent

def main() raises -> None:
    print("Reading events from terminal. Press keys or click mouse (press 'q' to exit)...")
    comptime if CompilationTarget.is_macos():
        from termctl.multiplex.kqueue import KQueueSelector
        var tty = TTY[Mode.RAW]()
        try:
            var reader = EventReader[KQueueSelector](KQueueSelector())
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
    else:
        from termctl.multiplex.select import SelectSelector
        var tty = TTY[Mode.RAW]()
        try:
            var reader = EventReader[SelectSelector](SelectSelector())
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
```

## TODO

* Get terminal resizing to work.
* Add more terminal query examples.
* Fix show/hide cursor.

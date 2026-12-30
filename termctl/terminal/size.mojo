"""Measuring the terminal's dimensions.

`ioctl(TIOCGWINSZ)` asks the kernel directly, so there is no round trip to the
terminal and nothing to read back. That makes it cheap enough to call whenever
the size is wanted, which in turn means a resize needs no signal handler to
notice -- the next query simply returns the new size.

`ioctl` is variadic in C, so the call declares how many of its arguments are
fixed. Without that the pointer is passed in a register where the callee
expects the stack, and the call fails with `EFAULT`.
"""

from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import c_int, c_ulong, external_call
from std.memory import MutPointer
from std.sys import CompilationTarget


comptime _TIOCGWINSZ = 0x4008_7468 if CompilationTarget.is_macos() else 0x5413
"""The request number for reading a terminal's window size."""


@fieldwise_init
struct Size(Copyable, Equatable, Movable, TrivialRegisterPassable, Writable):
    """The terminal's dimensions, in character cells."""

    var columns: UInt16
    """How many columns wide."""
    var rows: UInt16
    """How many rows tall."""

    def __eq__(self, other: Self) -> Bool:
        """Checks equality with another size.

        Args:
            other: The other size to compare with.

        Returns:
            True if both dimensions match.
        """
        return self.columns == other.columns and self.rows == other.rows

    def write_to(self, mut writer: Some[Writer]):
        """Writes the size as `columns x rows`.

        Args:
            writer: The writer to write to.
        """
        writer.write(self.columns, "x", self.rows)


@fieldwise_init
struct _WinSize(Copyable):
    """Mirrors C's `struct winsize`, which `TIOCGWINSZ` fills in."""

    var rows: UInt16
    """Rows, as `ws_row`."""
    var columns: UInt16
    """Columns, as `ws_col`."""
    var x_pixels: UInt16
    """Width in pixels, as `ws_xpixel`. Usually zero."""
    var y_pixels: UInt16
    """Height in pixels, as `ws_ypixel`. Usually zero."""

    def __init__(out self):
        """Creates a zeroed structure for the kernel to fill in."""
        self.rows = 0
        self.columns = 0
        self.x_pixels = 0
        self.y_pixels = 0


def _ioctl[origin: MutOrigin, //](fd: c_int, request: c_ulong, out_size: MutPointer[_WinSize, origin]) -> c_int:
    """Calls C's `ioctl` with a `winsize` output parameter.

    Parameters:
        origin: Origin of the mutable output pointer.

    Args:
        fd: The file descriptor to query.
        request: The ioctl request number.
        out_size: Filled in by the kernel.

    Returns:
        Zero on success, or -1 on failure.

    #### C Function:
    ```c
    int ioctl(int fildes, unsigned long request, ...);
    ```
    """
    # Two fixed arguments; the rest are variadic and must be passed as such.
    return external_call["ioctl", c_int, num_fixed_args=2](fd, request, out_size)


def terminal_size(file_descriptor: RawFileDescriptor) -> Optional[Size]:
    """Reads the dimensions of the terminal behind a file descriptor.

    Cheap enough to call per frame: it is one syscall and touches neither the
    terminal nor the input stream.

    Args:
        file_descriptor: The descriptor to query. Must refer to a terminal.

    Returns:
        The size, or None if the descriptor is not a terminal.
    """
    var winsize = _WinSize()
    if _ioctl(c_int(raw_fd(file_descriptor)), c_ulong(_TIOCGWINSZ), MutPointer(to=winsize)) != 0:
        return None

    # A terminal that reports no size is as useless as one that errors, and
    # zero would silently disable anything sizing itself against it.
    if winsize.columns == 0 or winsize.rows == 0:
        return None

    return Size(winsize.columns, winsize.rows)

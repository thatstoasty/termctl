from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import c_int, external_call, get_errno
from std.testing import TestSuite, assert_equal, assert_false, assert_true

from termctl.event.unix_event_source import TTY_BUFFER_SIZE, _read_from_tty


def _pipe() raises -> Tuple[RawFileDescriptor, RawFileDescriptor]:
    """Create a pipe to stand in for a terminal.

    Returns:
        The read and write ends of a new pipe.

    Raises:
        Error: If `pipe()` fails.
    """
    var fds = Array[c_int, 2](fill=0)
    if external_call["pipe", c_int](fds.unsafe_ptr()) == -1:
        raise Error(t"pipe() failed with errno: {get_errno()}")
    return (RawFileDescriptor(fds[0]), RawFileDescriptor(fds[1]))


def _close(fd: RawFileDescriptor):
    """Close a file descriptor, ignoring failures.

    Args:
        fd: The file descriptor to close.
    """
    _ = external_call["close", c_int](c_int(raw_fd(fd)))


def test_read_returns_byte_count() raises -> None:
    """A read with data available reports how many bytes it got.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    var read_fd, write_fd = _pipe()
    var writer = write_fd
    writer.write_bytes("abc".as_bytes())

    var buffer = Array[UInt8, TTY_BUFFER_SIZE](uninitialized=True)
    var result = _read_from_tty(read_fd, buffer)

    assert_true(Bool(result), "a read with data available should not report would-block")
    assert_equal(result.value(), 3)
    assert_equal(buffer[0], UInt8(ord("a")))
    assert_equal(buffer[2], UInt8(ord("c")))

    _close(read_fd)
    _close(write_fd)


def test_read_reports_eof_distinctly_from_would_block() raises -> None:
    """EOF must be `Some(0)`, not the `None` used for a would-block read.

    Both used to collapse to `0`. Because a selector reports a descriptor at EOF
    as readable forever, treating EOF as would-block spins: wait, read nothing,
    wait again. The event source relies on this distinction to raise instead.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    var read_fd, write_fd = _pipe()
    # Closing every write end puts the read end at end of file.
    _close(write_fd)

    var buffer = Array[UInt8, TTY_BUFFER_SIZE](uninitialized=True)
    var result = _read_from_tty(read_fd, buffer)

    assert_true(Bool(result), "EOF should be reported as a value, not as would-block")
    assert_equal(result.value(), 0)

    _close(read_fd)


def main() raises:
    """Run the TTY read tests.

    Raises:
        Error: If the test suite encounters a failing assertion or runtime error.
    """
    TestSuite.discover_tests[__functions_in_module()]().run()

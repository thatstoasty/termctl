from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import c_int, external_call, get_errno
from std.testing import TestSuite, assert_equal, assert_true, assert_false
from std.time import perf_counter_ns

from termctl.multiplex.event import Event
from termctl.multiplex.select import SelectSelector


def _pipe() raises -> Tuple[RawFileDescriptor, RawFileDescriptor]:
    """Create a pipe, so these tests do not depend on what stdin happens to be.

    Returns:
        The read and write ends of a new pipe.

    Raises:
        Error: If `pipe()` fails.
    """
    var fds = Array[c_int, 2](fill=0)
    if external_call["pipe", c_int](fds.unsafe_ptr()) == -1:
        raise Error(t"pipe() failed with errno: {get_errno()}")
    return (RawFileDescriptor(fds[0]), RawFileDescriptor(fds[1]))


def _write_byte(var fd: RawFileDescriptor):
    """Write a single byte, making the pipe's read end readable.

    Declaring an `external_call["write", ...]` here collides with the stdlib's
    own declaration of that symbol, so go through `RawFileDescriptor` instead.

    Args:
        fd: The write end of the pipe.
    """
    fd.write_bytes("x".as_bytes())


def _close(fd: RawFileDescriptor):
    """Close a file descriptor, ignoring failures.

    Args:
        fd: The file descriptor to close.
    """
    _ = external_call["close", c_int](c_int(raw_fd(fd)))


def _elapsed_micros(start: Int) -> Int:
    """Microseconds elapsed since `start`.

    Args:
        start: A previous `perf_counter_ns()` reading.

    Returns:
        The elapsed time in microseconds.
    """
    return (Int(perf_counter_ns()) - start) // 1000


def test_select_timeout_returns_empty() raises -> None:
    """A timeout is an ordinary outcome, reported as an empty dict, not a raise.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    var read_fd, write_fd = _pipe()
    var selector = SelectSelector()
    selector.register(read_fd, Event.READ)

    # Nothing has been written, so this waits out the full timeout.
    var start = Int(perf_counter_ns())
    var ready = selector.select(200_000)
    var elapsed = _elapsed_micros(start)

    assert_equal(len(ready), 0)
    assert_true(elapsed >= 150_000, String("expected to wait ~200ms, waited ", elapsed, "us"))

    selector.close()
    _close(read_fd)
    _close(write_fd)


def test_select_reports_ready_descriptor() raises -> None:
    """A descriptor with pending data is reported as readable.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    var read_fd, write_fd = _pipe()
    _write_byte(write_fd)

    var selector = SelectSelector()
    selector.register(read_fd, Event.READ)

    var ready = selector.select(0)
    assert_equal(len(ready), 1)
    assert_true(Int(raw_fd(read_fd)) in ready)
    assert_true(Bool(ready[Int(raw_fd(read_fd))] & Event.READ))

    selector.close()
    _close(read_fd)
    _close(write_fd)


def test_select_blocking_timeout_returns_when_ready() raises -> None:
    """A `None` timeout blocks in the kernel rather than polling.

    Passing `None` becomes a null `struct timeval *`. This asserts the null
    pointer is accepted and returns promptly when the descriptor is already
    readable; the CPU cost of the wait is what the change is really about.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    var read_fd, write_fd = _pipe()
    _write_byte(write_fd)

    var selector = SelectSelector()
    selector.register(read_fd, Event.READ)

    var start = Int(perf_counter_ns())
    var ready = selector.select(None)
    var elapsed = _elapsed_micros(start)

    assert_equal(len(ready), 1)
    assert_true(Int(raw_fd(read_fd)) in ready)
    assert_true(elapsed < 1_000_000, String("blocking select should return at once, took ", elapsed, "us"))

    selector.close()
    _close(read_fd)
    _close(write_fd)


def test_select_timeout_of_one_second_or_more() raises -> None:
    """Timeouts >= 1s must be split across `tv_sec`, or `select()` fails EINVAL.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    var read_fd, write_fd = _pipe()
    _write_byte(write_fd)

    var selector = SelectSelector()
    selector.register(read_fd, Event.READ)

    # Readable already, so this returns immediately rather than waiting 2.5s.
    var ready = selector.select(2_500_000)
    assert_equal(len(ready), 1)

    selector.close()
    _close(read_fd)
    _close(write_fd)


def main() raises:
    """Run the select selector tests.

    Raises:
        Error: If the test suite encounters a failing assertion or runtime error.
    """
    TestSuite.discover_tests[__functions_in_module()]().run()

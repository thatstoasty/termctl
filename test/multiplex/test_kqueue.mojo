from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import c_int, external_call, get_errno
from std.testing import TestSuite, assert_equal, assert_true
from std.time import perf_counter_ns

from std import sys

from termctl.multiplex.event import Event
from termctl.multiplex.kqueue import KQueueSelector


def _pipe() raises -> Tuple[RawFileDescriptor, RawFileDescriptor]:
    """Create a pipe, so these tests do not depend on what stdin happens to be.

    `kqueue` rejects EVFILT_READ on character devices such as /dev/null with
    EINVAL, and test runners routinely redirect stdin to one. A pipe is always
    a valid kqueue source, so these tests run everywhere rather than skipping.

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


def test_kqueue_selector_lifecycle() raises -> None:
    """Exercise the basic lifecycle of the kqueue selector.

    Raises:
        Error: If selector creation, registration, polling, unregistration, or
            teardown fails.
    """
    comptime if sys.CompilationTarget.is_macos():
        var read_fd, write_fd = _pipe()
        var selector = KQueueSelector()
        selector.register(read_fd, Event.READ)
        _ = selector.select(0)
        selector.unregister(read_fd, Event.READ)
        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_kqueue_registration_does_not_consume_readiness() raises -> None:
    """Registering must not dequeue an already-pending readiness event.

    `kevent()` applies changes and collects events in the same call. If the
    registration passes a non-zero `nevents`, it dequeues the pending event -
    and since registrations use `EV_CLEAR`, dequeuing clears it, so a descriptor
    that was readable before `register()` would never be reported.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    comptime if sys.CompilationTarget.is_macos():
        var read_fd, write_fd = _pipe()
        # Readable *before* the descriptor is registered.
        _write_byte(write_fd)

        var selector = KQueueSelector()
        selector.register(read_fd, Event.READ)

        var ready = selector.select(0)
        assert_equal(len(ready), 1)
        assert_true(Int(raw_fd(read_fd)) in ready)
        assert_true(Bool(ready[Int(raw_fd(read_fd))] & Event.READ))

        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_kqueue_timeout_returns_empty() raises -> None:
    """A timeout is reported as an empty dict rather than raising.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    comptime if sys.CompilationTarget.is_macos():
        var read_fd, write_fd = _pipe()
        var selector = KQueueSelector()
        selector.register(read_fd, Event.READ)

        var start = Int(perf_counter_ns())
        var ready = selector.select(200_000)
        var elapsed = (Int(perf_counter_ns()) - start) // 1000

        assert_equal(len(ready), 0)
        assert_true(elapsed >= 150_000, String("expected to wait ~200ms, waited ", elapsed, "us"))

        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_kqueue_blocking_timeout_returns_when_ready() raises -> None:
    """A `None` timeout passes a null `timespec` and blocks until ready.

    Raises:
        Error: If the assertions fail or the pipe cannot be created.
    """
    comptime if sys.CompilationTarget.is_macos():
        var read_fd, write_fd = _pipe()
        _write_byte(write_fd)

        var selector = KQueueSelector()
        selector.register(read_fd, Event.READ)

        var start = Int(perf_counter_ns())
        var ready = selector.select(None)
        var elapsed = (Int(perf_counter_ns()) - start) // 1000

        assert_equal(len(ready), 1)
        assert_true(elapsed < 1_000_000, String("blocking select should return at once, took ", elapsed, "us"))

        selector.close()
        _close(read_fd)
        _close(write_fd)


def main() raises:
    """Run the kqueue selector smoke tests.

    Raises:
        Error: If the test suite encounters a failing assertion or runtime error.
    """
    TestSuite.discover_tests[__functions_in_module()]().run()

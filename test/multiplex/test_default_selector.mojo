from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import c_int, external_call, get_errno
from std.testing import TestSuite, assert_equal, assert_true

from termctl.multiplex import DefaultSelector, SelectSelector, Selector
from termctl.multiplex.event import Event


# These run on every platform, against whichever backend the alias picked.
# They also show that it picked the right one: `kqueue` does not exist on
# Linux and `epoll` does not exist on macOS, so a build that used the wrong
# backend would not link, let alone pass.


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


def _close(fd: RawFileDescriptor):
    """Close a file descriptor, ignoring failures.

    Args:
        fd: The file descriptor to close.
    """
    _ = external_call["close", c_int](c_int(raw_fd(fd)))


def _ready_count[T: Selector](mut selector: T, fd: RawFileDescriptor) raises -> Int:
    """Uses a selector only through the trait, as `EventReader[T]` does.

    Parameters:
        T: The selector type.

    Args:
        selector: The selector to use.
        fd: A descriptor to register for reading.

    Returns:
        How many descriptors a non-blocking wait reported.

    Raises:
        Error: If registering or waiting fails.
    """
    selector.register(fd, Event.READ)
    return len(selector.select(0))


def test_default_selector_reports_a_readable_pipe() raises:
    var read_fd, write_fd = _pipe()
    var selector = DefaultSelector()
    selector.register(read_fd, Event.READ)
    assert_equal(len(selector.select(0)), 0)

    write_fd.write_bytes("x".as_bytes())
    var ready = selector.select(0)
    assert_equal(len(ready), 1)
    assert_true(Bool(ready[Int(raw_fd(read_fd))] & Event.READ))

    selector.close()
    _close(read_fd)
    _close(write_fd)


def test_default_selector_works_through_the_trait() raises:
    var read_fd, write_fd = _pipe()
    write_fd.write_bytes("x".as_bytes())

    var selector = DefaultSelector()
    assert_equal(_ready_count(selector, read_fd), 1)

    selector.close()
    _close(read_fd)
    _close(write_fd)


def test_every_backend_can_be_default_constructed() raises:
    # `Selector` now requires a no-argument constructor, and building through
    # the trait alone is what holds a backend to it. The native backend is
    # covered by the alias; `select` exists everywhere, so it is covered on
    # every platform too. Its constructor cannot fail and does not `raise`,
    # which the requirement allows.
    var native = _construct[DefaultSelector]()
    native.close()
    var portable = _construct[SelectSelector]()
    portable.close()


def _construct[T: Selector]() raises -> T:
    """Constructs a selector through the trait alone.

    Parameters:
        T: The selector type.

    Returns:
        A new selector.

    Raises:
        Error: If the backend cannot create its kernel resources.
    """
    return T()


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()

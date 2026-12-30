from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import c_int, external_call, get_errno
from std.testing import TestSuite, assert_equal, assert_false, assert_true
from std.time import perf_counter_ns

from std import sys
from std.sys import size_of

from termctl.multiplex.event import Event
from termctl.multiplex.epoll import EpollEvent, EpollSelector, _NATURAL_LAYOUT, _X86_64_LAYOUT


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

    Args:
        fd: The write end of the pipe.
    """
    fd.write_bytes("x".as_bytes())


def _close(fd: RawFileDescriptor):
    """Close a file descriptor, ignoring failures.

    Args:
        fd: The file descriptor to close.
    """
    _ = external_call["close", c_int](c_int(Int(raw_fd(fd))))


def _elapsed_us(start: Int) -> Int:
    """Microseconds since `start`, a `perf_counter_ns` reading.

    Args:
        start: When the interval began.

    Returns:
        The interval in microseconds.
    """
    return (Int(perf_counter_ns()) - start) // 1000


# ---- Layout: runs everywhere, since a wrong layout fails silently on Linux ----


def test_x86_64_layout_is_packed() raises:
    """On x86_64 glibc packs `struct epoll_event`: 12 bytes, `data` at offset 4."""
    assert_equal(size_of[_X86_64_LAYOUT](), 12)
    var event = _X86_64_LAYOUT(UInt32(5), 4242)
    assert_equal(event.raw[1], UInt32(4242))
    assert_equal(event.raw[2], UInt32(0))


def test_natural_layout_pads_data_to_offset_8() raises:
    """Everywhere else, `data` is naturally aligned: 16 bytes, `data` at offset 8."""
    assert_equal(size_of[_NATURAL_LAYOUT](), 16)
    var event = _NATURAL_LAYOUT(UInt32(5), 4242)
    assert_equal(event.raw[1], UInt32(0))
    assert_equal(event.raw[2], UInt32(4242))


def test_the_target_gets_its_own_layout() raises:
    comptime if sys.CompilationTarget.is_x86():
        assert_equal(size_of[EpollEvent](), 12)
    else:
        assert_equal(size_of[EpollEvent](), 16)


def test_descriptor_round_trips_through_the_event() raises:
    var event = EpollEvent(UInt32(1), 4242)
    assert_equal(event.file_descriptor(), 4242)
    assert_equal(event.events(), UInt32(1))


# ---- Behaviour: Linux only ----


def test_epoll_selector_lifecycle() raises:
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        var selector = EpollSelector()
        selector.register(read_fd, Event.READ)
        assert_equal(len(selector.select(0)), 0)
        selector.unregister(read_fd, Event.READ)
        assert_equal(len(selector.registrations), 0)
        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_readiness_before_registration_is_reported() raises:
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        _write_byte(write_fd)

        var selector = EpollSelector()
        selector.register(read_fd, Event.READ)
        var ready = selector.select(0)
        assert_equal(len(ready), 1)
        assert_true(Bool(ready[Int(raw_fd(read_fd))] & Event.READ))

        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_unread_input_is_reported_again() raises:
    """Level-triggered: data left unread is reported on the next wait too.

    The event reader returns after parsing one event, which can leave bytes in
    the kernel. Edge-triggered readiness would report them once and never again
    until more arrived; this is the property the reader depends on.
    """
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        _write_byte(write_fd)

        var selector = EpollSelector()
        selector.register(read_fd, Event.READ)
        assert_equal(len(selector.select(0)), 1)
        assert_equal(len(selector.select(0)), 1)

        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_every_ready_descriptor_is_reported_correctly() raises:
    """Several events in one wait, each mapped back to its own descriptor.

    This is the test a wrong `struct epoll_event` size fails. The first event
    reads correctly either way; the second is read from the wrong offset.
    """
    comptime if sys.CompilationTarget.is_linux():
        var first_read, first_write = _pipe()
        var second_read, second_write = _pipe()
        var third_read, third_write = _pipe()
        _write_byte(first_write)
        _write_byte(third_write)

        var selector = EpollSelector()
        selector.register(first_read, Event.READ)
        selector.register(second_read, Event.READ)
        selector.register(third_read, Event.READ)

        var ready = selector.select(0)
        assert_equal(len(ready), 2)
        assert_true(Int(raw_fd(first_read)) in ready)
        assert_true(Int(raw_fd(third_read)) in ready)
        assert_false(Int(raw_fd(second_read)) in ready)

        selector.close()
        _close(first_read)
        _close(first_write)
        _close(second_read)
        _close(second_write)
        _close(third_read)
        _close(third_write)


def test_adding_and_removing_events_on_one_descriptor() raises:
    """`epoll` keeps one mask per descriptor, so these go through `EPOLL_CTL_MOD`."""
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        var selector = EpollSelector()

        selector.register(write_fd, Event.WRITE)
        selector.register(write_fd, Event.READ)
        assert_true(selector.registrations[Int(raw_fd(write_fd))] == Event.READ_WRITE)

        # A pipe's write end is writable and never readable.
        var ready = selector.select(0)
        assert_true(ready[Int(raw_fd(write_fd))] == Event.WRITE)

        selector.unregister(write_fd, Event.WRITE)
        assert_true(selector.registrations[Int(raw_fd(write_fd))] == Event.READ)
        assert_equal(len(selector.select(0)), 0)

        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_a_hangup_is_reported_as_readable() raises:
    """With the write end closed, reading gives end of file, so report it."""
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        var selector = EpollSelector()
        selector.register(read_fd, Event.READ)
        _close(write_fd)

        var ready = selector.select(0)
        assert_true(Bool(ready[Int(raw_fd(read_fd))] & Event.READ))

        selector.close()
        _close(read_fd)


def test_a_regular_file_is_always_ready() raises:
    """`epoll_ctl` rejects regular files with EPERM; they must not fail to register."""
    comptime if sys.CompilationTarget.is_linux():
        var file = open("/etc/hosts", "r")
        var fd = RawFileDescriptor(file)

        var selector = EpollSelector()
        selector.register(fd, Event.READ)
        assert_true(Int(raw_fd(fd)) in selector.always_ready)

        # Blocking is requested, but an always-ready descriptor answers at once.
        var start = Int(perf_counter_ns())
        var ready = selector.select(None)
        assert_true(_elapsed_us(start) < 100_000)
        assert_true(ready[Int(raw_fd(fd))] == Event.READ)

        selector.unregister(fd, Event.READ)
        assert_false(Int(raw_fd(fd)) in selector.always_ready)
        selector.close()
        file^.close()


def test_regular_file_does_not_hide_other_readiness() raises:
    comptime if sys.CompilationTarget.is_linux():
        var file = open("/etc/hosts", "r")
        var file_fd = RawFileDescriptor(file)
        var read_fd, write_fd = _pipe()
        _write_byte(write_fd)

        var selector = EpollSelector()
        selector.register(file_fd, Event.READ)
        selector.register(read_fd, Event.READ)

        var ready = selector.select(None)
        assert_equal(len(ready), 2)
        assert_true(Int(raw_fd(read_fd)) in ready)

        selector.close()
        file^.close()
        _close(read_fd)
        _close(write_fd)


def test_unregistering_a_closed_descriptor_does_nothing() raises:
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        var selector = EpollSelector()
        selector.register(read_fd, Event.READ)
        _close(read_fd)

        selector.unregister(read_fd, Event.READ)
        assert_equal(len(selector.registrations), 0)

        selector.close()
        _close(write_fd)


def test_timeout_returns_empty() raises:
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        var selector = EpollSelector()
        selector.register(read_fd, Event.READ)

        var start = Int(perf_counter_ns())
        var ready = selector.select(200_000)
        var elapsed = _elapsed_us(start)

        assert_equal(len(ready), 0)
        assert_true(elapsed >= 150_000, String("expected to wait ~200ms, waited ", elapsed, "us"))

        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_a_sub_millisecond_timeout_still_waits() raises:
    """`epoll_wait` counts milliseconds. Rounding 300us down to 0 would poll."""
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        var selector = EpollSelector()
        selector.register(read_fd, Event.READ)

        var start = Int(perf_counter_ns())
        _ = selector.select(300)
        var elapsed = _elapsed_us(start)
        assert_true(elapsed >= 300, String("a 300us wait returned after ", elapsed, "us"))

        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_blocking_timeout_returns_when_ready() raises:
    comptime if sys.CompilationTarget.is_linux():
        var read_fd, write_fd = _pipe()
        _write_byte(write_fd)

        var selector = EpollSelector()
        selector.register(read_fd, Event.READ)

        var start = Int(perf_counter_ns())
        var ready = selector.select(None)
        var elapsed = _elapsed_us(start)

        assert_equal(len(ready), 1)
        assert_true(elapsed < 1_000_000, String("blocking select should return at once, took ", elapsed, "us"))

        selector.close()
        _close(read_fd)
        _close(write_fd)


def test_closing_twice_does_nothing() raises:
    comptime if sys.CompilationTarget.is_linux():
        var selector = EpollSelector()
        selector.close()
        selector.close()
        assert_equal(selector.epoll_fd, -1)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()

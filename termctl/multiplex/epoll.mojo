"""A `Selector` implementation backed by Linux's `epoll` mechanism.

Level-triggered. The event reader returns as soon as it has parsed one event,
which can leave bytes unread in the kernel. Level-triggered readiness reports
that descriptor again on the next wait; `EPOLLET` would not report it until
more input arrived. (The `kqueue` backend's `EV_CLEAR` looks like the same
risk but is not: Darwin re-arms it when a read changes how much is pending.)

`epoll` refuses regular files. `epoll_ctl` returns `EPERM` for them, since a
regular file is always ready and there is nothing to wait for. Rather than
fail -- which would break `app < input.txt` -- this selector reports such a
descriptor as ready on every call, which is what `select` and `poll` do too.
"""
from std.io import RawFileDescriptor
from termios import raw_fd
from std.collections import Dict, List
from std.ffi import c_int, external_call, get_errno, ErrNo
from std.sys import CompilationTarget

from termctl.multiplex.event import Event
from termctl.multiplex.selector import Selector


comptime EPOLLIN = UInt32(0x001)
"""The descriptor is readable."""
comptime EPOLLOUT = UInt32(0x004)
"""The descriptor is writable."""
comptime EPOLLERR = UInt32(0x008)
"""An error condition. Always reported, whether requested or not."""
comptime EPOLLHUP = UInt32(0x010)
"""The other end hung up. Always reported, whether requested or not."""

comptime EPOLL_CTL_ADD = c_int(1)
"""Register a descriptor."""
comptime EPOLL_CTL_DEL = c_int(2)
"""Deregister a descriptor."""
comptime EPOLL_CTL_MOD = c_int(3)
"""Change the events a registered descriptor is watched for."""

comptime EPOLL_CLOEXEC = c_int(0x80000)
"""Close the epoll descriptor across `exec`. `O_CLOEXEC` on x86_64 and aarch64."""


@fieldwise_init
struct _EpollEventLayout[words: Int, data_word: Int](Copyable):
    """`struct epoll_event`, laid out as 32-bit words.

    The layout differs by architecture. glibc declares the struct
    `__attribute__((packed))` on x86_64 only: there `data` sits unaligned at
    offset 4 and the struct is 12 bytes. Everywhere else, aarch64 included,
    natural alignment pads `data` out to offset 8 and the struct is 16 bytes.

    Words rather than typed fields, because the choice has to be made at
    compile time and a type chosen with `A if cond else B` loses its
    constructors. Only the low half of `data` is used: it carries the
    descriptor, and both targets are little-endian.

    This is 4-byte aligned even where C would align it to 8. The kernel copies
    these to and from user memory byte by byte, so only the size -- which sets
    the stride of the array `epoll_wait` fills -- has to match.

    Parameters:
        words: The struct's size in 32-bit words.
        data_word: Which word holds the low half of `data`.
    """

    var raw: Array[UInt32, Self.words]
    """The struct's bytes. Word 0 is the `EPOLL*` mask."""

    def __init__(out self, events: UInt32, file_descriptor: Int):
        """Create an event for a descriptor.

        Args:
            events: The `EPOLL*` mask.
            file_descriptor: The descriptor, stored in `data`.
        """
        self.raw = Array[UInt32, Self.words](fill=0)
        self.raw[0] = events
        self.raw[Self.data_word] = UInt32(file_descriptor)

    def events(self) -> UInt32:
        """Return the `EPOLL*` mask.

        Returns:
            The mask the kernel reported, or the one this was created with.
        """
        return self.raw[0]

    def file_descriptor(self) -> Int:
        """Return the descriptor stored in `data`.

        Returns:
            The descriptor.
        """
        return Int(self.raw[Self.data_word])


comptime _X86_64_LAYOUT = _EpollEventLayout[3, 1]
"""x86_64: packed, 12 bytes, `data` at offset 4."""
comptime _NATURAL_LAYOUT = _EpollEventLayout[4, 2]
"""Every other architecture: 16 bytes, `data` at offset 8."""

comptime EpollEvent = _EpollEventLayout[
    3 if CompilationTarget.is_x86() else 4,
    1 if CompilationTarget.is_x86() else 2,
]
"""`struct epoll_event` for the target architecture.

Getting this wrong would not fail loudly. The kernel fills an array of these,
so with the wrong size every event after the first is read from the wrong
offset: the wrong descriptor, or garbage.
"""


def _to_epoll_mask(events: Event) -> UInt32:
    """Translate a readiness mask into `EPOLL*` flags.

    Args:
        events: The readiness events to watch for.

    Returns:
        The equivalent `EPOLL*` mask.
    """
    var mask = UInt32(0)
    if events & Event.READ:
        mask |= EPOLLIN
    if events & Event.WRITE:
        mask |= EPOLLOUT
    return mask


def _timeout_milliseconds(timeout: Optional[Int]) -> c_int:
    """Convert a selector timeout in microseconds to `epoll_wait`'s milliseconds.

    Rounds up. A caller pacing frames routinely waits less than a millisecond,
    and rounding that down to zero would turn every such wait into a
    non-blocking poll -- a busy loop. Rounding up oversleeps by under a
    millisecond instead.

    Args:
        timeout: `None` to block, a value of zero or less to poll, otherwise
            the longest wait in microseconds.

    Returns:
        `-1` to block, `0` to poll, otherwise the wait in milliseconds.
    """
    if not timeout:
        return -1
    var microseconds = timeout.value()
    if microseconds <= 0:
        return 0
    var milliseconds = (microseconds + 999) // 1000
    if milliseconds > Int(Int32.max):
        return c_int(Int32.max)
    return c_int(milliseconds)


def _close(fd: c_int) -> c_int:
    """Close a file descriptor.

    Declared exactly as the `kqueue` backend declares it. A C symbol can only
    be declared one way per binary, so the two must not diverge.

    Args:
        fd: The file descriptor to close.

    Returns:
        `0` on success, or `-1` if the call fails.

    #### C Function signature:
    ```c
    int close(int fd);
    ```
    """
    return external_call["close", c_int](fd)


def epoll_create() raises -> Int:
    """Create an epoll instance, raising on failure.

    Returns:
        The epoll file descriptor.

    Raises:
        Error: If `epoll_create1()` fails.

    #### C Function signature:
    ```c
    int epoll_create1(int flags);
    ```
    """
    var fd = external_call["epoll_create1", c_int](EPOLL_CLOEXEC)
    if fd == -1:
        raise Error(t"epoll_create1() failed with errno: {get_errno()}")
    return Int(fd)


def epoll_ctl(epoll_fd: Int, op: c_int, file_descriptor: Int, events: UInt32) raises ErrNo -> None:
    """Add, change, or remove a descriptor's registration.

    Args:
        epoll_fd: The epoll file descriptor.
        op: One of `EPOLL_CTL_ADD`, `EPOLL_CTL_MOD`, or `EPOLL_CTL_DEL`.
        file_descriptor: The descriptor to act on.
        events: The `EPOLL*` mask. Ignored by `EPOLL_CTL_DEL`.

    Raises:
        ErrNo: If `epoll_ctl()` fails.

    #### C Function signature:
    ```c
    int epoll_ctl(int epfd, int op, int fd, struct epoll_event *event);
    ```
    """
    # `EPOLL_CTL_DEL` ignores the event, but kernels before 2.6.9 required a
    # non-null pointer anyway, so one is always passed.
    var event = EpollEvent(events, file_descriptor)
    var result = external_call["epoll_ctl", c_int](c_int(epoll_fd), op, c_int(file_descriptor), Pointer(to=event))
    if result == -1:
        raise get_errno()


def epoll_wait(epoll_fd: Int, mut events: List[EpollEvent], timeout_ms: c_int) raises ErrNo -> Int:
    """Wait for registered descriptors to become ready.

    Args:
        epoll_fd: The epoll file descriptor.
        events: Output buffer. Its length is how many events can be returned.
        timeout_ms: `-1` to block, `0` to poll, otherwise the wait in milliseconds.

    Returns:
        How many entries of `events` were filled. `0` if the timeout elapsed.

    Raises:
        ErrNo: If `epoll_wait()` fails.

    #### C Function signature:
    ```c
    int epoll_wait(int epfd, struct epoll_event *events, int maxevents, int timeout);
    ```
    """
    var result = external_call["epoll_wait", c_int](
        c_int(epoll_fd), events.unsafe_ptr(), c_int(len(events)), timeout_ms
    )
    if result == -1:
        raise get_errno()
    return Int(result)


struct EpollSelector(Movable, Selector):
    """Selector implementation using Linux's `epoll`."""

    var epoll_fd: Int
    """The epoll file descriptor. `-1` once closed."""
    var registrations: Dict[Int, Event]
    """Events watched for each descriptor registered with `epoll`.

    `epoll` keeps one registration per descriptor holding the whole mask, where
    `kqueue` keeps one per filter. So adding or removing a single event means
    rewriting the descriptor's mask, and this is where the current one lives.
    """
    var always_ready: Dict[Int, Event]
    """Descriptors `epoll` refused, reported ready on every call.

    Regular files end up here: see the module documentation.
    """

    def __init__(out self) raises:
        """Create a new epoll-backed selector.

        Raises:
            Error: If `epoll_create1()` fails.
        """
        self.registrations = Dict[Int, Event]()
        self.always_ready = Dict[Int, Event]()
        try:
            self.epoll_fd = epoll_create()
        except e:
            raise Error(t"Failed to initialize EpollSelector: {e}")

    def register(mut self, file_descriptor: RawFileDescriptor, events_to_monitor: Event) raises -> None:
        """Watch a descriptor for readiness, adding to any events already watched.

        Args:
            file_descriptor: The file descriptor to monitor.
            events_to_monitor: Bitmask of readiness events to register.

        Raises:
            Error: If `epoll_ctl()` fails for a reason other than the
                descriptor being a regular file.
        """
        var fd = Int(raw_fd(file_descriptor))
        if fd in self.always_ready:
            self.always_ready[fd] |= events_to_monitor
            return

        var watched = events_to_monitor
        var op = EPOLL_CTL_ADD
        if fd in self.registrations:
            watched |= self.registrations[fd]
            op = EPOLL_CTL_MOD

        try:
            epoll_ctl(self.epoll_fd, op, fd, _to_epoll_mask(watched))
        except errno:
            if errno == ErrNo.EPERM and op == EPOLL_CTL_ADD:
                self.always_ready[fd] = events_to_monitor
                return
            raise Error(t"Failed to register file descriptor {fd} due to `epoll_ctl()` failure with errno: {errno}")

        self.registrations[fd] = watched

    def unregister(mut self, file_descriptor: RawFileDescriptor, events_to_stop: Event) raises -> None:
        """Stop watching a descriptor for some events, or all of them.

        Args:
            file_descriptor: The file descriptor to update.
            events_to_stop: Bitmask of readiness events to remove.

        Raises:
            Error: If `epoll_ctl()` fails for a reason other than the
                descriptor having been closed.
        """
        var fd = Int(raw_fd(file_descriptor))
        if fd in self.always_ready:
            var remaining = Event(self.always_ready[fd].value & ~events_to_stop.value)
            if remaining:
                self.always_ready[fd] = remaining
            else:
                _ = self.always_ready.pop(fd)
            return

        if fd not in self.registrations:
            return

        var remaining = Event(self.registrations[fd].value & ~events_to_stop.value)
        try:
            if remaining:
                epoll_ctl(self.epoll_fd, EPOLL_CTL_MOD, fd, _to_epoll_mask(remaining))
            else:
                epoll_ctl(self.epoll_fd, EPOLL_CTL_DEL, fd, 0)
        except errno:
            # Closing a descriptor removes it from every epoll set by itself, so
            # a descriptor closed before being unregistered is already gone.
            if errno != ErrNo.EBADF and errno != ErrNo.ENOENT:
                raise Error(
                    t"Failed to unregister file descriptor {fd} due to `epoll_ctl()` failure with errno: {errno}"
                )

        if remaining:
            self.registrations[fd] = remaining
        else:
            _ = self.registrations.pop(fd)

    def select(mut self, timeout: Optional[Int]) raises -> Dict[Int, Event]:
        """Wait for registered file descriptors to become ready.

        `epoll_wait` counts in milliseconds, so waits are rounded up to the
        next whole millisecond. See `_timeout_milliseconds`.

        Args:
            timeout: Maximum wait time in microseconds. `None` blocks until an
                event is ready; values less than or equal to zero perform a
                non-blocking poll.

        Returns:
            A dictionary mapping ready file descriptors to their readiness mask.
            Empty if the timeout elapsed before anything became ready.

        Raises:
            Error: If `epoll_wait()` fails.
        """
        var ready = Dict[Int, Event]()
        for entry in self.always_ready.items():
            ready[entry.key] = entry.value

        if len(self.registrations) == 0:
            return ready^

        # Anything always ready is already an answer, so do not wait for more.
        var timeout_ms = _timeout_milliseconds(timeout)
        if len(ready) > 0:
            timeout_ms = 0

        var events = List[EpollEvent](length=len(self.registrations), fill=EpollEvent(0, 0))
        var count: Int
        try:
            count = epoll_wait(self.epoll_fd, events, timeout_ms)
        except errno:
            # A signal -- SIGWINCH, typically -- interrupted the wait. Report
            # nothing and let the caller wait again, as `kqueue` does.
            if errno == ErrNo.EINTR:
                return ready^
            raise Error(t"Failed to wait for events due to `epoll_wait()` failure with errno: {errno}")

        for i in range(count):
            ref event = events[i]
            var fd = event.file_descriptor()
            var watched = self.registrations.get(fd)
            if not watched:
                continue

            # Errors and hangups are reported whatever was asked for. They go
            # to whichever side is watched, so a reader sees end of file and a
            # writer sees its error, rather than both waiting forever.
            var flags = event.events()
            var failed = Bool(flags & (EPOLLERR | EPOLLHUP))
            var result = Event(0)
            if (flags & EPOLLIN or failed) and watched.value() & Event.READ:
                result |= Event.READ
            if (flags & EPOLLOUT or failed) and watched.value() & Event.WRITE:
                result |= Event.WRITE
            if result:
                ready[fd] = result

        return ready^

    def close(mut self) raises -> None:
        """Close the epoll descriptor. Closing twice does nothing.

        Raises:
            Error: If closing the epoll file descriptor fails.
        """
        if self.epoll_fd < 0:
            return

        var fd = self.epoll_fd
        self.epoll_fd = -1
        if _close(c_int(fd)) == -1:
            raise Error(t"Failed to close EpollSelector: close() failed with errno: {get_errno()}")

"""A `Selector` implementation backed by Darwin's `kqueue` mechanism."""
from std.io import RawFileDescriptor
from termios import raw_fd
from std.collections import Dict, List
from std.ffi import c_int, c_uint, c_short, c_ushort, external_call, get_errno, ErrNo
from std.memory import ImmPointer, MutPointer

from termctl.multiplex.event import Event
from termctl.multiplex.selector import Selector


@fieldwise_init
struct TimeSpec(TrivialRegisterPassable, Writable):
    """Represents a POSIX `timespec` value for `kevent`."""

    var tv_sec: Int64
    """Seconds component."""
    var tv_nsec: Int64
    """Nanoseconds component."""

    def __init__(out self):
        """Initialize all fields to zero."""
        self.tv_sec = 0
        self.tv_nsec = 0

    def __init__(out self, microseconds: Int):
        """Convert a microsecond timeout to `timespec`.

        Args:
            microseconds: Timeout in microseconds.

        Returns:
            A `TimeSpec` value representing the same duration.
        """
        if microseconds <= 0:
            return TimeSpec()

        var seconds = microseconds // 1000000
        var remaining_micros = microseconds % 1000000
        return TimeSpec(Int64(seconds), Int64(remaining_micros * 1000))


comptime uintptr_t = UInt
"""Type alias for uintptr_t, used for event identifiers and user data."""
comptime intptr_t = Int
"""Type alias for intptr_t, used for event data."""
comptime c_void = NoneType
"""Type alias for C's void type."""


struct KEvent(ImplicitlyCopyable, Writable):
    """Represents Darwin's `struct kevent`."""

    var ident: uintptr_t
    """Identifier for the event source, typically a file descriptor."""
    var filter: c_short
    """Kernel filter to apply to `ident`."""
    var flags: c_ushort
    """Action and status flags for this event."""
    var fflags: c_uint
    """Filter-specific flags."""
    var data: intptr_t
    """Filter-specific data or returned kernel error code."""
    var udata: Optional[MutPointer[c_void, MutUntrackedOrigin]]
    """Opaque user data."""

    def __init__(
        out self,
        ident: uintptr_t,
        filter: c_short,
        flags: c_ushort,
        fflags: c_uint = 0,
        data: intptr_t = 0,
        udata: Optional[MutPointer[c_void, MutUntrackedOrigin]] = None,
    ):
        """Construct a `KEvent` with the specified field values.

        Args:
            ident: Identifier for the event source, typically a file descriptor.
            filter: Kernel filter to apply to `ident`.
            flags: Action and status flags for this event.
            fflags: Filter-specific flags (default: `0`).
            data: Filter-specific data or returned kernel error code (default: `0`).
            udata: Opaque user data (default: `0`).
        """
        self.ident = ident
        self.filter = filter
        self.flags = flags
        self.fflags = fflags
        self.data = data
        self.udata = udata

    def __init__(out self):
        """Initialize all fields to zero."""
        self.ident = 0
        self.filter = 0
        self.flags = 0
        self.fflags = 0
        self.data = 0
        self.udata = None


comptime EVFILT_READ = Int16(-1)
"""Watch for read readiness."""
comptime EVFILT_WRITE = Int16(-2)
"""Watch for write readiness."""
comptime EV_ADD = UInt16(0x0001)
"""Add an event to the queue."""
comptime EV_DELETE = UInt16(0x0002)
"""Delete an event from the queue."""
comptime EV_ENABLE = UInt16(0x0004)
"""Enable an event."""
comptime EV_CLEAR = UInt16(0x0020)
"""Reset state after the event is returned."""
comptime EV_ERROR = UInt16(0x4000)
"""Kernel reports an error for this event."""


def _kqueue() -> c_int:
    """Create a new kernel event queue.

    Returns:
        A kernel queue file descriptor, or `-1` if the call fails.

    #### C Function signature:
    ```c
    int kqueue(void);
    ```
    """
    return external_call["kqueue", c_int]()


def kqueue() raises -> Int:
    """Create a new kernel event queue, raising on failure.

    Raises:
        Error: If `kqueue()` fails.

    Returns:
        A kernel queue file descriptor.

    #### C Function signature:
    ```c
    int kqueue(void);
    ```
    """
    var queue = _kqueue()
    if queue == -1:
        raise Error(t"kqueue() failed with errno: {get_errno()}")

    return Int(queue)


def _close(fd: c_int) -> c_int:
    """Close a file descriptor.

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


def close(fd: Int32) raises:
    """Close a file descriptor, raising on failure.

    Args:
        fd: The file descriptor to close.

    Raises:
        Error: If `close()` fails.

    #### C Function signature:
    ```c
    int close(int fd);
    ```
    """
    if _close(fd) == -1:
        raise Error(t"close() failed with errno: {get_errno()}")


comptime TimeSpecPointer = Optional[ImmPointer[TimeSpec, ImmUntrackedOrigin]]
"""A nullable `const struct timespec *`. `None` is the null pointer, which tells
`kevent` to block indefinitely rather than time out."""


def _kevent[
    change_origin: ImmOrigin,
    event_origin: MutOrigin,
    //,
](
    queue: c_int,
    changelist: ImmPointer[KEvent, change_origin],
    nchanges: c_int,
    eventlist: MutPointer[KEvent, event_origin],
    nevents: c_int,
    timeout: TimeSpecPointer,
) -> c_int:
    """Call Darwin's `kevent` function.

    Parameters:
        change_origin: Origin of the immutable changelist pointer.
        event_origin: Origin of the mutable output event list pointer.

    Args:
        queue: The kqueue file descriptor.
        changelist: Pointer to the list of changes to apply.
        nchanges: Number of entries in `changelist`.
        eventlist: Pointer to the output buffer for ready events.
        nevents: Number of entries available in `eventlist`.
        timeout: Pointer to the timeout value, or `None` to pass a null pointer
            and block until an event is ready.

    Returns:
        The number of events placed into `eventlist`, `0` on timeout, or `-1` if the call fails.
    """
    return external_call[
        "kevent",
        c_int,
        c_int,
        ImmPointer[KEvent, change_origin],
        c_int,
        MutPointer[KEvent, event_origin],
        c_int,
        TimeSpecPointer,
    ](queue, changelist, nchanges, eventlist, nevents, timeout)


def kevent(
    queue: Int,
    changelist: KEvent,
    nchanges: Int,
    mut eventlist: KEvent,
    nevents: Int,
    var timeout: Optional[TimeSpec],
) raises ErrNo -> Int:
    """Call `kevent`, raising on failure.

    Args:
        queue: The kqueue file descriptor.
        changelist: List of changes to apply.
        nchanges: Number of entries in `changelist`.
        eventlist: Output buffer for ready events.
        nevents: Number of entries available in `eventlist`.
        timeout: Timeout value, or `None` to block until an event is ready.

    Returns:
        The number of events placed into `eventlist`, or `0` if the timeout elapsed.

    Raises:
        Error: If `kevent()` fails.
    """
    # The pointee must outlive the call, so keep it in a named local rather than
    # taking the address of a temporary.
    var timeout_pointer = TimeSpecPointer(None)
    if timeout:
        timeout_pointer = TimeSpecPointer(Pointer(to=timeout.value()).as_imm().unsafe_origin_cast[ImmUntrackedOrigin]())

    var result = _kevent(
        Int32(queue),
        Pointer(to=changelist),
        Int32(nchanges),
        Pointer(to=eventlist),
        Int32(nevents),
        timeout_pointer,
    )

    if result == -1:
        raise get_errno()

    return Int(result)


@fieldwise_init
struct KQueueSelector(Movable, Selector):
    """Selector implementation using Darwin's `kqueue`."""

    var queue: Int
    """Kernel queue file descriptor."""
    var registrations: Dict[Int, Event]
    """Current event mask tracked for each registered file descriptor."""

    def __init__(out self) raises:
        """Create a new kqueue-backed selector.

        Returns:
            None. Initializes `self` in place.

        Raises:
            Error: If `kqueue()` fails.
        """
        self.registrations = Dict[Int, Event]()
        try:
            self.queue = Int(kqueue())
        except e:
            raise Error(t"Failed to initialize KQueueSelector: {e}")

    def register(mut self, file_descriptor: RawFileDescriptor, events_to_monitor: Event) raises -> None:
        """Register a file descriptor with the kernel queue.

        Args:
            file_descriptor: The file descriptor to monitor.
            events_to_monitor: Bitmask of readiness events to register.

        Raises:
            Error: If the kernel rejects the registration change.
        """
        if events_to_monitor & Event.READ:
            self._submit_change(Int(raw_fd(file_descriptor)), EVFILT_READ, EV_ADD | EV_ENABLE | EV_CLEAR)

        if events_to_monitor & Event.WRITE:
            self._submit_change(Int(raw_fd(file_descriptor)), EVFILT_WRITE, EV_ADD | EV_ENABLE | EV_CLEAR)

        if Int(raw_fd(file_descriptor)) in self.registrations:
            self.registrations[Int(raw_fd(file_descriptor))] |= events_to_monitor
        else:
            self.registrations[Int(raw_fd(file_descriptor))] = events_to_monitor

    def unregister(mut self, file_descriptor: RawFileDescriptor, events_to_stop: Event) raises -> None:
        """Unregister specific readiness events for a file descriptor.

        Args:
            file_descriptor: The file descriptor to update.
            events_to_stop: Bitmask of readiness events to remove.

        Raises:
            Error: If the kernel rejects removal of an existing registration.
        """
        if events_to_stop & Event.READ:
            self._delete_change(Int(raw_fd(file_descriptor)), EVFILT_READ)

        if events_to_stop & Event.WRITE:
            self._delete_change(Int(raw_fd(file_descriptor)), EVFILT_WRITE)

        if Int(raw_fd(file_descriptor)) not in self.registrations:
            return

        var remaining = Event(self.registrations[Int(raw_fd(file_descriptor))].value & ~events_to_stop.value)
        if remaining:
            self.registrations[Int(raw_fd(file_descriptor))] = remaining
        else:
            _ = self.registrations.pop(Int(raw_fd(file_descriptor)))

    def select(mut self, timeout: Optional[Int]) raises -> Dict[Int, Event]:
        """Wait for registered file descriptors to become ready.

        Args:
            timeout: Maximum wait time in microseconds. `None` blocks until an
                event is ready; values less than or equal to zero perform a
                non-blocking poll.

        Returns:
            A dictionary mapping ready file descriptors to their readiness mask.
            Empty if the timeout elapsed before anything became ready.

        Raises:
            Error: If `kevent()` fails or returns an event-level error.
        """
        var ready = Dict[Int, Event]()
        if len(self.registrations) == 0:
            return ready^

        var timeout_spec = Optional[TimeSpec](None)
        if timeout:
            timeout_spec = TimeSpec(microseconds=timeout.value())
        var dummy_change = KEvent()
        var empty_event = KEvent()

        var max_events = len(self.registrations) * 2
        var events = List[KEvent](capacity=max_events)
        for _ in range(max_events):
            events.append(empty_event)

        var result: Int

        try:
            result = kevent(
                self.queue,
                dummy_change,
                0,
                events[0],
                max_events,
                timeout_spec^,
            )
        except errno:
            if errno == errno.EINTR:
                return Dict[Int, Event]()
            raise Error(t"Failed to wait for events due to `kevent()` failure with errno: {errno}")

        for idx in range(Int(result)):
            ref event = events[idx]
            if event.flags & EV_ERROR:
                raise Error(t"Failed to wait for events due to `kevent()` returning an event error: {event.data}")

            var file_descriptor = Int(event.ident)
            if event.filter == EVFILT_READ:
                if file_descriptor in ready:
                    ready[file_descriptor] |= Event.READ
                else:
                    ready[file_descriptor] = Event.READ
            elif event.filter == EVFILT_WRITE:
                if file_descriptor in ready:
                    ready[file_descriptor] |= Event.WRITE
                else:
                    ready[file_descriptor] = Event.WRITE

        return ready^

    def close(mut self) raises -> None:
        """Close the underlying kernel queue.

        Raises:
            Error: If closing the kernel queue file descriptor fails.
        """
        if self.queue < 0:
            return

        try:
            close(Int32(self.queue))
        except e:
            raise Error(t"Failed to close KQueueSelector: {e}")

    def _submit_change(mut self, file_descriptor: Int, filter: Int16, flags: UInt16) raises -> None:
        """Submit a single registration change to the kernel queue.

        Args:
            file_descriptor: The file descriptor associated with the change.
            filter: The kernel filter to update.
            flags: The kqueue action flags for the change.

        Raises:
            Error: If `kevent()` fails or the kernel reports an event error.
        """
        var change = KEvent(UInt(file_descriptor), filter, flags)
        var event = KEvent()
        # Registration changes must not block, so pass a zero timeout rather than None.
        var timeout = Optional[TimeSpec](TimeSpec())

        # `nevents` must be 0. With room in the eventlist, `kevent()` also
        # *dequeues* a ready event here - and because registrations use EV_CLEAR,
        # dequeuing it clears it, so a descriptor that was already readable at
        # registration would never be reported by `select()`. With no room, a
        # failed change is reported through errno instead, which `kevent` raises.
        try:
            _ = kevent(
                self.queue,
                change,
                1,
                event,
                0,
                timeout,
            )
        except errno:
            raise Error(t"Failed to submit registration change due to `kevent()` failure with errno: {errno}")

    def _delete_change(mut self, file_descriptor: Int, filter: Int16) raises -> None:
        """Best-effort removal of a single kernel event registration.

        Args:
            file_descriptor: The file descriptor whose registration should be removed.
            filter: The kernel filter to unregister.

        Raises:
            Error: If unregistering fails for reasons other than a missing entry.
        """
        var change = KEvent(UInt(file_descriptor), filter, EV_DELETE)
        var event = KEvent()
        # Deregistration must not block, so pass a zero timeout rather than None.
        var timeout = Optional[TimeSpec](TimeSpec())

        # As in `_submit_change`, `nevents` is 0 so this only applies the change
        # and never dequeues a pending event.
        try:
            _ = kevent(
                self.queue,
                change,
                1,
                event,
                0,
                timeout,
            )
        except errno:
            if errno == errno.ENOENT:
                return
            raise Error(t"Failed to unregister due to `kevent()` failure with errno: {errno}")

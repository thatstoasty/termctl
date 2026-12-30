"""A `Selector` implementation backed by the POSIX `select` system call."""
from std.io import RawFileDescriptor
from termios import raw_fd
from std.collections import BitSet, Set
from std.sys import stdin
from std.memory import MutPointer

import termios.c
from std.ffi import c_int, external_call, get_errno
from termctl.multiplex.event import Event
from termctl.multiplex.selector import Selector


@fieldwise_init
struct TimeValue(Copyable):
    """Represents a time value for the `select` function."""

    var tv_sec: Int64
    """Seconds part of the time value."""
    var tv_usec: Int64
    """Microseconds part of the time value."""


# TODO (Mikhail): Perhaps tune the size of the bitset to a reasonable
# maximum number of file descriptors. On some platforms, it's technically infinity.
# But how many files will reasonably be open at the same time?
comptime FileDescriptorBitSet = BitSet[1024]
"""BitSet for file descriptors, with a size of 1024 bits."""


comptime TimeValuePointer = Optional[Pointer[TimeValue, MutUntrackedOrigin]]
"""A nullable `struct timeval *`. `None` is the null pointer, which tells
`select` to block indefinitely rather than time out."""


def _select[
    read_origin: MutOrigin,
    write_origin: MutOrigin,
    except_origin: MutOrigin,
    write_length: Int,
    except_length: Int,
    //,
](
    nfds: c_int,
    readfds: MutPointer[FileDescriptorBitSet, read_origin],
    writefds: MutPointer[BitSet[write_length], write_origin],
    exceptfds: MutPointer[BitSet[except_length], except_origin],
    timeout: TimeValuePointer,
) -> c_int:
    """Libc POSIX `select` function.

    Parameters:
        read_origin: Origin of the read file descriptor set pointer.
        write_origin: Origin of the write file descriptor set pointer.
        except_origin: Origin of the exception file descriptor set pointer.

    Args:
        nfds: The highest-numbered file descriptor in any of the three sets, plus 1.
        readfds: A pointer to the set of file descriptors to read from.
        writefds: A pointer to the set of file descriptors to write to.
        exceptfds: A pointer to the set of file descriptors to check for exceptions.
        timeout: A pointer to a TimeValue struct to set a timeout, or `None` to
            pass a null pointer and block until a file descriptor is ready.

    Returns:
        The number of file descriptors in the sets, `0` on timeout, or -1 in case of failure.

    #### C Function:
    ```c
    int select(int nfds, fd_set *readfds, fd_set *writefds, fd_set *exceptfds, struct timeval *timeout);
    ```

    #### Notes:
    Reference: https://man7.org/linux/man-pages/man2/select.2.html
    """
    return external_call[
        "select",
        c_int,  # FnName, RetType
    ](nfds, readfds, writefds, exceptfds, timeout)


def select[
    write_length: Int, except_length: Int, //
](
    highest_fd: c_int,
    mut read_fds: FileDescriptorBitSet,
    mut write_fds: BitSet[write_length],
    mut except_fds: BitSet[except_length],
    var timeout: Optional[TimeValue],
) raises -> Int:
    """Libc POSIX `select` function.

    Args:
        highest_fd: The highest-numbered file descriptor in any of the three sets, plus 1.
        read_fds: A pointer to the set of file descriptors to read from.
        write_fds: A pointer to the set of file descriptors to write to.
        except_fds: A pointer to the set of file descriptors to check for exceptions.
        timeout: The maximum time to wait, or `None` to block until a file
            descriptor becomes ready.

    #### C Function Signature:
    ```c
    int select(int nfds, fd_set *readfds, fd_set *writefds, fd_set *exceptfds, struct timeval *timeout);
    ```

    #### Reference
    https://man7.org/linux/man-pages/man2/select.2.html.

    Returns:
        The number of ready file descriptors, or `0` if the timeout elapsed
        first. A timeout is an ordinary outcome, not an error.

    Raises:
        Error: If the underlying `select()` call fails.
    """
    # The pointee must outlive the call, so keep it in a named local rather than
    # taking the address of a temporary.
    var timeout_pointer = TimeValuePointer(None)
    if timeout:
        timeout_pointer = TimeValuePointer(Pointer(to=timeout.value()).unsafe_origin_cast[MutUntrackedOrigin]())

    var result = _select(
        highest_fd,
        Pointer(to=read_fds),
        Pointer(to=write_fds),
        Pointer(to=except_fds),
        timeout_pointer,
    )

    if result == -1:
        var errno = get_errno()
        if errno == errno.EBADF:
            raise Error("[EBADF] An invalid file descriptor was given in one of the sets.")
        elif errno == errno.EINTR:
            raise Error("[EINTR] A signal was caught.")
        elif errno == errno.EINVAL:
            raise Error(
                "[EINVAL] nfds is negative, exceeds the RLIMIT_NOFILE resource limit, or the timeout is invalid"
                " (a negative component, or tv_usec >= 1000000)."
            )
        elif errno == errno.ENOMEM:
            raise Error("[ENOMEM] Unable to allocate memory for internal tables.")
        else:
            raise Error("[UNKNOWN] Unknown error occurred.")

    return Int(result)


@fieldwise_init
struct SelectSelector(Movable, Selector):
    """Selector implementation using the POSIX `select` function."""

    var readers: Set[Int]
    """Set of file descriptors to monitor for read events."""
    var writers: Set[Int]
    """Set of file descriptors to monitor for write events."""
    var _highest_fd: Int
    """Highest file descriptor registered, used to optimize the select call."""

    def __init__(out self):
        """Initialize the SelectSelector.

        This initializes the internal sets for readers and writers, and sets the
        highest file descriptor to 0.

        Returns:
            None. Initializes `self` in place.
        """
        self.readers = Set[Int]()
        self.writers = Set[Int]()
        self._highest_fd = 0

    def register(mut self, file_descriptor: RawFileDescriptor, events_to_monitor: Event) raises -> None:
        """Register a file object.

        Args:
            file_descriptor: File object or file descriptor.
            events_to_monitor: Events to monitor.

        Raises:
            Error: Propagated from the selector contract if a backend-specific
                registration failure occurs.
        """
        if events_to_monitor & Event.READ:
            self.readers.add(Int(raw_fd(file_descriptor)))

        if events_to_monitor & Event.WRITE:
            self.writers.add(Int(raw_fd(file_descriptor)))

        if Int(raw_fd(file_descriptor)) > self._highest_fd:
            self._highest_fd = Int(raw_fd(file_descriptor))

    def unregister(mut self, file_descriptor: RawFileDescriptor, events_to_stop: Event) raises -> None:
        """Unregister a file object.

        Args:
            file_descriptor: File object or file descriptor.
            events_to_stop: Events to stop monitoring.

        Raises:
            Error: Propagated from the selector contract if a backend-specific
                unregistration failure occurs.

        #### Notes:
            If `file_descriptor` is registered but has since been closed this does nothing.
        """
        # TODO (Mikhail): Perhaps change the function signature to accept
        # an event mask to indicate which sets the file descriptor should be removed from.
        if events_to_stop & Event.READ:
            try:
                self.readers.remove(Int(raw_fd(file_descriptor)))
            except:
                # Should only raise KeyError which is fine to skip.
                pass

        if events_to_stop & Event.WRITE:
            try:
                self.writers.remove(Int(raw_fd(file_descriptor)))
            except:
                # Should only raise KeyError which is fine to skip.
                pass

    def select(mut self, timeout: Optional[Int]) raises -> Dict[Int, Event]:
        """Perform the actual selection, until some monitored file objects are
        ready or a timeout expires.

        Args:
            timeout: Maximum wait time, in microseconds. `None` blocks until a
                monitored file descriptor becomes ready; a value <= 0 polls
                without blocking.

        Returns:
            Dictionary of (key, events) for ready file objects
            `events` is a bitwise mask of `EVENT_READ`|`EVENT_WRITE`.
            Empty if the timeout elapsed before anything became ready.

        Raises:
            Error: If the underlying `select()` call fails.
        """
        var tv = Optional[TimeValue](None)
        if timeout:
            # `tv_usec` must stay below 1,000,000 or `select()` fails with EINVAL,
            # so carry whole seconds over into `tv_sec`.
            var micros = timeout.value() if timeout.value() > 0 else 0
            tv = TimeValue(Int64(micros // 1_000_000), Int64(micros % 1_000_000))

        var readers = FileDescriptorBitSet()
        for reader in self.readers:
            readers.set(reader)

        var writers = FileDescriptorBitSet()
        for writer in self.writers:
            writers.set(writer)

        var exceptions = FileDescriptorBitSet()
        var count = select(
            Int32(self._highest_fd + 1),
            readers,
            writers,
            exceptions,
            tv^,
        )

        var ready = Dict[Int, Event]()
        if count == 0:
            # Timed out with nothing ready. Not an error.
            return ready^

        for i in range(readers.size):
            if readers.test(i):
                if i in ready:
                    ready[i] |= Event.READ
                else:
                    ready[i] = Event.READ

        for i in range(writers.size):
            if writers.test(i):
                if i in ready:
                    ready[i] |= Event.WRITE
                else:
                    ready[i] = Event.WRITE

        return ready^

    def close(mut self) raises -> None:
        """Close the selector.

        This must be called to make sure that any underlying resource is freed.

        Raises:
            Error: Propagated from the selector contract if cleanup fails.
        """
        pass

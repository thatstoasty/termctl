"""Unix event source for terminal input handling."""

from std.io import RawFileDescriptor
from termios import raw_fd
from std.sys import stdin
from std.sys._libc_errno import get_errno, ErrNo
from std.collections import Deque
from std.ffi import c_size_t, c_ssize_t, c_int, external_call

from termctl.event.internal import InternalEvent
from termctl.event.source import EventSource
from termctl.event.parser import parse_event
from termctl.event.timeout import PollTimeout
from termctl.multiplex.event import Event as SelectEvent
from termctl.multiplex.selector import Selector
from termctl.event.event import Event, Resize
from termctl.terminal.resize import ResizeWatcher
from termctl.terminal.suspend import SuspendWatcher
from termctl.terminal.size import terminal_size
from termios.tty import is_terminal_raw

# ============================================================================
# Parser for buffering and parsing events
# ============================================================================

comptime TTY_BUFFER_SIZE: Int = 1024
"""Buffer size for TTY reads. 1024 bytes is enough based on testing
showing max reads of ~1022 bytes on macOS/Linux."""


def read[origin: MutOrigin, //](fd: c_int, buf: MutPointer[NoneType, origin], size: c_size_t) raises ErrNo -> c_ssize_t:
    """Libc POSIX `read` function.

    Read `size` bytes from file descriptor `fd` into the buffer `buf`.

    Args:
        fd: A File Descriptor.
        buf: A pointer to a buffer to store the read data.
        size: The number of bytes to read.

    Returns:
        The number of bytes read or -1 in case of failure.

    #### C Function:
    ```c
    ssize_t read(int fildes, void *buf, size_t nbyte);
    ```

    #### Notes:
    Reference: https://man7.org/linux/man-pages/man3/read.3p.html.

    Raises:
        ErrNo: The errno value if the `read()` call fails.
    """
    # Declared with the same types the standard library uses for `read`. A
    # symbol may only be declared one way per binary, and `RawFileDescriptor.read`
    # gets there first whenever both are reachable.
    var result = external_call["read", c_ssize_t](c_int(fd), buf, c_size_t(size))
    if result == -1:
        raise get_errno()
    return result


struct Parser(Movable):
    """Parser for buffering terminal input and producing events.

    The Parser accumulates bytes from TTY reads and attempts to parse them
    into events. It maintains a buffer for incomplete sequences and a queue
    of parsed events.
    """

    var buffer: List[UInt8]
    """Buffer for accumulating bytes of the current escape sequence."""
    var internal_events: Deque[InternalEvent]
    """Queue of parsed internal events."""
    var raw_mode: Bool
    """Whether the terminal being parsed is in raw mode. Controls whether a
    bare `\\n` is reported as Enter (cooked mode) or Ctrl+J (raw mode)."""

    def __init__(out self, raw_mode: Bool = True):
        """Initialize the parser with default buffer sizes.

        Args:
            raw_mode: Whether the terminal being parsed is in raw mode. Sampled
                once here rather than per byte, so it costs no syscalls while parsing.
        """
        self.raw_mode = raw_mode
        # Buffer for -> 1 <- ANSI escape sequence. 256 bytes should be enough
        # for any reasonable escape sequence.
        self.buffer = List[UInt8](capacity=256)
        # TTY_BUFFER_SIZE is 1024 bytes. Assuming average escape sequence
        # length of 8 bytes, we need capacity for ~128 events to avoid
        # reallocations when processing large amounts of data.
        self.internal_events = Deque[InternalEvent](capacity=128)

    def advance[origin: ImmOrigin, //](mut self, buffer: Span[UInt8, origin], more: Bool):
        """Advance the parser with new bytes.

        Processes each byte and attempts to parse complete events.
        Successfully parsed events are added to the internal event queue.

        Args:
            buffer: New bytes to process.
            more: True if more bytes are available (i.e., buffer was full).
        """
        for idx in range(len(buffer)):
            var has_more = idx + 1 < len(buffer) or more
            self.buffer.append(buffer[idx])

            try:
                var maybe_event = parse_event(self.buffer, has_more, self.raw_mode)
                if maybe_event:
                    self.internal_events.append(maybe_event.take())
                    self.buffer.clear()
                # If event is None, keep the buffer and wait for more bytes
            except:
                # Event can't be parsed (not enough parameters, parameter is not a number, ...).
                # Clear the buffer and continue with another sequence.
                self.buffer.clear()

    def next(mut self) -> Optional[InternalEvent]:
        """Get the next parsed event from the queue.

        Returns:
            The next InternalEvent if available, None otherwise.
        """
        if len(self.internal_events) > 0:
            try:
                return self.internal_events.popleft()
            except:
                return None
        return None


def _read_from_tty(
    tty: RawFileDescriptor,
    mut tty_buffer: Array[UInt8, TTY_BUFFER_SIZE],
) raises -> Optional[Int]:
    """Read from a TTY until data is available or the read would block.

    Args:
        tty: The terminal file descriptor to read from.
        tty_buffer: Buffer used to receive the bytes read from the terminal.

    Returns:
        `None` if the read would block, otherwise the number of bytes read.
        `0` bytes means end of file - the terminal has been closed. These are
        distinct outcomes: a would-block read should be waited on again, while
        EOF will never produce another byte, so retrying it spins forever.

    Raises:
        Error: If read fails with an unrecoverable errno.
    """
    while True:
        var bytes_read: c_ssize_t
        try:
            bytes_read = read(
                Int32(raw_fd(tty)),
                tty_buffer.unsafe_ptr().unsafe_bitcast[NoneType](),
                c_size_t(TTY_BUFFER_SIZE),
            )
        except errno:
            # Report a would-block read as None, try again if interrupted, otherwise raise an error.
            if errno == errno.EWOULDBLOCK:
                return None
            elif errno == errno.EINTR:
                continue
            else:
                raise Error(t"Failed to read from TTY, `read()` failed with errno: {errno}")

        if bytes_read >= 0:
            return Int(bytes_read)


struct UnixInternalEventSource[T: Selector](EventSource, Movable):
    """Event source for reading terminal input on Unix systems.

    This struct manages:
    - TTY file descriptor for reading input.
    - Parser for buffering and parsing escape sequences.
    - Selector-based readiness polling.

    Parameters:
        T: The selector implementation used for readiness polling.
    """

    var parser: Parser
    """Parser for buffering and converting bytes to events."""
    var tty_buffer: Array[UInt8, TTY_BUFFER_SIZE]
    """Buffer for reading from TTY."""
    var tty: RawFileDescriptor
    """TTY file descriptor."""
    var selector: Self.T
    """Selector used to multiplex the TTY."""
    var resize: ResizeWatcher
    """Makes terminal resizes readable alongside terminal input."""
    var suspend: SuspendWatcher
    """Makes Ctrl+Z safe, and readable alongside terminal input."""

    def __init__(out self, tty: RawFileDescriptor, var selector: Self.T) raises:
        """Initialize the event source with a specific file descriptor and selector.

        Args:
            tty: The file descriptor to use for reading input.
            selector: The selector backend to use for readiness polling.

        Returns:
            None. Initializes `self` in place.

        Raises:
            Error: If querying the terminal mode fails.
            Error: If registering the TTY with the selector fails.
        """
        # Sample the terminal mode once here instead of on every newline byte
        # during parsing, which previously cost a `tcgetattr` per keystroke.
        self.parser = Parser(raw_mode=is_terminal_raw(tty))
        self.tty_buffer = Array[UInt8, TTY_BUFFER_SIZE](uninitialized=True)
        self.tty = tty
        self.selector = selector^
        self.selector.register(self.tty, SelectEvent.READ)

        # Resizes arrive as a signal, which a selector cannot wait on. The
        # watcher turns them into a readable descriptor that can sit in the
        # same wait as terminal input.
        self.resize = ResizeWatcher()
        self.selector.register(self.resize.read_descriptor, SelectEvent.READ)

        # Ctrl+Z has to restore the terminal before the process stops, which
        # only a signal handler can do; the pipe is how the application hears
        # about it afterwards.
        self.suspend = SuspendWatcher(self.tty)
        self.selector.register(self.suspend.read_descriptor, SelectEvent.READ)

    def __init__(out self, var selector: Self.T) raises:
        """Initialize the event source using stdin and an explicit selector.

        Args:
            selector: The selector backend to use for readiness polling.

        Returns:
            None. Initializes `self` in place.

        Raises:
            Error: If stdin is not a terminal.
            Error: If registering the TTY with the selector fails.
        """
        if not stdin.isatty():
            raise Error("Failed to initialize UnixInternalEventSource: `stdin` is not a terminal")
        self = Self(RawFileDescriptor(0), selector^)

    def try_read(mut self, timeout: Optional[Int]) raises -> Optional[InternalEvent]:
        """Try to read an event with an optional timeout.

        Args:
            timeout: Timeout in microseconds, or None for indefinite wait.

        Raises:
            Error: If an unrecoverable I/O or selector error occurs.
            Error: If the terminal reaches end of file.

        Returns:
            An InternalEvent if one is available, None if timeout elapsed.
        """
        var poll_timeout = PollTimeout(timeout)
        while True:
            var buffered_event = self.parser.next()
            if buffered_event:
                return buffered_event^

            var remaining_timeout = poll_timeout.leftover()
            if remaining_timeout and remaining_timeout.unsafe_value() <= 0:
                break

            # `leftover()` is None exactly when the caller asked for an
            # indefinite wait, so it passes straight through and the selector
            # blocks in the kernel instead of spinning on a zero timeout.
            var ready = self.selector.select(remaining_timeout)

            # A resize is reported before pending input, so an application
            # relayouts before it interprets the keystroke that follows.
            var resized = ready.get(Int(raw_fd(self.resize.read_descriptor)))
            if resized and resized.unsafe_value() & SelectEvent.READ:
                _ = self.resize.drain()
                var size = terminal_size(self.tty)
                if size:
                    return InternalEvent.event(Event.resize(Resize(size.value().columns, size.value().rows)))

            var stopped = ready.get(Int(raw_fd(self.suspend.read_descriptor)))
            if stopped and stopped.unsafe_value() & SelectEvent.READ:
                var resumed = self.suspend.drain()
                if resumed:
                    if resumed.value():
                        return InternalEvent.event(Event.resume())
                    return InternalEvent.event(Event.suspend())

            var status = ready.get(Int(raw_fd(self.tty)))
            if not status:
                continue

            if not status.unsafe_value() & SelectEvent.READ:
                continue

            while True:
                var read_count = _read_from_tty(self.tty, self.tty_buffer)
                if not read_count:
                    # Would block. Wait for readiness again.
                    break

                if read_count.value() == 0:
                    # EOF. The selector will keep reporting this descriptor as
                    # readable forever, so returning here would spin.
                    raise Error("Failed to read from TTY: reached end of file, the terminal has been closed.")

                self.parser.advance(
                    Span(self.tty_buffer)[0 : read_count.value()].as_imm(),
                    read_count.value() == TTY_BUFFER_SIZE,
                )

                var event = self.parser.next()
                if event:
                    return event^
        return None

    def _read_complete(mut self) raises -> Optional[Int]:
        """Read from TTY until buffer is full or would block.

        Returns:
            `None` if the read would block, otherwise the number of bytes read,
            where `0` means end of file.

        Raises:
            Error: If read fails with an unrecoverable errno.
        """
        return _read_from_tty(self.tty, self.tty_buffer)

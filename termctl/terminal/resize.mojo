"""Turning terminal resizes into something a selector can wait on.

A resize arrives as `SIGWINCH`, and a signal handler may only touch
async-signal-safe state -- which rules out queues, allocation, and locks. The
standard answer is the self-pipe: the handler writes one byte to a pipe, and
the event loop waits on the pipe's read end alongside everything else. All the
handler does is `write`, which is async-signal-safe.

The handler needs the pipe's descriptor, and Mojo has no mutable globals, so it
is kept in a named process-global slot. The slot is populated *before* the
handler is installed, so by the time a signal can arrive the lookup is a plain
load rather than a lazy initialisation.

Installing a handler is a process-wide side effect: it replaces whatever was
handling `SIGWINCH` before, and it stays installed once retired -- see
`ResizeWatcher.__deinit__` for why. A retired handler does nothing.

Note that on macOS `signal` sets `SA_RESTART`, so the signal alone does not
reliably interrupt a blocking wait -- the pipe is what actually wakes the
selector. A wait may still return early and empty, since the signal interrupts
`kevent` first; a loop that retries finds the pipe readable on the next pass.
"""

from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import _get_global, c_int, c_size_t, c_ssize_t, external_call
from std.memory import MutPointer
from std.memory.alloc import unsafe_alloc
from std.sys import CompilationTarget


comptime SIGWINCH = 28
"""The window-change signal, on both macOS and Linux."""
comptime _F_SETFL = 4
"""`fcntl` request for setting descriptor flags."""
comptime _O_NONBLOCK = 0x0004 if CompilationTarget.is_macos() else 0x800
"""Flag making reads return rather than block when the pipe is empty.

The value differs between platforms. With the macOS value on Linux the pipe
stays blocking, and `drain`, which reads until the pipe is empty, never
returns from its last read -- so the first resize freezes the application.
"""


def _init_slot() -> Optional[Pointer[NoneType, MutUntrackedOrigin]]:
    """Allocates the process-global descriptor slot.

    Returns:
        A pointer to the slot, holding -1 until a watcher claims it.
    """
    var pointer = unsafe_alloc[Int32](1)
    pointer[] = -1
    return pointer.unsafe_bitcast[NoneType]()


def _destroy_slot(slot: Optional[Pointer[NoneType, MutUntrackedOrigin]]):
    """Frees the process-global descriptor slot.

    Args:
        slot: The slot to free, if it was ever allocated.
    """
    if not slot:
        return
    slot.value().unsafe_bitcast[Int32]().unsafe_free()


def _slot() -> Pointer[Int32, MutUntrackedOrigin]:
    """Returns the process-global slot holding the pipe's write descriptor.

    Returns:
        A pointer to the descriptor, or to -1 when no watcher is installed.
    """
    return _get_global["termctl_resize_pipe", _init_slot, _destroy_slot]().value().unsafe_bitcast[Int32]()


def _on_sigwinch(signum: c_int) abi("C"):
    """Records a resize by writing one byte to the pipe.

    Only `write` is called, which is async-signal-safe. A full pipe means a
    resize is already pending and unread, so a failed write is not an error.

    Args:
        signum: The signal number, unused.
    """
    var descriptor = _slot()[]
    if descriptor < 0:
        return

    var byte = UInt8(1)
    # The signature must match the one the standard library already declares
    # for `write`, or the two conflict when lowering.
    _ = external_call["write", c_ssize_t](
        c_int(descriptor), MutPointer(to=byte).unsafe_bitcast[NoneType](), c_size_t(1)
    )


struct ResizeWatcher(Movable):
    """Makes `SIGWINCH` visible to a selector as a readable descriptor."""

    var read_descriptor: RawFileDescriptor
    """Becomes readable when the terminal has been resized."""
    var write_descriptor: RawFileDescriptor
    """Written to by the signal handler. Not for callers."""

    def __init__(out self) raises:
        """Creates the pipe and installs the handler.

        Raises:
            Error: If the pipe cannot be created.
        """
        var descriptors = Array[Int32, 2](uninitialized=True)
        if external_call["pipe", c_int](descriptors.unsafe_ptr()) != 0:
            raise Error("Failed to create a pipe for resize notifications")

        self.read_descriptor = RawFileDescriptor(descriptors[0])
        self.write_descriptor = RawFileDescriptor(descriptors[1])

        # Draining must never block, or a spurious wake would hang the loop.
        _ = external_call["fcntl", c_int, num_fixed_args=2](c_int(descriptors[0]), c_int(_F_SETFL), c_int(_O_NONBLOCK))

        # Publish before installing, so the handler can never observe -1.
        _slot()[] = descriptors[1]
        _ = external_call["signal", c_int](c_int(SIGWINCH), _on_sigwinch)

    def __deinit__(deinit self):
        """Retires the watcher and closes the pipe.

        The handler itself is left installed. Restoring the default would mean
        naming `SIG_DFL` as a function pointer, and declaring the same `signal`
        symbol with two different signatures does not lower. Clearing the slot
        is enough: the handler sees no descriptor and returns immediately, so
        it costs a branch per resize and touches nothing.
        """
        _slot()[] = -1
        _ = external_call["close", c_int](c_int(raw_fd(self.read_descriptor)))
        _ = external_call["close", c_int](c_int(raw_fd(self.write_descriptor)))

    def drain(mut self) -> Bool:
        """Clears any pending notifications.

        Several resizes can arrive before the loop looks, and they collapse
        into one: what matters is that the size changed, not how often.

        Returns:
            True if at least one resize was pending.
        """
        var sink = Array[UInt8, 64](uninitialized=True)
        var seen = False
        while True:
            # Matches the signature the standard library declares for `read`;
            # a symbol may only be declared one way per binary.
            var count = external_call["read", c_ssize_t](
                raw_fd(self.read_descriptor), sink.unsafe_ptr().unsafe_bitcast[NoneType](), c_size_t(64)
            )
            if count <= 0:
                return seen
            seen = True
            if count < 64:
                return seen

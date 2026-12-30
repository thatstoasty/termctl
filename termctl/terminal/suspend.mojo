"""Suspending to the shell, and coming back, without wrecking the terminal.

Ctrl+Z sends `SIGTSTP`. Left alone, a terminal application stops with the
terminal still in raw mode, still on the alternate screen, and the shell the
user lands in appears broken. Coming back with `fg` is worse: the application
is drawing to a screen whose contents belong to whatever ran in between.

The protocol is fixed by what has to happen while the process is still running:

1. Restore the terminal -- cleanup sequences, then the original attributes.
2. Tell the loop, through the pipe, that a suspend is happening.
3. Put `SIGTSTP` back to its default disposition and re-raise it, so the
   process actually stops. Handling the signal without this leaves it running.
4. On `SIGCONT`, restore raw mode, tell the loop, and re-arm the handler.

Steps 1 and 3 have to be in the handler: once the process is stopped there is
no loop to do them. Everything the handler calls -- `write`, `tcsetattr`,
`sigaction`, `kill` -- is async-signal-safe.

Re-enabling anything beyond raw mode is deliberately left to the application,
which is the only thing that knows what it had turned on. That is what the
`Resume` event is for.
"""

from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import _get_global, c_int, c_size_t, c_ssize_t, external_call
from std.memory import ImmPointer, MutPointer
from std.memory.alloc import unsafe_alloc
from std.sys import CompilationTarget

from termctl.terminal.termination import CLEANUP_SEQUENCE
from termios import Termios, WhenOption, tcgetattr
from termios import c as termios_c


comptime _MACOS = CompilationTarget.is_macos()
"""Whether this build targets macOS, which differs from Linux throughout here."""

comptime SIGTSTP = 18 if _MACOS else 20
"""Terminal stop, as sent by Ctrl+Z. The number differs between platforms."""
comptime SIGCONT = 19 if _MACOS else 18
"""Continue after a stop. Also numbered differently between platforms."""

comptime SIG_DFL = 0
"""The default disposition, as a null handler."""
comptime _F_SETFL = 4
"""`fcntl` request for setting descriptor flags."""
comptime _O_NONBLOCK = 0x0004 if _MACOS else 0x800
"""Flag making reads return rather than block when the pipe is empty.

The value differs between platforms. With the macOS value on Linux the pipe
stays blocking, and `drain` on an empty pipe never returns.
"""
comptime _MAX_CLEANUP = 128
"""Room for the cleanup sequence in the watcher's own storage."""

comptime SUSPEND_BYTE = UInt8(ord("S"))
"""Written to the pipe when the application is about to stop."""
comptime RESUME_BYTE = UInt8(ord("R"))
"""Written to the pipe when it has started again."""

comptime SignalHandlerFn = def(c_int) abi("C") thin
"""A C signal handler. `thin` makes it a plain pointer rather than a closure."""


comptime _TRAILING_BYTES = 8 if _MACOS else 144
"""Everything after the handler, as raw bytes.

macOS is a 4-byte mask then 4-byte flags. Linux is a 128-byte mask, 4-byte
flags, 4 bytes of padding, then an 8-byte restorer -- which glibc fills in
itself, so it is left zero here.
"""

comptime _FLAGS_OFFSET = 4 if _MACOS else 128
"""Where the flags sit within the trailing bytes, which is just past the mask."""


struct SigAction(Copyable):
    """A `struct sigaction`, laid out for the target platform.

    Only the handler and the flags are ever set here, so everything after the
    handler is kept as raw bytes rather than as named fields. That is what lets
    one type cover both layouts: macOS is 16 bytes with a 32-bit mask, Linux is
    152 with a 1024-bit mask and a trailing restorer.

    The handler is a plain word rather than a typed pointer so that zero --
    `SIG_DFL` -- is expressible. `Optional[SignalHandlerFn]` is not a nullable
    pointer: its `None` leaves the slot holding whatever was there.

    The handler is a real field rather than part of the byte array so the
    struct is eight-byte aligned, as the C one is.
    """

    var handler: UInt64
    """The handler's address, or zero for the default disposition."""
    var trailing: Array[UInt8, _TRAILING_BYTES]
    """The mask, flags, and on Linux the padding and restorer."""

    def __init__(out self, *, copy: Self):
        """Copies a disposition.

        Args:
            copy: The disposition to copy.
        """
        self.handler = copy.handler
        self.trailing = Array[UInt8, _TRAILING_BYTES](fill=0)
        for i in range(_TRAILING_BYTES):
            self.trailing[i] = copy.trailing[i]

    def __init__(out self, handler: UInt64 = 0):
        """Creates a disposition with an empty mask and no flags.

        Args:
            handler: The handler's address, or zero for the default.
        """
        self.handler = handler
        self.trailing = Array[UInt8, _TRAILING_BYTES](fill=0)

    def flags(self) -> UInt32:
        """Returns the disposition flags.

        Returns:
            The flags, read from wherever they sit on this platform.
        """
        return self.trailing.unsafe_ptr().unsafe_offset(_FLAGS_OFFSET).unsafe_bitcast[UInt32]()[]

    def set_flags(mut self, value: UInt32):
        """Sets the disposition flags.

        Args:
            value: The flags to set.
        """
        self.trailing.unsafe_ptr().unsafe_offset(_FLAGS_OFFSET).unsafe_bitcast[UInt32]()[] = value


@fieldwise_init
struct _TypedAction(ImplicitlyCopyable):
    """Holds a handler so its address can be read out. Never crosses to C."""

    var handler: SignalHandlerFn


def address_of(handler: SignalHandlerFn) -> UInt64:
    """Returns a handler's address as a plain word.

    Args:
        handler: The handler to take the address of.

    Returns:
        The address, suitable for a `sigaction` handler field.
    """
    var typed = _TypedAction(handler)
    return Pointer(to=typed).unsafe_bitcast[UInt64]()[]


def _sigaction[
    o: MutOrigin, a: ImmOrigin, //
](signum: c_int, action: Optional[ImmPointer[SigAction, a]], out_action: MutPointer[SigAction, o]) -> c_int:
    """Calls C's `sigaction`.

    The pointers keep their real origins. Casting one to an untracked origin
    severs the borrow and lets the struct be destroyed before the call reads
    it, which shows up as a crash on signal delivery rather than here.

    Parameters:
        o: Origin of the mutable output pointer.
        a: Origin of the immutable action pointer.

    Args:
        signum: The signal to act on.
        action: The disposition to install, or None to only query.
        out_action: Filled in with the previous disposition.

    Returns:
        Zero on success, or -1 on failure.
    """
    return external_call["sigaction", c_int](signum, action, out_action)


def _install(signum: Int, handler: UInt64) -> c_int:
    """Installs a disposition without `SA_RESTART`.

    Leaving `SA_RESTART` off is what lets the signal interrupt a blocking wait,
    so the loop notices the pipe on its next pass rather than after its timeout.

    Args:
        signum: The signal to install for.
        handler: The handler's address, or zero for the default.

    Returns:
        Zero on success.
    """
    # Flags are left at zero, which notably excludes SA_RESTART -- whose value
    # differs between platforms, and which is never wanted here anyway.
    var wanted = SigAction(handler)
    var previous = SigAction()
    return _sigaction(c_int(signum), Optional(ImmPointer(to=wanted)), MutPointer(to=previous))


struct _State(Copyable):
    """What the handlers need, in storage that outlives any stack frame."""

    var descriptor: Int32
    """The terminal to restore."""
    var pipe: Int32
    """Where the loop is told what happened."""
    var armed: Bool
    """False before a watcher is installed, and once one is retired."""
    var original: Termios
    """Attributes to restore before stopping."""
    var raw: Termios
    """Attributes to restore on resuming."""
    var cleanup: Array[UInt8, _MAX_CLEANUP]
    """Sequences written before stopping."""
    var cleanup_length: Int32
    """How much of `cleanup` to write."""

    def __init__(out self) raises:
        """Creates a disarmed state.

        Raises:
            Error: If the current terminal attributes cannot be read.
        """
        self.descriptor = -1
        self.pipe = -1
        self.armed = False
        self.original = tcgetattr(RawFileDescriptor(0))
        self.raw = self.original
        self.cleanup = Array[UInt8, _MAX_CLEANUP](fill=0)
        self.cleanup_length = 0


def _init_slot() -> Optional[Pointer[NoneType, MutUntrackedOrigin]]:
    """Allocates the process-global suspend state.

    Returns:
        A pointer to the state, disarmed.
    """
    var pointer = unsafe_alloc[_State](1)
    try:
        pointer[] = _State()
    except:
        # Only reachable when standard input is not a terminal, in which case
        # there is nothing to suspend and the watcher stays disarmed.
        pass
    return pointer.unsafe_bitcast[NoneType]()


def _destroy_slot(slot: Optional[Pointer[NoneType, MutUntrackedOrigin]]):
    """Frees the process-global suspend state.

    Args:
        slot: The slot to free, if it was ever allocated.
    """
    if not slot:
        return
    var pointer = slot.value().unsafe_bitcast[_State]()
    pointer.unsafe_deinit_pointee()
    pointer.unsafe_free()


def _state() -> Pointer[_State, MutUntrackedOrigin]:
    """Returns the process-global suspend state.

    Returns:
        A pointer to the state the handlers read.
    """
    return _get_global["termctl_suspend", _init_slot, _destroy_slot]().value().unsafe_bitcast[_State]()


def _notify(pipe: Int32, byte: UInt8):
    """Writes one byte to the pipe, ignoring a full one.

    Args:
        pipe: The descriptor to write to.
        byte: What to write.
    """
    var value = byte
    _ = external_call["write", c_ssize_t](c_int(pipe), MutPointer(to=value).unsafe_bitcast[NoneType](), c_size_t(1))


def remember_original_attributes(terminal: RawFileDescriptor, attributes: Termios):
    """Records what the terminal looked like before an application changed it.

    Called by `TTY` as it captures them, because that is the only moment they
    are still available: a watcher constructed later sees the terminal already
    in raw mode, and restoring *that* on suspend would leave the shell unusable.

    Args:
        terminal: The terminal the attributes belong to.
        attributes: The attributes to restore before stopping.
    """
    var state = _state()
    state[].descriptor = Int32(raw_fd(terminal))
    state[].original = attributes


def _on_suspend(signum: c_int) abi("C"):
    """Restores the terminal, then genuinely stops the process.

    Args:
        signum: The signal that arrived, unused.
    """
    var state = _state()
    if not state[].armed:
        return

    if state[].cleanup_length > 0:
        _ = external_call["write", c_ssize_t](
            c_int(state[].descriptor),
            state[].cleanup.unsafe_ptr().unsafe_bitcast[NoneType](),
            c_size_t(state[].cleanup_length),
        )
    _ = termios_c.tcsetattr(state[].descriptor, WhenOption.TCSADRAIN.value, ImmPointer(to=state[].original))

    _notify(state[].pipe, SUSPEND_BYTE)

    # Handling the signal is not stopping. Put the default back and re-raise,
    # or the application keeps running and Ctrl+Z appears to do nothing.
    _ = _install(SIGTSTP, SIG_DFL)
    var pid = external_call["getpid", c_int]()
    _ = external_call["kill", c_int](pid, c_int(SIGTSTP))


def _on_resume(signum: c_int) abi("C"):
    """Restores raw mode and re-arms the suspend handler.

    Args:
        signum: The signal that arrived, unused.
    """
    var state = _state()
    if not state[].armed:
        return

    _ = termios_c.tcsetattr(state[].descriptor, WhenOption.TCSADRAIN.value, ImmPointer(to=state[].raw))
    _notify(state[].pipe, RESUME_BYTE)

    # The suspend handler was replaced by the default before re-raising.
    _ = _install(SIGTSTP, address_of(_on_suspend))


struct SuspendWatcher(Movable):
    """Makes Ctrl+Z safe, and visible to a selector as a readable descriptor.

    Only one watcher is effective per process: creating a second replaces the
    first.
    """

    var read_descriptor: RawFileDescriptor
    """Becomes readable when the application has suspended or resumed."""
    var write_descriptor: RawFileDescriptor
    """Written to by the handlers. Not for callers."""

    def __init__(out self, terminal: RawFileDescriptor) raises:
        """Creates the pipe and installs the handlers.

        Args:
            terminal: The terminal to restore and re-raw.

        Raises:
            Error: If the pipe cannot be created.
        """
        var descriptors = Array[Int32, 2](uninitialized=True)
        if external_call["pipe", c_int](descriptors.unsafe_ptr()) != 0:
            raise Error("Failed to create a pipe for suspend notifications")

        self.read_descriptor = RawFileDescriptor(descriptors[0])
        self.write_descriptor = RawFileDescriptor(descriptors[1])
        _ = external_call["fcntl", c_int, num_fixed_args=2](c_int(descriptors[0]), c_int(_F_SETFL), c_int(_O_NONBLOCK))

        var sequence = CLEANUP_SEQUENCE.as_bytes()
        if len(sequence) > _MAX_CLEANUP:
            raise Error("Cleanup sequence is too long for a suspend watcher")

        var state = _state()
        # The descriptor and the original attributes come from `TTY`, which
        # recorded them before it changed anything. Only fall back to this
        # terminal if nothing did.
        if state[].descriptor < 0:
            state[].descriptor = Int32(raw_fd(terminal))
        state[].pipe = descriptors[1]
        state[].cleanup_length = Int32(len(sequence))
        for i in range(len(sequence)):
            state[].cleanup[i] = sequence[i]

        # Captured now, while the application is in whatever mode it wants to
        # come back to. A descriptor that is not a terminal has nothing to
        # restore, and is not worth refusing to construct over.
        try:
            state[].raw = tcgetattr(terminal)
        except:
            pass

        # Armed last, so a signal cannot catch the state half-written.
        state[].armed = True

        _ = _install(SIGTSTP, address_of(_on_suspend))
        _ = _install(SIGCONT, address_of(_on_resume))

    def __deinit__(deinit self):
        """Retires the watcher and closes the pipe.

        The handlers stay installed but see no armed state, so they return
        immediately.
        """
        _state()[].armed = False
        _ = external_call["close", c_int](c_int(raw_fd(self.read_descriptor)))
        _ = external_call["close", c_int](c_int(raw_fd(self.write_descriptor)))

    def drain(mut self) -> Optional[Bool]:
        """Reports what happened, if anything.

        Returns:
            True if the application resumed, False if it suspended, or None if
            nothing is pending. A suspend and its resume cannot be pending at
            once, since the process is stopped in between.
        """
        var sink = Array[UInt8, 16](uninitialized=True)
        var count = external_call["read", c_ssize_t](
            raw_fd(self.read_descriptor), sink.unsafe_ptr().unsafe_bitcast[NoneType](), c_size_t(16)
        )
        if count <= 0:
            return None

        # Report the last byte: several may have queued while stopped, and the
        # most recent is the state the application is actually in.
        return sink[count - 1] == RESUME_BYTE

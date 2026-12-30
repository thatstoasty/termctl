"""Putting the terminal back when the process is killed.

A terminal application that dies to `SIGTERM` or `SIGHUP` without restoring the
terminal leaves the user in raw mode, on the alternate screen, with no cursor --
a shell that appears broken and needs a blind `reset`. `TerminationGuard`
prevents that.

Unlike a resize, this cannot go through a self-pipe: the process is on its way
out and the event loop may never poll again. The handler has to do the work
itself, which is possible because `write` and `tcsetattr` are both
async-signal-safe. It writes the cleanup sequences, restores the terminal
attributes captured when the guard was armed, and exits.

The cleanup sequences are fixed rather than tracked, because every one of them
is harmless when the feature was never enabled: leaving an alternate screen you
are not on, or showing a cursor that is already visible, does nothing. That
removes any need to keep the guard in step with an application's state.

The process exits with `128 + signum` rather than dying by the signal.
Restoring the default disposition and re-raising would mean naming `SIG_DFL` as
a function pointer, which declares `signal` a second way and does not lower. A
shell reports the difference only in wording.
"""

from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import _get_global, c_int, c_size_t, c_ssize_t, external_call
from std.memory import ImmPointer, MutPointer
from std.memory.alloc import unsafe_alloc

from termctl.terminal.cursor import SHOW_CURSOR
from termctl.terminal.mouse import DISABLE_MOUSE, DISABLE_MOUSE_HILITE, DISABLE_MOUSE_PRESS
from termctl.terminal.paste import DISABLE_BRACKETED_PASTE
from termctl.terminal.screen import EXIT_ALTERNATE_SCREEN, RESET_SCROLLING_REGION

from termios import Termios, WhenOption, tcgetattr
from termios import c as termios_c


comptime SIGHUP = 1
"""The terminal went away."""
comptime SIGINT = 2
"""Interrupt. In raw mode this arrives as a keystroke instead, but it can still be sent."""
comptime SIGQUIT = 3
"""Quit. As with interrupt, raw mode delivers the keystroke rather than the signal."""
comptime SIGTERM = 15
"""Polite termination, as sent by `kill`."""

comptime CLEANUP_SEQUENCE = (
    String(DISABLE_MOUSE_HILITE)
    + DISABLE_MOUSE
    + DISABLE_MOUSE_PRESS
    + DISABLE_BRACKETED_PASTE
    + RESET_SCROLLING_REGION
    + EXIT_ALTERNATE_SCREEN
    + SHOW_CURSOR
)
"""Undoes every terminal feature this library can turn on.

Ordered as `TTY.restore` orders it, and every sequence is a no-op when the
feature was not enabled -- so this is safe to write unconditionally.
"""

comptime _MAX_CLEANUP = 128
"""Room for the cleanup sequence, copied into the guard's own storage."""


struct _Restoration(Copyable):
    """What the handler needs, in storage that outlives the stack."""

    var descriptor: Int32
    """The terminal to restore."""
    var armed: Bool
    """False before a guard is installed, and once one has fired."""
    var original: Termios
    """The attributes to put back."""
    var cleanup: Array[UInt8, _MAX_CLEANUP]
    """The sequences to write before restoring attributes."""
    var cleanup_length: Int32
    """How much of `cleanup` to write."""

    def __init__(out self) raises:
        """Creates a disarmed restoration.

        Raises:
            Error: If the current terminal attributes cannot be read.
        """
        self.descriptor = -1
        self.armed = False
        self.original = tcgetattr(RawFileDescriptor(0))
        self.cleanup = Array[UInt8, _MAX_CLEANUP](fill=0)
        self.cleanup_length = 0


def _init_slot() -> Optional[Pointer[NoneType, MutUntrackedOrigin]]:
    """Allocates the process-global restoration slot.

    Returns:
        A pointer to the slot, disarmed.
    """
    var pointer = unsafe_alloc[_Restoration](1)
    try:
        pointer[] = _Restoration()
    except:
        # Only reachable when standard input is not a terminal, in which case
        # there is nothing to restore and the guard stays disarmed.
        pass
    return pointer.unsafe_bitcast[NoneType]()


def _destroy_slot(slot: Optional[Pointer[NoneType, MutUntrackedOrigin]]):
    """Frees the process-global restoration slot.

    Args:
        slot: The slot to free, if it was ever allocated.
    """
    if not slot:
        return
    var pointer = slot.value().unsafe_bitcast[_Restoration]()
    pointer.unsafe_deinit_pointee()
    pointer.unsafe_free()


def _restoration() -> Pointer[_Restoration, MutUntrackedOrigin]:
    """Returns the process-global restoration state.

    Returns:
        A pointer to the state the handler reads.
    """
    return _get_global["termctl_termination", _init_slot, _destroy_slot]().value().unsafe_bitcast[_Restoration]()


def _on_termination(signum: c_int) abi("C"):
    """Restores the terminal and exits.

    Every call here is async-signal-safe: `write`, `tcsetattr` through its raw
    non-raising wrapper, and `_exit`.

    Args:
        signum: The signal that arrived, folded into the exit status.
    """
    var state = _restoration()
    if not state[].armed:
        return

    # Disarm first: a second signal arriving mid-restore must not re-enter.
    state[].armed = False

    if state[].cleanup_length > 0:
        _ = external_call["write", c_ssize_t](
            c_int(state[].descriptor),
            state[].cleanup.unsafe_ptr().unsafe_bitcast[NoneType](),
            c_size_t(state[].cleanup_length),
        )

    # Sequences first, attributes second, matching `TTY.restore`: the escape
    # sequences are written under the mode they were issued in.
    _ = termios_c.tcsetattr(state[].descriptor, WhenOption.TCSADRAIN.value, ImmPointer(to=state[].original))

    _ = external_call["_exit", NoneType](c_int(128 + signum))


def guard_against_termination(descriptor: RawFileDescriptor, original: Termios) raises:
    """Arms terminal restoration for the rest of the process.

    Deliberately a function rather than a guard object. The state it arms is
    process-global, and Mojo destroys a value at its last use -- so a guard
    bound to a variable nobody touches again would be destroyed, and disarm
    itself, before the program it was protecting had even started.

    Arming twice replaces the earlier registration. There is no need to disarm
    on a normal exit: the application restores the terminal itself, and the
    cleanup sequences are no-ops on a terminal already restored.

    Args:
        descriptor: The terminal to restore.
        original: The attributes to put back, as captured before the
            application changed them.

    Raises:
        Error: If the cleanup sequence does not fit in the guard's storage.
    """
    var sequence = CLEANUP_SEQUENCE.as_bytes()
    if len(sequence) > _MAX_CLEANUP:
        raise Error("Cleanup sequence is too long for a termination guard")

    var state = _restoration()
    state[].descriptor = Int32(raw_fd(descriptor))
    state[].original = original
    state[].cleanup_length = Int32(len(sequence))
    for i in range(len(sequence)):
        state[].cleanup[i] = sequence[i]

    # Armed last, so a signal cannot catch the state half-written.
    state[].armed = True

    _ = external_call["signal", c_int](c_int(SIGHUP), _on_termination)
    _ = external_call["signal", c_int](c_int(SIGINT), _on_termination)
    _ = external_call["signal", c_int](c_int(SIGQUIT), _on_termination)
    _ = external_call["signal", c_int](c_int(SIGTERM), _on_termination)


def stop_guarding_termination():
    """Disarms terminal restoration.

    The handlers stay installed, as with `ResizeWatcher`: a disarmed handler
    returns immediately, and reinstalling the default disposition would declare
    `signal` a second way. Rarely needed -- a process that is about to hand the
    terminal to something else is the main case.
    """
    _restoration()[].armed = False

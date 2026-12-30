from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import c_int, c_size_t, c_ssize_t, external_call
from std.memory import MutPointer
from std.testing import TestSuite, assert_equal, assert_false, assert_true

from std.sys import CompilationTarget

from termctl.terminal.suspend import RESUME_BYTE, SIGCONT, SIGTSTP, SUSPEND_BYTE, SigAction, SuspendWatcher, _state


def _write(descriptor: RawFileDescriptor, byte: UInt8):
    """Puts a byte in the pipe, standing in for a signal handler.

    The handlers themselves are not exercised here: raising `SIGTSTP` would
    stop the test runner, and raising `SIGCONT` would reapply saved terminal
    attributes to whatever terminal the runner is attached to.

    Args:
        descriptor: The pipe to write to.
        byte: What to write.
    """
    var value = byte
    _ = external_call["write", c_ssize_t](
        raw_fd(descriptor), MutPointer(to=value).unsafe_bitcast[NoneType](), c_size_t(1)
    )


def _is_nonblocking(descriptor: RawFileDescriptor) -> Bool:
    """Asks the kernel, rather than the module, whether reads can block.

    Compared against the platform's own `O_NONBLOCK`, written out here, rather
    than the module's constant: a wrong constant would otherwise agree with
    itself. The check itself cannot block, but the other tests in this file
    drain the pipe, so a regression still hangs the file as a whole -- this is
    the test that says why, when run on its own.

    Args:
        descriptor: The descriptor to inspect.

    Returns:
        True if `O_NONBLOCK` is set on it.
    """
    comptime F_GETFL = 3
    comptime O_NONBLOCK = 0x0004 if CompilationTarget.is_macos() else 0x800
    var flags = external_call["fcntl", c_int, num_fixed_args=2](c_int(raw_fd(descriptor)), c_int(F_GETFL))
    return flags != -1 and (flags & c_int(O_NONBLOCK)) != 0


def test_the_pipe_does_not_block() raises:
    var watcher = SuspendWatcher(RawFileDescriptor(0))
    assert_true(_is_nonblocking(watcher.read_descriptor))
    # Held to here: Mojo destroys a value at its last use, and reading the
    # descriptor would otherwise be that use, closing the pipe before `fcntl`.
    _ = watcher^

def test_nothing_pending_to_begin_with() raises:
    var watcher = SuspendWatcher(RawFileDescriptor(0))
    assert_false(watcher.drain().__bool__())


def test_a_suspend_is_reported_as_false() raises:
    var watcher = SuspendWatcher(RawFileDescriptor(0))
    _write(watcher.write_descriptor, SUSPEND_BYTE)

    var seen = watcher.drain()
    assert_true(seen.__bool__())
    assert_false(seen.value())


def test_a_resume_is_reported_as_true() raises:
    var watcher = SuspendWatcher(RawFileDescriptor(0))
    _write(watcher.write_descriptor, RESUME_BYTE)

    var seen = watcher.drain()
    assert_true(seen.__bool__())
    assert_true(seen.value())


def test_draining_clears_the_pipe() raises:
    var watcher = SuspendWatcher(RawFileDescriptor(0))
    _write(watcher.write_descriptor, SUSPEND_BYTE)
    assert_true(watcher.drain().__bool__())
    assert_false(watcher.drain().__bool__())


def test_the_latest_state_wins() raises:
    # A suspend and its resume can queue together while the process is stopped.
    # What the application needs to know is where it ended up.
    var watcher = SuspendWatcher(RawFileDescriptor(0))
    _write(watcher.write_descriptor, SUSPEND_BYTE)
    _write(watcher.write_descriptor, RESUME_BYTE)

    var seen = watcher.drain()
    assert_true(seen.__bool__())
    assert_true(seen.value())


def test_arming_and_retiring() raises:
    var watcher = SuspendWatcher(RawFileDescriptor(0))
    assert_true(_state()[].armed)

    watcher^.__deinit__()
    assert_false(_state()[].armed)


def test_signal_numbers_match_the_platform() raises:
    # These differ, and getting them wrong installs a handler for the wrong
    # signal -- which fails silently rather than loudly.
    if CompilationTarget.is_macos():
        assert_equal(SIGTSTP, 18)
        assert_equal(SIGCONT, 19)
    else:
        assert_equal(SIGTSTP, 20)
        assert_equal(SIGCONT, 18)


def test_sigaction_layout_matches_the_platform() raises:
    # `struct sigaction` is 16 bytes on macOS with a 32-bit mask, and 152 on
    # Linux with a 1024-bit mask plus a trailing restorer.
    var action = SigAction()
    action.set_flags(0xDEAD_BEEF)

    var bytes = Pointer(to=action).unsafe_bitcast[UInt8]()
    var expected_offset = 12 if CompilationTarget.is_macos() else 136

    var word = bytes.unsafe_offset(expected_offset).unsafe_bitcast[UInt32]()[]
    assert_equal(word, 0xDEAD_BEEF)
    assert_equal(action.flags(), 0xDEAD_BEEF)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()

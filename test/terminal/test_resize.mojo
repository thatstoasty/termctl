from std.io import RawFileDescriptor
from termios import raw_fd
from std.ffi import c_int, external_call
from std.sys import CompilationTarget
from std.testing import TestSuite, assert_false, assert_true

from termctl.terminal.resize import SIGWINCH, ResizeWatcher


def _raise_sigwinch():
    """Sends this process a window-change signal."""
    var pid = external_call["getpid", c_int]()
    _ = external_call["kill", c_int](pid, c_int(SIGWINCH))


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
    var watcher = ResizeWatcher()
    assert_true(_is_nonblocking(watcher.read_descriptor))
    # Held to here: Mojo destroys a value at its last use, and reading the
    # descriptor would otherwise be that use, closing the pipe before `fcntl`.
    _ = watcher^

def test_nothing_pending_before_a_resize() raises:
    var watcher = ResizeWatcher()
    assert_false(watcher.drain())


def test_a_signal_becomes_readable() raises:
    var watcher = ResizeWatcher()
    _raise_sigwinch()
    assert_true(watcher.drain())


def test_draining_clears_the_pending_resize() raises:
    var watcher = ResizeWatcher()
    _raise_sigwinch()
    assert_true(watcher.drain())
    assert_false(watcher.drain())


def test_repeated_resizes_collapse_into_one() raises:
    # What matters is that the size changed, not how many times.
    var watcher = ResizeWatcher()
    for _ in range(20):
        _raise_sigwinch()
    assert_true(watcher.drain())
    assert_false(watcher.drain())


def test_a_retired_watcher_ignores_signals() raises:
    var first = ResizeWatcher()
    first^.__deinit__()

    # The handler stays installed but has no descriptor to write to, so this
    # must not write into the closed pipe or anywhere else.
    _raise_sigwinch()

    var second = ResizeWatcher()
    assert_false(second.drain())


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()

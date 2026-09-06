from std.ffi import c_int, external_call
from std.testing import TestSuite, assert_false, assert_true

from termctl.terminal.resize import SIGWINCH, ResizeWatcher


def _raise_sigwinch():
    """Sends this process a window-change signal."""
    var pid = external_call["getpid", c_int]()
    _ = external_call["kill", c_int](pid, c_int(SIGWINCH))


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

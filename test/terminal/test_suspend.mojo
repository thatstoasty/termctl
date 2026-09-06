from std.ffi import c_int, external_call
from std.memory import MutPointer
from std.sys import stdin
from std.testing import TestSuite, assert_equal, assert_false, assert_true

from termctl.terminal.suspend import RESUME_BYTE, SUSPEND_BYTE, SuspendWatcher, _state


def _write(descriptor: FileDescriptor, byte: UInt8):
    """Puts a byte in the pipe, standing in for a signal handler.

    The handlers themselves are not exercised here: raising `SIGTSTP` would
    stop the test runner, and raising `SIGCONT` would reapply saved terminal
    attributes to whatever terminal the runner is attached to.

    Args:
        descriptor: The pipe to write to.
        byte: What to write.
    """
    var value = byte
    _ = external_call["write", Int](Int(descriptor.value), MutPointer(to=value).unsafe_bitcast[NoneType](), Int(1))


def test_nothing_pending_to_begin_with() raises:
    var watcher = SuspendWatcher(stdin)
    assert_false(watcher.drain().__bool__())


def test_a_suspend_is_reported_as_false() raises:
    var watcher = SuspendWatcher(stdin)
    _write(watcher.write_descriptor, SUSPEND_BYTE)

    var seen = watcher.drain()
    assert_true(seen.__bool__())
    assert_false(seen.value())


def test_a_resume_is_reported_as_true() raises:
    var watcher = SuspendWatcher(stdin)
    _write(watcher.write_descriptor, RESUME_BYTE)

    var seen = watcher.drain()
    assert_true(seen.__bool__())
    assert_true(seen.value())


def test_draining_clears_the_pipe() raises:
    var watcher = SuspendWatcher(stdin)
    _write(watcher.write_descriptor, SUSPEND_BYTE)
    assert_true(watcher.drain().__bool__())
    assert_false(watcher.drain().__bool__())


def test_the_latest_state_wins() raises:
    # A suspend and its resume can queue together while the process is stopped.
    # What the application needs to know is where it ended up.
    var watcher = SuspendWatcher(stdin)
    _write(watcher.write_descriptor, SUSPEND_BYTE)
    _write(watcher.write_descriptor, RESUME_BYTE)

    var seen = watcher.drain()
    assert_true(seen.__bool__())
    assert_true(seen.value())


def test_arming_and_retiring() raises:
    var watcher = SuspendWatcher(stdin)
    assert_true(_state()[].armed)

    watcher^.__deinit__()
    assert_false(_state()[].armed)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()

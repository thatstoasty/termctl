from std.io import RawFileDescriptor
from std.sys import stdin
from std.testing import TestSuite, assert_equal, assert_false, assert_true

from termctl.terminal.termination import (
    CLEANUP_SEQUENCE,
    _restoration,
    guard_against_termination,
    stop_guarding_termination,
)
from termios import Termios


def _blank() -> Termios:
    """A zeroed attribute set, so these tests need no terminal.

    Returns:
        Attributes suitable for arming against.
    """
    return Termios()


def test_starts_disarmed() raises:
    stop_guarding_termination()
    assert_false(_restoration()[].armed)


def test_arming_records_what_the_handler_needs() raises:
    guard_against_termination(RawFileDescriptor(7), _blank())

    ref state = _restoration()[]
    assert_true(state.armed)
    assert_equal(Int(state.descriptor), 7)
    assert_equal(Int(state.cleanup_length), CLEANUP_SEQUENCE.byte_length())

    var sequence = CLEANUP_SEQUENCE.as_bytes()
    for i in range(len(sequence)):
        assert_equal(state.cleanup[i], sequence[i])

    stop_guarding_termination()


def test_disarming_stops_restoration() raises:
    guard_against_termination(RawFileDescriptor(7), _blank())
    assert_true(_restoration()[].armed)

    stop_guarding_termination()
    assert_false(_restoration()[].armed)


def test_arming_again_replaces_the_earlier_registration() raises:
    guard_against_termination(RawFileDescriptor(7), _blank())
    guard_against_termination(RawFileDescriptor(9), _blank())

    assert_equal(Int(_restoration()[].descriptor), 9)
    assert_true(_restoration()[].armed)
    stop_guarding_termination()


def test_cleanup_undoes_every_feature() raises:
    # Each sequence must be present, and each is a no-op when the feature was
    # never enabled -- which is what makes writing them unconditionally safe.
    assert_true("[?1049l" in CLEANUP_SEQUENCE)  # leave the alternate screen
    assert_true("[?25h" in CLEANUP_SEQUENCE)  # show the cursor
    assert_true("[?2004l" in CLEANUP_SEQUENCE)  # bracketed paste off
    assert_true("[?1000l" in CLEANUP_SEQUENCE)  # mouse off
    assert_true("[?9l" in CLEANUP_SEQUENCE)  # mouse press off
    assert_true("[?1001l" in CLEANUP_SEQUENCE)  # mouse highlight off
    assert_true("[r" in CLEANUP_SEQUENCE)  # scrolling region reset


def test_the_cursor_is_shown_last() raises:
    # It has to come after leaving the alternate screen, or it is made visible
    # on a buffer the user is about to stop looking at.
    guard case .some(show) = CLEANUP_SEQUENCE.find("[?25h") else:
        raise Error("the cursor is never shown")
    guard case .some(leave) = CLEANUP_SEQUENCE.find("[?1049l") else:
        raise Error("the alternate screen is never left")
    assert_true(leave < show)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()

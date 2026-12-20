from std.testing import TestSuite, assert_equal, assert_raises, assert_true

from termctl.event.event import (
    Event,
    KeyCode,
    KeyEvent,
    KeyEventKind,
    KeyEventState,
    KeyModifiers,
    MediaKeyCode,
    ModifierKeyCode,
    MouseButton,
    MouseEventKind,
)
from termctl.event.parser import parse_event


def _key(sequence: StringSpan) raises -> KeyEvent:
    """Parse a sequence that must produce one key event.

    Args:
        sequence: The bytes the terminal sent.

    Raises:
        Error: If the sequence does not parse, or is not a key event.

    Returns:
        The key event it parsed to.
    """
    var parsed = parse_event(sequence.as_bytes(), False, True)
    if not parsed:
        raise Error("expected an event from ", repr(sequence), ", got none")

    var event = parsed.value().as_event()
    if not event:
        raise Error("expected a public event from ", repr(sequence))

    var key_event = event.value().as_key_event()
    if not key_event:
        raise Error("expected a key event from ", repr(sequence), ", got ", event.value())
    return key_event.value()


def test_csi_tilde_keys() raises:
    """`CSI number ~` carries the number in decimal, so it needs a decimal read."""
    assert_equal(_key("\x1b[1~").code, KeyCode.home(), msg="CSI 1 ~ is Home")
    assert_equal(_key("\x1b[2~").code, KeyCode.insert(), msg="CSI 2 ~ is Insert")
    assert_equal(_key("\x1b[3~").code, KeyCode.delete(), msg="CSI 3 ~ is Delete")
    assert_equal(_key("\x1b[4~").code, KeyCode.end(), msg="CSI 4 ~ is End")
    assert_equal(_key("\x1b[5~").code, KeyCode.page_up(), msg="CSI 5 ~ is PageUp")
    assert_equal(_key("\x1b[6~").code, KeyCode.page_down(), msg="CSI 6 ~ is PageDown")
    assert_equal(_key("\x1b[7~").code, KeyCode.home(), msg="CSI 7 ~ is Home")
    assert_equal(_key("\x1b[8~").code, KeyCode.end(), msg="CSI 8 ~ is End")


def test_csi_tilde_function_keys() raises:
    """A two-digit parameter is the case a single-character read cannot reach."""
    assert_equal(_key("\x1b[11~").code, KeyCode.function(1), msg="CSI 11 ~ is F1")
    assert_equal(_key("\x1b[15~").code, KeyCode.function(5), msg="CSI 15 ~ is F5")
    assert_equal(_key("\x1b[17~").code, KeyCode.function(6), msg="CSI 17 ~ is F6")
    assert_equal(_key("\x1b[21~").code, KeyCode.function(10), msg="CSI 21 ~ is F10")
    assert_equal(_key("\x1b[23~").code, KeyCode.function(11), msg="CSI 23 ~ is F11")
    assert_equal(_key("\x1b[24~").code, KeyCode.function(12), msg="CSI 24 ~ is F12")


def test_csi_arrow_keys() raises:
    """Unmodified arrows take the single-byte path."""
    assert_equal(_key("\x1b[A").code, KeyCode.up(), msg="CSI A is Up")
    assert_equal(_key("\x1b[B").code, KeyCode.down(), msg="CSI B is Down")
    assert_equal(_key("\x1b[C").code, KeyCode.right(), msg="CSI C is Right")
    assert_equal(_key("\x1b[D").code, KeyCode.left(), msg="CSI D is Left")
    assert_equal(_key("\x1b[H").code, KeyCode.home(), msg="CSI H is Home")
    assert_equal(_key("\x1b[F").code, KeyCode.end(), msg="CSI F is End")


def test_csi_modifiers() raises:
    """The modifier parameter is `mask + 1`, in decimal."""
    var shift_up = _key("\x1b[1;2A")
    assert_equal(shift_up.code, KeyCode.up(), msg="Shift+Up is still Up")
    assert_equal(shift_up.modifiers, KeyModifiers.SHIFT, msg="`;2` is Shift alone")

    assert_equal(_key("\x1b[1;3A").modifiers, KeyModifiers.ALT, msg="`;3` is Alt alone")
    assert_equal(_key("\x1b[1;5A").modifiers, KeyModifiers.CONTROL, msg="`;5` is Control alone")
    assert_equal(
        _key("\x1b[1;4A").modifiers, KeyModifiers.SHIFT | KeyModifiers.ALT, msg="`;4` is Shift and Alt"
    )
    assert_equal(
        _key("\x1b[1;6A").modifiers, KeyModifiers.SHIFT | KeyModifiers.CONTROL, msg="`;6` is Shift and Control"
    )
    assert_equal(_key("\x1b[3;2~").modifiers, KeyModifiers.SHIFT, msg="A `~` key takes modifiers too")


def test_csi_event_kinds() raises:
    """`modifier:kind` carries the kind in decimal as well."""
    assert_equal(_key("\x1b[1;1:1A").kind, KeyEventKind.Press, msg="kind 1 is a press")
    assert_equal(_key("\x1b[1;1:2A").kind, KeyEventKind.Repeat, msg="kind 2 is a repeat")
    assert_equal(_key("\x1b[1;1:3A").kind, KeyEventKind.Release, msg="kind 3 is a release")


def test_csi_u_codepoints() raises:
    """The Kitty protocol names a key by its codepoint, in decimal."""
    assert_equal(_key("\x1b[97u").code, KeyCode.from_string("a"), msg="97 is 'a'")
    assert_equal(_key("\x1b[122u").code, KeyCode.from_string("z"), msg="122 is 'z'")
    assert_equal(_key("\x1b[9u").code, KeyCode.tab(), msg="9 is Tab")
    assert_equal(_key("\x1b[13u").code, KeyCode.enter(), msg="13 is Enter")
    assert_equal(_key("\x1b[27u").code, KeyCode.esc(), msg="27 is Esc")


def test_csi_u_functional_keys() raises:
    """A functional key's codepoint is five digits, far past a byte."""
    var keypad_zero = _key("\x1b[57399u")
    assert_equal(keypad_zero.code, KeyCode.from_string("0"), msg="57399 is the keypad's 0")
    assert_true(keypad_zero.state.contains(KeyEventState.KEYPAD), msg="a keypad key says so in its state")

    assert_equal(
        _key("\x1b[57441u").code,
        KeyCode.modifier(ModifierKeyCode.LeftShift),
        msg="57441 is left shift, not the letter 'a' its low byte spells",
    )
    assert_equal(
        _key("\x1b[57428u").code, KeyCode.media(MediaKeyCode.Play), msg="57428 is the play key"
    )
    assert_equal(_key("\x1b[57376u").code, KeyCode.function(13), msg="57376 is F13")
    assert_equal(_key("\x1b[57398u").code, KeyCode.function(35), msg="57398 is F35")
    assert_equal(_key("\x1b[57358u").code, KeyCode.caps_lock(), msg="57358 is Caps Lock")


def test_malformed_parameters_raise() raises:
    """A parameter that is not a number is a parse failure, not a silent misread."""
    with assert_raises(contains="Could not parse an event"):
        _ = parse_event("\x1b[x;2A".as_bytes(), False, True)

    with assert_raises(contains="Could not parse an event"):
        _ = parse_event("\x1b[999~".as_bytes(), False, True)


def test_focus_and_paste() raises:
    """The sequences that carry no parameters still parse."""
    var focus = parse_event("\x1b[I".as_bytes(), False, True).value().as_event().value()
    assert_equal(focus, Event.focus_gained(), msg="CSI I is focus gained")

    var lost = parse_event("\x1b[O".as_bytes(), False, True).value().as_event().value()
    assert_equal(lost, Event.focus_lost(), msg="CSI O is focus lost")

    var pasted = parse_event("\x1b[200~hello\x1b[201~".as_bytes(), False, True).value().as_event().value()
    assert_equal(pasted.as_paste_event().value(), "hello", msg="a bracketed paste carries its text")


def test_sgr_mouse() raises:
    """SGR mouse parameters are decimal, including the column and row."""
    var pressed = parse_event("\x1b[<0;10;20M".as_bytes(), False, True).value().as_event().value()
    var mouse = pressed.as_mouse_event().value()
    assert_equal(mouse.kind, MouseEventKind.press(MouseButton.Left), msg="0 is the left button")
    assert_equal(mouse.column, 9, msg="the column is zero-based")
    assert_equal(mouse.row, 19, msg="the row is zero-based")

    var released = parse_event("\x1b[<0;10;20m".as_bytes(), False, True).value().as_event().value()
    assert_equal(
        released.as_mouse_event().value().kind,
        MouseEventKind.release(MouseButton.Left),
        msg="a lowercase m ends a release",
    )


def test_control_characters() raises:
    """The single-byte sequences need no parameter parsing at all."""
    assert_equal(_key("\r").code, KeyCode.enter(), msg="CR is Enter")
    assert_equal(_key("\t").code, KeyCode.tab(), msg="HT is Tab")
    assert_equal(_key("\x7f").code, KeyCode.backspace(), msg="DEL is Backspace")
    assert_equal(_key("q").code, KeyCode.from_string("q"), msg="a plain byte is its character")

    var ctrl_a = _key("\x01")
    assert_equal(ctrl_a.code, KeyCode.from_string("A"), msg="Ctrl+A is A")
    assert_equal(ctrl_a.modifiers, KeyModifiers.CONTROL, msg="Ctrl+A carries Control")


def main() raises:
    """Run the parser tests.

    Raises:
        Error: If the test suite encounters a failing assertion or runtime error.
    """
    TestSuite.discover_tests[__functions_in_module()]().run()

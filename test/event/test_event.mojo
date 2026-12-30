from std import testing
from std.testing import TestSuite
from termctl.event.event import (
    Event,
    KeyCode,
    KeyEvent,
    KeyEventKind,
    KeyEventState,
    KeyModifiers,
    KeyboardEnhancementFlags,
    MediaKeyCode,
    ModifierKeyCode,
    MouseButton,
    MouseEventKind,
    Resize,
)


def test_key_code_equality() raises:
    var up = KeyCode.up()
    var up2 = KeyCode.up()
    var left = KeyCode.left()

    testing.assert_equal(up, up2, msg="KeyCodes with the same type and value should be equal")
    testing.assert_not_equal(up, left, msg="KeyCodes with different types should not be equal")

    var f1 = KeyCode.function(1)
    var f12 = KeyCode.function(12)
    testing.assert_true(
        f1.is_same_type(f12), msg="KeyCodes with the same variant type should be considered the same type"
    )
    testing.assert_not_equal(f1, f12, msg="KeyCodes with different values should not be equal")


def test_keyboard_enhancement_flags_equality() raises:
    var a = KeyboardEnhancementFlags(0b0000_0001)
    var b = KeyboardEnhancementFlags(0b0000_0001)
    var c = KeyboardEnhancementFlags(0b0000_0010)
    testing.assert_equal(a, b, msg="Flags with same bits should be equal")
    testing.assert_not_equal(a, c, msg="Flags with different bits should not be equal")


def test_key_modifiers_equality() raises:
    var m1 = KeyModifiers.SHIFT | KeyModifiers.ALT
    var m2 = KeyModifiers.SHIFT | KeyModifiers.ALT
    var m3 = KeyModifiers.CONTROL
    testing.assert_equal(m1, m2, msg="KeyModifiers with same bits should be equal")
    testing.assert_not_equal(m1, m3, msg="KeyModifiers with different bits should not be equal")


def test_key_event_state_equality() raises:
    var s1 = KeyEventState.CAPS_LOCK | KeyEventState.KEYPAD
    var s2 = KeyEventState.CAPS_LOCK | KeyEventState.KEYPAD
    var s3 = KeyEventState.NUM_LOCK
    testing.assert_equal(s1, s2, msg="KeyEventState with same bits should be equal")
    testing.assert_not_equal(s1, s3, msg="KeyEventState with different bits should not be equal")


def test_key_event_kind_equality() raises:
    testing.assert_equal(KeyEventKind.Press, KeyEventKind.Press, msg="Press kind should equal itself")
    testing.assert_not_equal(KeyEventKind.Press, KeyEventKind.Release, msg="Different kinds should not be equal")


def test_media_modifier_key_code_equality() raises:
    var media1 = MediaKeyCode.Play
    var media2 = MediaKeyCode.Play
    var media3 = MediaKeyCode.Pause
    testing.assert_equal(media1, media2, msg="MediaKeyCode with same value should be equal")
    testing.assert_not_equal(media1, media3, msg="MediaKeyCode with different value should not be equal")

    var mod1 = ModifierKeyCode.LeftShift
    var mod2 = ModifierKeyCode.LeftShift
    var mod3 = ModifierKeyCode.RightShift
    testing.assert_equal(mod1, mod2, msg="ModifierKeyCode with same value should be equal")
    testing.assert_not_equal(mod1, mod3, msg="ModifierKeyCode with different value should not be equal")


def test_keycode_is_same_type() raises:
    var backspace = KeyCode.backspace()
    var up = KeyCode.up()
    var up2 = KeyCode.up()
    testing.assert_true(up.is_same_type(up2), msg="Same key variant should be same type")
    testing.assert_false(up.is_same_type(backspace), msg="Different key variants should not be same type")


def test_keycode_char_equality() raises:
    var a1 = KeyCode.from_string("a")
    var a2 = KeyCode.from_string("a")
    var b = KeyCode.from_string("b")
    testing.assert_equal(a1, a2, msg="Char key codes with same char should be equal")
    testing.assert_not_equal(a1, b, msg="Char key codes with different char should not be equal")


def test_key_event_equality_normalized_case() raises:
    var lower = KeyEvent(KeyCode.from_string("a"), KeyModifiers.SHIFT)
    var upper = KeyEvent(KeyCode.from_string("A"), KeyModifiers.NONE)
    testing.assert_equal(String(lower), String(upper), msg="KeyEvent should normalize case with SHIFT modifier")


def test_mouse_button_equality() raises:
    var left1 = MouseButton.Left
    var left2 = MouseButton.Left
    var right = MouseButton.Right
    testing.assert_equal(left1, left2, msg="MouseButton with same value should be equal")
    testing.assert_not_equal(left1, right, msg="MouseButton with different value should not be equal")


def test_mouse_event_kind_equality() raises:
    var press1 = MouseEventKind.press(MouseButton.Left)
    var press2 = MouseEventKind.press(MouseButton.Left)
    var press3 = MouseEventKind.press(MouseButton.Right)
    testing.assert_equal(press1, press2, msg="Presses of the same button should be equal")
    testing.assert_not_equal(press1, press3, msg="Presses of different buttons should not be equal")

    var release = MouseEventKind.release(MouseButton.Left)
    testing.assert_equal(release, MouseEventKind.release(MouseButton.Left), msg="Releases should be equal")
    testing.assert_not_equal(press1, release, msg="A press and a release should not be equal")

    var drag = MouseEventKind.drag(MouseButton.Left)
    testing.assert_equal(drag, MouseEventKind.drag(MouseButton.Left), msg="Drags should be equal")

    testing.assert_equal(MouseEventKind.moved(), MouseEventKind.moved(), msg="Moved should be equal")
    testing.assert_equal(MouseEventKind.scroll_down(), MouseEventKind.scroll_down(), msg="ScrollDown should be equal")
    testing.assert_equal(MouseEventKind.scroll_up(), MouseEventKind.scroll_up(), msg="ScrollUp should be equal")
    testing.assert_equal(MouseEventKind.scroll_left(), MouseEventKind.scroll_left(), msg="ScrollLeft should be equal")
    testing.assert_equal(MouseEventKind.scroll_right(), MouseEventKind.scroll_right(), msg="ScrollRight should be equal")
    testing.assert_not_equal(
        MouseEventKind.scroll_up(), MouseEventKind.scroll_down(), msg="Opposite scrolls should not be equal"
    )


def test_event_equality() raises:
    var key = Event.key(KeyEvent(KeyCode.from_string("a")))
    testing.assert_equal(key, Event.key(KeyEvent(KeyCode.from_string("a"))), msg="Same key events should be equal")
    testing.assert_not_equal(
        key, Event.key(KeyEvent(KeyCode.from_string("b"))), msg="Different key events should not be equal"
    )

    testing.assert_equal(Event.focus_gained(), Event.focus_gained(), msg="FocusGained should equal itself")
    testing.assert_not_equal(Event.focus_gained(), Event.focus_lost(), msg="Focus events should not be equal")
    testing.assert_not_equal(Event.suspend(), Event.resume(), msg="Suspend and resume should not be equal")

    testing.assert_equal(Event.paste("hi"), Event.paste("hi"), msg="Pastes of the same text should be equal")
    testing.assert_not_equal(Event.paste("hi"), Event.paste("ho"), msg="Pastes of different text should not be equal")

    testing.assert_equal(Event.resize(Resize(80, 24)), Event.resize(Resize(80, 24)), msg="Resizes should be equal")
    testing.assert_not_equal(
        Event.resize(Resize(80, 24)), Event.resize(Resize(80, 25)), msg="Different resizes should not be equal"
    )


def test_event_accessors() raises:
    var key = Event.key(KeyEvent(KeyCode.up()))
    testing.assert_true(key.is_key_press(), msg="A key event defaults to a press")
    testing.assert_false(key.is_key_release(), msg="A press is not a release")
    testing.assert_true(key.as_key_event().__bool__(), msg="A key event should be readable as one")
    testing.assert_false(key.as_mouse_event().__bool__(), msg="A key event is not a mouse event")

    testing.assert_false(Event.focus_gained().is_key_press(), msg="Focus is not a key press")
    testing.assert_equal(Event.paste("text").as_paste_event().value(), "text", msg="Paste content should round-trip")

    var size = Event.resize(Resize(80, 24)).as_resize_event().value()
    testing.assert_equal(size[0], 80, msg="Resize should carry its columns")
    testing.assert_equal(size[1], 24, msg="Resize should carry its rows")


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()

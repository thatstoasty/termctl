"""Parser module for terminal input handling.

This module provides functionality to parse terminal input byte sequences into
structured events. It handles escape sequences, control characters, mouse events,
keyboard events, and more.

The parser converts raw terminal input bytes into InternalEvent structures that
can contain:
- Regular events (key, mouse, focus, paste, resize)
- Cursor position responses
- Keyboard enhancement flag responses
- Primary device attribute responses

## Parsing Strategy

The parsing follows these conventions:
- `None` return -> wait for more bytes
- Error raise -> failed to parse event, clear the buffer
- `Some(event)` return -> we have event, clear the buffer
"""

from termctl.event.internal import CursorPosition, InternalEvent
from termctl.terminal.sgr import CSI, ESC

from termctl.event.event import (
    Event,
    KeyboardEnhancementFlags,
    KeyCode,
    KeyEvent,
    KeyEventKind,
    KeyEventState,
    KeyModifiers,
    MediaKeyCode,
    ModifierKeyCode,
    MouseButton,
    MouseEvent,
    MouseEventKind,
    Resize,
)


def starts_with[origin: ImmOrigin, //, pattern: StringSpan](buffer: Span[UInt8, origin]) -> Bool:
    """Check whether the buffer starts with the given byte pattern.

    Parameters:
        pattern: The byte pattern to check for at the start of the buffer.

    Args:
        buffer: The input buffer.

    Returns:
        True if the buffer starts with pattern, False otherwise.
    """
    # `zip` stops at the shorter sequence, so a buffer shorter than `pattern`
    # would otherwise report a match on a partial prefix.
    if len(buffer) < len(pattern.as_bytes()):
        return False

    for expected, actual in zip(pattern.as_bytes(), buffer):
        if expected != actual:
            return False
    return True


def assert_starts_with[origin: ImmOrigin, //, pattern: StringSpan](buffer: Span[UInt8, origin]) raises:
    """Assert that the buffer starts with the given pattern.

    Parameters:
        pattern: The byte pattern the buffer must start with.

    Args:
        buffer: The input buffer.

    Raises:
        Error if the buffer does not start with pattern.
    """
    # TODO: Test which is faster - converting pattern to bytes at comptime or comparing as string slices
    # if not StringSpan(from_utf8=buffer).startswith(pattern):
    #     raise Error("Buffer does not start with expected pattern: ", pattern)

    if not starts_with[pattern](buffer):
        raise Error("Buffer does not start with expected pattern: ", pattern)


def ends_with[origin: ImmOrigin, //, pattern: StringSpan](buffer: Span[UInt8, origin]) -> Bool:
    """Check whether the buffer ends with the given byte pattern.

    Parameters:
        pattern: The byte pattern to check for at the end of the buffer.

    Args:
        buffer: The input buffer.

    Returns:
        True if the buffer ends with pattern, False otherwise.
    """
    # See `starts_with` - `zip` truncates to the shorter sequence.
    if len(buffer) < len(pattern.as_bytes()):
        return False

    for expected, actual in zip(reversed(pattern.as_bytes()), reversed(buffer)):
        if expected != actual:
            return False
    return True


def assert_ends_with[origin: ImmOrigin, //, pattern: StringSpan](buffer: Span[UInt8, origin]) raises:
    """Assert that the buffer ends with the given pattern.

    Parameters:
        pattern: The byte pattern the buffer must end with.

    Args:
        buffer: The input buffer.

    Raises:
        Error if the buffer does not end with pattern.
    """
    if not ends_with[pattern](buffer):
        raise Error("Buffer does not end with expected pattern: ", pattern)


# ============================================================================
# Error Handling
# ============================================================================


def could_not_parse_event_error() -> Error:
    """Create a parse error for failed event parsing.

    Returns:
        An Error indicating an event could not be parsed.
    """
    return Error("Could not parse an event")


# ============================================================================
# Helper Functions
# ============================================================================


def _saturating_sub(value: UInt8, sub: UInt8) -> UInt8:
    """Subtract sub from value, saturating at 0."""
    if value > sub:
        return value - sub
    return 0


def _char_to_digit(c: UInt8) -> Optional[UInt8]:
    """Convert an ASCII digit character to its numeric value."""
    comptime ZERO_BYTE = UInt8(ord("0"))
    comptime NINE_BYTE = UInt8(ord("9"))

    if c >= ZERO_BYTE and c <= NINE_BYTE:
        return c - ZERO_BYTE
    return None


def _parse_parameter(value: StringSpan) raises -> UInt8:
    """Convert a CSI parameter to the number it spells.

    A parameter is decimal text, so `Codepoint.ord` is not what reads it: that
    returns the first character's codepoint, which turns "15" into 49 and
    leaves every multi-digit parameter -- and every single digit -- wrong.

    Args:
        value: The parameter text, without its `;` or `:` separators.

    Raises:
        Error: If the text is not a number, or does not fit a parameter byte.

    Returns:
        The number the parameter spells.
    """
    var number: Int
    try:
        number = atol(value)
    except:
        raise could_not_parse_event_error()

    if number < 0 or number > Int(UInt8.max):
        raise could_not_parse_event_error()
    return UInt8(number)


def _parse_codepoint_parameter(value: StringSpan) raises -> Codepoint:
    """Convert a CSI parameter to the codepoint it names.

    The Kitty keyboard protocol writes a key's codepoint as decimal text, so
    `\x1b[97u` names 'a' and `\x1b[57399u` names the keypad's 0. Reading the
    text's own first character instead names '9' and '5'.

    Args:
        value: The parameter text, without its `;` or `:` separators.

    Raises:
        Error: If the text is not a number, or is not a Unicode codepoint.

    Returns:
        The codepoint the parameter names.
    """
    var number: Int
    try:
        number = atol(value)
    except:
        raise could_not_parse_event_error()

    if number < 0 or number > Int(UInt32.max):
        raise could_not_parse_event_error()

    var codepoint = Codepoint.from_u32(UInt32(number))
    if not codepoint:
        raise could_not_parse_event_error()
    return codepoint.value()


# ============================================================================
# Modifier Parsing
# ============================================================================


def parse_modifiers(mask: UInt8) -> KeyModifiers:
    """Parse key modifiers from a modifier mask.

    Args:
        mask: The modifier mask byte.

    Returns:
        The parsed KeyModifiers.
    """
    var modifier_mask = _saturating_sub(mask, 1)
    var modifiers = KeyModifiers.NONE

    if modifier_mask & 1 != 0:
        modifiers = modifiers | KeyModifiers.SHIFT
    if modifier_mask & 2 != 0:
        modifiers = modifiers | KeyModifiers.ALT
    if modifier_mask & 4 != 0:
        modifiers = modifiers | KeyModifiers.CONTROL
    if modifier_mask & 8 != 0:
        modifiers = modifiers | KeyModifiers.SUPER
    if modifier_mask & 16 != 0:
        modifiers = modifiers | KeyModifiers.HYPER
    if modifier_mask & 32 != 0:
        modifiers = modifiers | KeyModifiers.META

    return modifiers


def parse_modifiers_to_state(mask: UInt8) -> KeyEventState:
    """Parse key event state from a modifier mask.

    Args:
        mask: The modifier mask byte.

    Returns:
        The parsed KeyEventState.
    """
    var modifier_mask = _saturating_sub(mask, 1)
    var state = KeyEventState.NONE

    if modifier_mask & 64 != 0:
        state = state | KeyEventState.CAPS_LOCK
    if modifier_mask & 128 != 0:
        state = state | KeyEventState.NUM_LOCK

    return state


def parse_key_event_kind(kind: UInt8) -> KeyEventKind:
    """Parse key event kind from a kind code.

    Args:
        kind: The kind code byte.

    Returns:
        The parsed KeyEventKind.
    """
    if kind == 1:
        return KeyEventKind.Press
    elif kind == 2:
        return KeyEventKind.Repeat
    elif kind == 3:
        return KeyEventKind.Release
    else:
        return KeyEventKind.Press


# ============================================================================
# Functional Key Code Translation
# ============================================================================


def translate_functional_key_code(codepoint: Codepoint) -> Optional[Tuple[KeyCode, KeyEventState]]:
    """Translate a functional key codepoint to a KeyCode and state.

    These are special codepoints defined in the Kitty Keyboard Protocol.

    Args:
        codepoint: The Kitty Keyboard Protocol functional key codepoint.

    Returns:
        A tuple of (KeyCode, KeyEventState) if codepoint is a recognized
        functional key, otherwise None.
    """
    # The codepoint is compared as a number: `Codepoint` takes a byte, so
    # `Codepoint(57441)` truncates to 97, which would match the letter 'a'.
    var value = codepoint.to_u32()

    # Keypad keys (return with KEYPAD state)
    if value == 57399:
        return (KeyCode.from_string("0"), KeyEventState.KEYPAD)
    elif value == 57400:
        return (KeyCode.from_string("1"), KeyEventState.KEYPAD)
    elif value == 57401:
        return (KeyCode.from_string("2"), KeyEventState.KEYPAD)
    elif value == 57402:
        return (KeyCode.from_string("3"), KeyEventState.KEYPAD)
    elif value == 57403:
        return (KeyCode.from_string("4"), KeyEventState.KEYPAD)
    elif value == 57404:
        return (KeyCode.from_string("5"), KeyEventState.KEYPAD)
    elif value == 57405:
        return (KeyCode.from_string("6"), KeyEventState.KEYPAD)
    elif value == 57406:
        return (KeyCode.from_string("7"), KeyEventState.KEYPAD)
    elif value == 57407:
        return (KeyCode.from_string("8"), KeyEventState.KEYPAD)
    elif value == 57408:
        return (KeyCode.from_string("9"), KeyEventState.KEYPAD)
    elif value == 57409:
        return (KeyCode.from_string("."), KeyEventState.KEYPAD)
    elif value == 57410:
        return (KeyCode.from_string("/"), KeyEventState.KEYPAD)
    elif value == 57411:
        return (KeyCode.from_string("*"), KeyEventState.KEYPAD)
    elif value == 57412:
        return (KeyCode.from_string("-"), KeyEventState.KEYPAD)
    elif value == 57413:
        return (KeyCode.from_string("+"), KeyEventState.KEYPAD)
    elif value == 57414:
        return (KeyCode.enter(), KeyEventState.KEYPAD)
    elif value == 57415:
        return (KeyCode.from_string("="), KeyEventState.KEYPAD)
    elif value == 57416:
        return (KeyCode.from_string(","), KeyEventState.KEYPAD)
    elif value == 57417:
        return (KeyCode.left(), KeyEventState.KEYPAD)
    elif value == 57418:
        return (KeyCode.right(), KeyEventState.KEYPAD)
    elif value == 57419:
        return (KeyCode.up(), KeyEventState.KEYPAD)
    elif value == 57420:
        return (KeyCode.down(), KeyEventState.KEYPAD)
    elif value == 57421:
        return (KeyCode.page_up(), KeyEventState.KEYPAD)
    elif value == 57422:
        return (KeyCode.page_down(), KeyEventState.KEYPAD)
    elif value == 57423:
        return (KeyCode.home(), KeyEventState.KEYPAD)
    elif value == 57424:
        return (KeyCode.end(), KeyEventState.KEYPAD)
    elif value == 57425:
        return (KeyCode.insert(), KeyEventState.KEYPAD)
    elif value == 57426:
        return (KeyCode.delete(), KeyEventState.KEYPAD)
    elif value == 57427:
        return (KeyCode.keypad_begin(), KeyEventState.KEYPAD)

    # Lock and function keys (return with empty state)
    elif value == 57358:
        return (KeyCode.caps_lock(), KeyEventState.NONE)
    elif value == 57359:
        return (KeyCode.scroll_lock(), KeyEventState.NONE)
    elif value == 57360:
        return (KeyCode.num_lock(), KeyEventState.NONE)
    elif value == 57361:
        return (KeyCode.print_screen(), KeyEventState.NONE)
    elif value == 57362:
        return (KeyCode.pause(), KeyEventState.NONE)
    elif value == 57363:
        return (KeyCode.menu(), KeyEventState.NONE)
    elif value >= 57376 and value <= 57398:
        # F13-F35
        var fn_num = UInt8(value - 57376 + 13)
        return (KeyCode.function(fn_num), KeyEventState.NONE)

    # Media keys
    elif value == 57428:
        return (KeyCode.media(MediaKeyCode.Play), KeyEventState.NONE)
    elif value == 57429:
        return (KeyCode.media(MediaKeyCode.Pause), KeyEventState.NONE)
    elif value == 57430:
        return (KeyCode.media(MediaKeyCode.PlayPause), KeyEventState.NONE)
    elif value == 57431:
        return (KeyCode.media(MediaKeyCode.Reverse), KeyEventState.NONE)
    elif value == 57432:
        return (KeyCode.media(MediaKeyCode.Stop), KeyEventState.NONE)
    elif value == 57433:
        return (KeyCode.media(MediaKeyCode.FastForward), KeyEventState.NONE)
    elif value == 57434:
        return (KeyCode.media(MediaKeyCode.Rewind), KeyEventState.NONE)
    elif value == 57435:
        return (KeyCode.media(MediaKeyCode.TrackNext), KeyEventState.NONE)
    elif value == 57436:
        return (KeyCode.media(MediaKeyCode.TrackPrevious), KeyEventState.NONE)
    elif value == 57437:
        return (KeyCode.media(MediaKeyCode.Record), KeyEventState.NONE)
    elif value == 57438:
        return (KeyCode.media(MediaKeyCode.LowerVolume), KeyEventState.NONE)
    elif value == 57439:
        return (KeyCode.media(MediaKeyCode.RaiseVolume), KeyEventState.NONE)
    elif value == 57440:
        return (KeyCode.media(MediaKeyCode.MuteVolume), KeyEventState.NONE)

    # Modifier keys
    elif value == 57441:
        return (KeyCode.modifier(ModifierKeyCode.LeftShift), KeyEventState.NONE)
    elif value == 57442:
        return (KeyCode.modifier(ModifierKeyCode.LeftControl), KeyEventState.NONE)
    elif value == 57443:
        return (KeyCode.modifier(ModifierKeyCode.LeftAlt), KeyEventState.NONE)
    elif value == 57444:
        return (KeyCode.modifier(ModifierKeyCode.LeftSuper), KeyEventState.NONE)
    elif value == 57445:
        return (KeyCode.modifier(ModifierKeyCode.LeftHyper), KeyEventState.NONE)
    elif value == 57446:
        return (KeyCode.modifier(ModifierKeyCode.LeftMeta), KeyEventState.NONE)
    elif value == 57447:
        return (KeyCode.modifier(ModifierKeyCode.RightShift), KeyEventState.NONE)
    elif value == 57448:
        return (KeyCode.modifier(ModifierKeyCode.RightControl), KeyEventState.NONE)
    elif value == 57449:
        return (KeyCode.modifier(ModifierKeyCode.RightAlt), KeyEventState.NONE)
    elif value == 57450:
        return (KeyCode.modifier(ModifierKeyCode.RightSuper), KeyEventState.NONE)
    elif value == 57451:
        return (KeyCode.modifier(ModifierKeyCode.RightHyper), KeyEventState.NONE)
    elif value == 57452:
        return (KeyCode.modifier(ModifierKeyCode.RightMeta), KeyEventState.NONE)
    elif value == 57453:
        return (KeyCode.modifier(ModifierKeyCode.IsoLevel3Shift), KeyEventState.NONE)
    elif value == 57454:
        return (KeyCode.modifier(ModifierKeyCode.IsoLevel5Shift), KeyEventState.NONE)

    return None


# ============================================================================
# Mouse Event Parsing
# ============================================================================


def parse_cb(cb: Codepoint) raises -> Tuple[MouseEventKind, KeyModifiers]:
    """Parse the mouse button/modifier byte.

    Cb is the byte of a mouse input that contains the button being used,
    the key modifiers being held and whether the mouse is dragging or not.

    Bit layout of cb, from low to high:
    - button number (bits 0-1)
    - shift (bit 2)
    - meta/alt (bit 3)
    - control (bit 4)
    - mouse is dragging (bit 5)
    - button number high bits (bits 6-7)

    Args:
        cb: The control byte.

    Returns:
        Tuple of (MouseEventKind, KeyModifiers).

    Raises:
        ParseError for unsupported button combinations.
    """
    var cb_u32 = cb.to_u32()
    var button_number = (cb_u32 & 0b0000_0011) | ((cb_u32 & 0b1100_0000) >> 4)
    var dragging = (cb_u32 & 0b0010_0000) == 0b0010_0000

    var kind: MouseEventKind

    if button_number == 0 and not dragging:
        kind = MouseEventKind.press(MouseButton.Left)
    elif button_number == 1 and not dragging:
        kind = MouseEventKind.press(MouseButton.Middle)
    elif button_number == 2 and not dragging:
        kind = MouseEventKind.press(MouseButton.Right)
    elif button_number == 0 and dragging:
        kind = MouseEventKind.drag(MouseButton.Left)
    elif button_number == 1 and dragging:
        kind = MouseEventKind.drag(MouseButton.Middle)
    elif button_number == 2 and dragging:
        kind = MouseEventKind.drag(MouseButton.Right)
    elif button_number == 3 and not dragging:
        kind = MouseEventKind.release(MouseButton.Left)
    elif (button_number == 3 or button_number == 4 or button_number == 5) and dragging:
        kind = MouseEventKind.moved()
    elif button_number == 4 and not dragging:
        kind = MouseEventKind.scroll_up()
    elif button_number == 5 and not dragging:
        kind = MouseEventKind.scroll_down()
    elif button_number == 6 and not dragging:
        kind = MouseEventKind.scroll_left()
    elif button_number == 7 and not dragging:
        kind = MouseEventKind.scroll_right()
    else:
        raise could_not_parse_event_error()

    var modifiers = KeyModifiers.NONE
    if cb_u32 & 0b0000_0100 == 0b0000_0100:
        modifiers = modifiers | KeyModifiers.SHIFT
    if cb_u32 & 0b0000_1000 == 0b0000_1000:
        modifiers = modifiers | KeyModifiers.ALT
    if cb_u32 & 0b0001_0000 == 0b0001_0000:
        modifiers = modifiers | KeyModifiers.CONTROL

    return (kind, modifiers)


def parse_csi_rxvt_mouse[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse rxvt mouse encoding.

    Format: ESC [ Cb ; Cx ; Cy ; M

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing the mouse event.

    Raises:
        ParseError if the buffer does not match the rxvt mouse format.
    """
    # Buffer should start with ESC [ and end with M
    assert_starts_with[CSI](buffer)
    assert_ends_with["M"](buffer)

    # Parse the parameters between ESC[ and M
    var s = StringSpan(from_utf8=buffer[2 : len(buffer) - 1])
    var parts = s.split(";")

    if len(parts) < 3:
        raise could_not_parse_event_error()

    # In the rxvt encoding Cb is a decimal *number*, not a raw byte, and it
    # carries the same +32 offset as the X10 encoding.
    var cb_raw = atol(parts[0])
    if cb_raw < 32 or cb_raw > 255:
        raise could_not_parse_event_error()
    var cb = Codepoint.from_u32(
        UInt32(cb_raw - 32)
    ).value()  # We already checked that cb_raw is >= 32, so this won't underflow
    var kind_and_mods = parse_cb(cb)
    ref kind = kind_and_mods[0]
    ref modifiers = kind_and_mods[1]

    var cx = UInt16(atol(parts[1])) - 1
    var cy = UInt16(atol(parts[2])) - 1

    return InternalEvent.event(Event.mouse(MouseEvent(kind, cx, cy, modifiers)))


def parse_csi_normal_mouse[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse normal mouse encoding.

    Format: ESC [ M CB Cx Cy (6 characters only)

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing the mouse event.

    Raises:
        ParseError if the control byte encodes an unsupported button combination.
    """
    # Buffer should start with ESC [ M
    assert_starts_with[CSI + "M"](buffer)
    if len(buffer) < 6:
        return None

    if buffer[3] < 32:
        raise could_not_parse_event_error()
    var cb = Codepoint(buffer[3] - 32)  # We already checked that buffer[3] is >= 32, so this won't underflow
    ref kind, modifiers = parse_cb(cb)

    # The upper left character position on the terminal is denoted as 1,1.
    # Subtract 1 to keep it synced with cursor
    var cx: UInt16 = 0
    var cy: UInt16 = 0

    if buffer[4] >= 32:
        cx = UInt16(buffer[4] - 32)
        if cx > 0:
            cx -= 1

    if buffer[5] >= 32:
        cy = UInt16(buffer[5] - 32)
        if cy > 0:
            cy -= 1

    return InternalEvent.event(Event.mouse(MouseEvent(kind, cx, cy, modifiers)))


def parse_csi_sgr_mouse[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse SGR mouse encoding.

    Format: ESC [ < Cb ; Cx ; Cy (;) (M or m)

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing the mouse event.

    Raises:
        ParseError if the parameters cannot be parsed or the control byte
        encodes an unsupported button combination.
    """
    # Buffer should start with ESC [ <
    assert_starts_with[CSI + "<"](buffer)
    if len(buffer) < 4:
        # Only the `ESC [ <` prefix so far, wait for the parameters.
        return None

    var last_byte = buffer[len(buffer) - 1]
    if last_byte != m_BYTE and last_byte != M_BYTE:
        return None

    # Parse the parameters between ESC[< and M/m
    var s = StringSpan(from_utf8=buffer[3 : len(buffer) - 1])
    var parts = s.split(";")

    if len(parts) < 3:
        raise could_not_parse_event_error()

    # In the SGR encoding Cb is a decimal *number* with no +32 offset.
    var cb_raw = atol(parts[0])
    if cb_raw < 0 or cb_raw > 255:
        raise could_not_parse_event_error()
    var cb = Codepoint.from_u32(UInt32(cb_raw)).value()
    var kind, modifiers = parse_cb(cb)

    # The upper left character position on the terminal is denoted as 1,1.
    # Subtract 1 to keep it synced with cursor
    var cx = UInt16(atol(parts[1])) - 1
    var cy = UInt16(atol(parts[2])) - 1

    # When button 3 in Cb is used to represent mouse release, you can't tell
    # which button was released. SGR mode solves this by having the sequence
    # end with a lowercase m if it's a button release and an uppercase M if
    # it's a button press.
    if last_byte == m_BYTE:
        # Convert Down to Up for release
        match kind:
            case .press(button):
                kind = MouseEventKind.release(button)
            case _:
                pass

    return InternalEvent.event(Event.mouse(MouseEvent(kind, cx, cy, modifiers)))


# ============================================================================
# Cursor Position Parsing
# ============================================================================


def parse_csi_cursor_position[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse cursor position response.

    Format: ESC [ Cy ; Cx R
      Cy - cursor row number (starting from 1)
      Cx - cursor column number (starting from 1)

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing the cursor position.

    Raises:
        ParseError if the parameters cannot be parsed.
    """
    # Buffer should start with CSI (ESC [) and end with R
    assert_starts_with[CSI](buffer)
    assert_ends_with["R"](buffer)

    # Parse the parameters between ESC[ and R
    var s = StringSpan(from_utf8=buffer[2 : len(buffer) - 1])
    var parts = s.split(";")

    if len(parts) < 2:
        raise could_not_parse_event_error()

    var y = UInt16(atol(parts[0])) - 1
    var x = UInt16(atol(parts[1])) - 1

    return InternalEvent.cursor_position(CursorPosition(x, y))


# ============================================================================
# Keyboard Enhancement Flags Parsing
# ============================================================================


def parse_csi_keyboard_enhancement_flags[
    origin: ImmOrigin, //
](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse keyboard enhancement flags response.

    Format: ESC [ ? flags u

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing the keyboard enhancement flags.

    Raises:
        ParseError if the buffer does not match the expected format.
    """
    # Buffer should start with ESC [ ? and end with u
    assert_starts_with[CSI + "?"](buffer)
    assert_ends_with["u"](buffer)
    if len(buffer) < 5:
        return None

    var bits = buffer[3]
    var flags = KeyboardEnhancementFlags(0)

    if bits & 1 != 0:
        flags.insert(KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES)
    if bits & 2 != 0:
        flags.insert(KeyboardEnhancementFlags.REPORT_EVENT_TYPES)
    if bits & 4 != 0:
        flags.insert(KeyboardEnhancementFlags.REPORT_ALTERNATE_KEYS)
    if bits & 8 != 0:
        flags.insert(KeyboardEnhancementFlags.REPORT_ALL_KEYS_AS_ESCAPE_CODES)

    return InternalEvent.keyboard_enhancement_flags(flags)


# ============================================================================
# Primary Device Attributes Parsing
# ============================================================================


def parse_csi_primary_device_attributes[
    origin: ImmOrigin, //
](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse primary device attributes response.

    Format: ESC [ 64 ; attr1 ; attr2 ; ... ; attrn ; c

    This is a stub - the response is not exposed in the public API.

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing primary device attributes.

    Raises:
        ParseError if the buffer does not match the expected format.
    """
    # Buffer should start with ESC [ ? and end with c
    assert_starts_with[CSI + "?"](buffer)
    assert_ends_with["c"](buffer)
    return InternalEvent.primary_device_attributes()


# ============================================================================
# Modifier Key Code Parsing
# ============================================================================


def parse_csi_modifier_key_code[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse CSI modifier key code sequence.

    Args:
        buffer: The input buffer starting with ESC [.

    Returns:
        Optional InternalEvent containing the key event.

    Raises:
        ParseError if the final key byte is not recognized.
    """
    # Parse the string portion between ESC[ and the final byte
    assert_starts_with[CSI](buffer)
    var s = StringSpan(from_utf8=buffer[2 : len(buffer) - 1])
    var parts = s.split(";")

    var modifiers = KeyModifiers.NONE
    var kind = KeyEventKind.Press

    if len(parts) > 1:
        # Try to parse modifier:kind format
        var mod_parts = parts[1].split(":")
        if len(mod_parts) >= 1 and mod_parts[0].count_codepoints() > 0:
            var modifier_mask = _parse_parameter(mod_parts[0])
            modifiers = parse_modifiers(modifier_mask)
            if len(mod_parts) >= 2:
                var kind_code = _parse_parameter(mod_parts[1])
                kind = parse_key_event_kind(kind_code)
    elif len(buffer) > 3:
        # Try to parse single digit modifier
        if Codepoint(buffer[len(buffer) - 2]).is_ascii_digit():
            modifiers = parse_modifiers(_char_to_digit(buffer[len(buffer) - 2]).value())
        else:
            raise could_not_parse_event_error()
        # var maybe_digit = _char_to_digit(buffer[len(buffer) - 2])
        # if maybe_digit:
        #     modifiers = parse_modifiers(maybe_digit.value())

    var key = buffer[len(buffer) - 1]

    var keycode: KeyCode
    if key == A_BYTE:
        keycode = KeyCode.up()
    elif key == B_BYTE:
        keycode = KeyCode.down()
    elif key == C_BYTE:
        keycode = KeyCode.right()
    elif key == D_BYTE:
        keycode = KeyCode.left()
    elif key == F_BYTE:
        keycode = KeyCode.end()
    elif key == H_BYTE:
        keycode = KeyCode.home()
    elif key == P_BYTE:
        keycode = KeyCode.function(1)
    elif key == Q_BYTE:
        keycode = KeyCode.function(2)
    elif key == R_BYTE:
        keycode = KeyCode.function(3)
    elif key == S_BYTE:
        keycode = KeyCode.function(4)
    else:
        raise could_not_parse_event_error()

    return InternalEvent.event(Event.key(KeyEvent(keycode, modifiers, kind)))


# ============================================================================
# Special Key Code Parsing
# ============================================================================


def parse_csi_special_key_code[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse CSI special key code sequence.

    Format: ESC [ number ; modifier ~

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing the key event.

    Raises:
        ParseError if the parameters cannot be parsed or the number does not
        map to a known special key code.
    """
    # Parse the string portion between ESC[ and ~
    assert_starts_with[CSI](buffer)
    assert_ends_with["~"](buffer)

    var s = StringSpan(from_utf8=buffer[2 : len(buffer) - 1])
    var parts = s.split(";")

    if len(parts) < 1 or parts[0].byte_length() == 0:
        raise could_not_parse_event_error()

    var first = _parse_parameter(parts[0])

    var modifiers = KeyModifiers.NONE
    var kind = KeyEventKind.Press
    var state = KeyEventState.NONE

    if len(parts) > 1:
        # Try to parse modifier:kind format
        var mod_parts = String(parts[1]).split(":")
        if len(mod_parts) >= 1 and mod_parts[0].byte_length() > 0:
            var modifier_mask = _parse_parameter(mod_parts[0])
            modifiers = parse_modifiers(modifier_mask)
            state = parse_modifiers_to_state(modifier_mask)
            if len(mod_parts) >= 2:
                var kind_code = _parse_parameter(mod_parts[1])
                kind = parse_key_event_kind(kind_code)

    var keycode: KeyCode
    if first == 1 or first == 7:
        keycode = KeyCode.home()
    elif first == 2:
        keycode = KeyCode.insert()
    elif first == 3:
        keycode = KeyCode.delete()
    elif first == 4 or first == 8:
        keycode = KeyCode.end()
    elif first == 5:
        keycode = KeyCode.page_up()
    elif first == 6:
        keycode = KeyCode.page_down()
    elif first >= 11 and first <= 15:
        keycode = KeyCode.function(first - 10)
    elif first >= 17 and first <= 21:
        keycode = KeyCode.function(first - 11)
    elif first >= 23 and first <= 26:
        keycode = KeyCode.function(first - 12)
    elif first >= 28 and first <= 29:
        keycode = KeyCode.function(first - 15)
    elif first >= 31 and first <= 34:
        keycode = KeyCode.function(first - 17)
    else:
        raise could_not_parse_event_error()

    var key_event = KeyEvent(keycode, modifiers, kind, state)
    return InternalEvent.event(Event.key(key_event))


# ============================================================================
# CSI U Encoded Key Code Parsing
# ============================================================================


def parse_csi_u_encoded_key_code[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse CSI u encoded key code (Kitty keyboard protocol).

    Format: CSI codepoint ; modifiers u (basic)
            CSI unicode-key-code:alternate-key-codes ; modifiers:event-type ; text-as-codepoints u (full)

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing the key event.

    Raises:
        ParseError if the codepoint or modifier parameters cannot be parsed.
    """
    # Parse the string portion between ESC[ and u
    assert_starts_with[CSI](buffer)
    assert_ends_with["u"](buffer)

    var s = StringSpan(from_utf8=buffer[2 : len(buffer) - 1])
    var parts = s.split(";")

    if len(parts) < 1:
        raise could_not_parse_event_error()

    # Parse the codepoint(s) - can be multiple separated by :
    var codepoint_parts = parts[0].split(":")
    if len(codepoint_parts) < 1 or codepoint_parts[0].count_codepoints() == 0:
        raise could_not_parse_event_error()

    var codepoint = _parse_codepoint_parameter(codepoint_parts[0])

    # Parse modifiers and kind
    var modifiers = KeyModifiers.NONE
    var kind = KeyEventKind.Press
    var state_from_modifiers = KeyEventState.NONE

    if len(parts) > 1:
        var mod_parts = parts[1].split(":")
        if len(mod_parts) >= 1 and mod_parts[0].count_codepoints() > 0:
            var modifier_mask = _parse_parameter(mod_parts[0])
            modifiers = parse_modifiers(modifier_mask)
            state_from_modifiers = parse_modifiers_to_state(modifier_mask)
            if len(mod_parts) >= 2:
                var kind_code = _parse_parameter(mod_parts[1])
                kind = parse_key_event_kind(kind_code)

    # Translate the codepoint to a keycode
    var keycode: KeyCode
    var state_from_keycode = KeyEventState.NONE

    var functional = translate_functional_key_code(codepoint)
    if functional:
        keycode = functional.value()[0]
        state_from_keycode = functional.value()[1]
    else:
        # Try to convert codepoint to character
        if codepoint == Codepoint(0x1B):
            keycode = KeyCode.esc()
        # TODO: Why does Enter come through as captial J?
        elif codepoint == Codepoint(0x0D) or codepoint == Codepoint(0x0A):  # \r or \n
            keycode = KeyCode.enter()
        elif codepoint == Codepoint(0x09):  # \t
            if modifiers.contains(KeyModifiers.SHIFT):
                keycode = KeyCode.back_tab()
            else:
                keycode = KeyCode.tab()
        elif codepoint == Codepoint(0x7F):  # DEL
            keycode = KeyCode.backspace()
        elif codepoint <= Codepoint(0x10FFFF):
            # Valid Unicode codepoint
            keycode = KeyCode.char(codepoint)
        else:
            raise could_not_parse_event_error()

    # Handle modifier key press adding the modifier
    match keycode:
        case .modifier(mod_code):
            if mod_code == ModifierKeyCode.LeftAlt or mod_code == ModifierKeyCode.RightAlt:
                modifiers.insert(KeyModifiers.ALT)
            elif mod_code == ModifierKeyCode.LeftControl or mod_code == ModifierKeyCode.RightControl:
                modifiers.insert(KeyModifiers.CONTROL)
            elif mod_code == ModifierKeyCode.LeftShift or mod_code == ModifierKeyCode.RightShift:
                modifiers.insert(KeyModifiers.SHIFT)
            elif mod_code == ModifierKeyCode.LeftSuper or mod_code == ModifierKeyCode.RightSuper:
                modifiers.insert(KeyModifiers.SUPER)
            elif mod_code == ModifierKeyCode.LeftHyper or mod_code == ModifierKeyCode.RightHyper:
                modifiers.insert(KeyModifiers.HYPER)
            elif mod_code == ModifierKeyCode.LeftMeta or mod_code == ModifierKeyCode.RightMeta:
                modifiers.insert(KeyModifiers.META)
        case _:
            pass

    # Handle shifted alternate keycode
    if modifiers.contains(KeyModifiers.SHIFT) and len(codepoint_parts) > 1:
        var shifted_codepoint = _parse_codepoint_parameter(codepoint_parts[1])
        if shifted_codepoint <= Codepoint(0x10FFFF):
            keycode = KeyCode.char(shifted_codepoint)
            modifiers.remove(KeyModifiers.SHIFT)

    var final_state = state_from_keycode | state_from_modifiers
    var key_event = KeyEvent(keycode, modifiers, kind, final_state)
    return InternalEvent.event(Event.key(key_event))


# ============================================================================
# Bracketed Paste Parsing
# ============================================================================


def parse_csi_bracketed_paste[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse bracketed paste sequence.

    Format: ESC [ 2 0 0 ~ pasted text ESC [ 2 0 1 ~

    Args:
        buffer: The input buffer.

    Returns:
        Optional InternalEvent containing the paste event.

    Raises:
        ParseError if the buffer does not start with the bracketed paste prefix.
    """
    # Check if we have the end sequence
    # ESC [ 2 0 1 ~ = \x1b[201~
    assert_starts_with[CSI + "200~"](buffer)
    if not ends_with["201~"](buffer):
        return None

    # Extract the pasted content
    # The pasted text is between the start sequence (6 bytes) and the end sequence (6 bytes)
    return InternalEvent.event(Event.paste(String(from_utf8_lossy=buffer[6 : len(buffer) - 6])))


# ============================================================================
# UTF-8 Character Parsing
# ============================================================================


def parse_utf8_char[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[Codepoint]:
    """Parse a UTF-8 encoded character from the buffer.

    Args:
        buffer: The input buffer.

    Returns:
        Optional Codepoint if successfully parsed, None if more bytes needed.

    Raises:
        ParseError if the bytes are invalid UTF-8.
    """
    if len(buffer) == 0:
        return None

    try:
        var input = StringSpan(from_utf8=buffer)
        if input.count_codepoints() > 1:
            raise Error("Expected a single character, got multiple codepoints")
        return Codepoint(input)
    except:
        pass

    # Manual UTF-8 parsing to determine if we have enough bytes for a valid character
    var first_byte = buffer[0]
    var required_bytes: Int

    # Determine number of bytes needed based on first byte
    if first_byte <= 0x7F:
        # ASCII: 0xxxxxxx
        required_bytes = 1
    elif first_byte >= 0xC0 and first_byte <= 0xDF:
        # 2 bytes: 110xxxxx 10xxxxxx
        required_bytes = 2
    elif first_byte >= 0xE0 and first_byte <= 0xEF:
        # 3 bytes: 1110xxxx 10xxxxxx 10xxxxxx
        required_bytes = 3
    elif first_byte >= 0xF0 and first_byte <= 0xF7:
        # 4 bytes: 11110xxx 10xxxxxx 10xxxxxx 10xxxxxx
        required_bytes = 4
    else:
        # Invalid first byte (continuation byte or invalid)
        raise could_not_parse_event_error()

    # Check continuation bytes
    if required_bytes > 1 and len(buffer) > 1:
        for i in range(1, min(required_bytes, len(buffer))):
            var byte = buffer[i]
            if (byte & 0b1100_0000) != 0b1000_0000:
                raise could_not_parse_event_error()

    if len(buffer) < required_bytes:
        # Need more bytes
        return None

    # Decode the codepoint
    var codepoint: UInt32
    if required_bytes == 1:
        codepoint = UInt32(first_byte)
    elif required_bytes == 2:
        codepoint = ((UInt32(first_byte) & 0x1F) << 6) | (UInt32(buffer[1]) & 0x3F)
    elif required_bytes == 3:
        codepoint = ((UInt32(first_byte) & 0x0F) << 12) | ((UInt32(buffer[1]) & 0x3F) << 6) | (UInt32(buffer[2]) & 0x3F)
    else:
        codepoint = (
            ((UInt32(first_byte) & 0x07) << 18)
            | ((UInt32(buffer[1]) & 0x3F) << 12)
            | ((UInt32(buffer[2]) & 0x3F) << 6)
            | (UInt32(buffer[3]) & 0x3F)
        )

    var result = Codepoint.from_u32(codepoint)
    if not result:
        raise could_not_parse_event_error()

    return result.value()


# ============================================================================
# Helper: Character code to event
# ============================================================================


def char_code_to_event(code: KeyCode) -> KeyEvent:
    """Convert a KeyCode to a KeyEvent, adding SHIFT modifier for uppercase.

    Args:
        code: The KeyCode.

    Returns:
        A KeyEvent with appropriate modifiers.
    """
    var modifiers = KeyModifiers.NONE
    match code:
        case .char(character):
            if character.is_ascii_upper():
                modifiers = KeyModifiers.SHIFT
        case _:
            pass
    return KeyEvent(code, modifiers)


# ============================================================================
# CSI Sequence Parsing
# ============================================================================

comptime E_BYTE = "E".as_bytes()[0]
"""ASCII byte value for 'E'."""
comptime O_BYTE = "O".as_bytes()[0]
"""ASCII byte value for 'O'."""
comptime D_BYTE = "D".as_bytes()[0]
"""ASCII byte value for 'D'."""
comptime C_BYTE = "C".as_bytes()[0]
"""ASCII byte value for 'C'."""
comptime A_BYTE = "A".as_bytes()[0]
"""ASCII byte value for 'A'."""
comptime B_BYTE = "B".as_bytes()[0]
"""ASCII byte value for 'B'."""
comptime H_BYTE = "H".as_bytes()[0]
"""ASCII byte value for 'H'."""
comptime F_BYTE = "F".as_bytes()[0]
"""ASCII byte value for 'F'."""
comptime P_BYTE = "P".as_bytes()[0]
"""ASCII byte value for 'P'."""
comptime S_BYTE = "S".as_bytes()[0]
"""ASCII byte value for 'S'."""
comptime Z_BYTE = "Z".as_bytes()[0]
"""ASCII byte value for 'Z'."""
comptime M_BYTE = "M".as_bytes()[0]
"""ASCII byte value for 'M'."""
comptime I_BYTE = "I".as_bytes()[0]
"""ASCII byte value for 'I'."""
comptime Q_BYTE = "Q".as_bytes()[0]
"""ASCII byte value for 'Q'."""
comptime R_BYTE = "R".as_bytes()[0]
"""ASCII byte value for 'R'."""
comptime LBRACKET_BYTE = "[".as_bytes()[0]
"""ASCII byte value for '['."""
comptime CR_BYTE = "\r".as_bytes()[0]
"""ASCII byte value for carriage return ('\\r')."""
comptime LF_BYTE = "\n".as_bytes()[0]
"""ASCII byte value for line feed ('\\n')."""
comptime TAB_BYTE = "\t".as_bytes()[0]
"""ASCII byte value for tab ('\\t')."""
comptime SEMICOLON_BYTE = ";".as_bytes()[0]
"""ASCII byte value for ';'."""
comptime QUESTION_BYTE = "?".as_bytes()[0]
"""ASCII byte value for '?'."""
comptime TILDE_BYTE = "~".as_bytes()[0]
"""ASCII byte value for '~'."""
comptime u_BYTE = "u".as_bytes()[0]
"""ASCII byte value for 'u'."""
comptime c_BYTE = "c".as_bytes()[0]
"""ASCII byte value for 'c'."""
comptime m_BYTE = "m".as_bytes()[0]
"""ASCII byte value for 'm'."""
comptime ZERO_BYTE = "0".as_bytes()[0]
"""ASCII byte value for '0'."""
comptime ONE_BYTE = "1".as_bytes()[0]
"""ASCII byte value for '1'."""
comptime TWO_BYTE = "2".as_bytes()[0]
"""ASCII byte value for '2'."""
comptime THREE_BYTE = "3".as_bytes()[0]
"""ASCII byte value for '3'."""
comptime FOUR_BYTE = "4".as_bytes()[0]
"""ASCII byte value for '4'."""
comptime NINE_BYTE = "9".as_bytes()[0]
"""ASCII byte value for '9'."""
comptime LESS_THAN_BYTE = "<".as_bytes()[0]
"""ASCII byte value for '<'."""
comptime DEL_BYTE = 0x7F
"""ASCII byte value for the DEL (delete) control character."""
comptime CTRL_A = 0x01
"""Control character for Ctrl+A."""
comptime CTRL_Z = 0x1A
"""Control character for Ctrl+Z."""
comptime CTRL_SPACE = 0x00
"""Control character for Ctrl+Space (NUL)."""
comptime CTRL_4 = 0x1C
"""Control character for Ctrl+4 (file separator)."""
comptime CTRL_7 = 0x1F
"""Control character for Ctrl+7 (unit separator)."""


def parse_csi[origin: ImmOrigin, //](buffer: Span[UInt8, origin]) raises -> Optional[InternalEvent]:
    """Parse a CSI (Control Sequence Introducer) escape sequence.

    CSI sequences start with ESC [ and are used for various terminal commands.

    Args:
        buffer: The input buffer starting with ESC [.

    Returns:
        Optional InternalEvent if successfully parsed.

    Raises:
        ParseError if the sequence cannot be parsed.
    """
    assert_starts_with[CSI](buffer)
    if len(buffer) == 2:
        return None

    var third_byte = buffer[2]

    if third_byte == LBRACKET_BYTE:
        # ESC [ [ - Linux console F1-F5
        if len(buffer) == 3:
            return None

        var fourth_byte = buffer[3]
        if fourth_byte >= A_BYTE and fourth_byte <= E_BYTE:
            var fn_num = 1 + fourth_byte - A_BYTE
            return InternalEvent.event(Event.key(KeyEvent(KeyCode.function(fn_num), KeyModifiers.NONE)))
        else:
            raise could_not_parse_event_error()

    elif third_byte == D_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.left(), KeyModifiers.NONE)))
    elif third_byte == C_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.right(), KeyModifiers.NONE)))
    elif third_byte == A_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.up(), KeyModifiers.NONE)))
    elif third_byte == B_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.down(), KeyModifiers.NONE)))
    elif third_byte == H_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.home(), KeyModifiers.NONE)))
    elif third_byte == F_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.end(), KeyModifiers.NONE)))
    elif third_byte == Z_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.back_tab(), KeyModifiers.SHIFT, KeyEventKind.Press)))
    elif third_byte == M_BYTE:
        return parse_csi_normal_mouse(buffer)
    elif third_byte == LESS_THAN_BYTE:
        return parse_csi_sgr_mouse(buffer)
    elif third_byte == I_BYTE:
        return InternalEvent.event(Event.focus_gained())
    elif third_byte == O_BYTE:
        return InternalEvent.event(Event.focus_lost())
    elif third_byte == SEMICOLON_BYTE:
        return parse_csi_modifier_key_code(buffer)
    elif third_byte == P_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.function(1), KeyModifiers.NONE)))
    elif third_byte == Q_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.function(2), KeyModifiers.NONE)))
    elif third_byte == S_BYTE:
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.function(4), KeyModifiers.NONE)))
    elif third_byte == QUESTION_BYTE:
        # ESC [ ? ... check last byte
        var last_byte = buffer[len(buffer) - 1]
        if last_byte == u_BYTE:
            return parse_csi_keyboard_enhancement_flags(buffer)
        elif last_byte == c_BYTE:
            return parse_csi_primary_device_attributes(buffer)
        else:
            return None
    elif third_byte >= ZERO_BYTE and third_byte <= NINE_BYTE:
        # Numbered escape code
        if len(buffer) == 3:
            return None

        # The final byte of a CSI sequence can be in the range 64-126
        var last_byte = buffer[len(buffer) - 1]
        if last_byte < 64 or last_byte > 126:
            return None

        # Check for bracketed paste
        if starts_with[CSI + "200~"](buffer):
            return parse_csi_bracketed_paste(buffer)

        if last_byte == M_BYTE:
            return parse_csi_rxvt_mouse(buffer)
        elif last_byte == TILDE_BYTE:
            return parse_csi_special_key_code(buffer)
        elif last_byte == u_BYTE:
            return parse_csi_u_encoded_key_code(buffer)
        elif last_byte == R_BYTE:
            return parse_csi_cursor_position(buffer)
        else:
            return parse_csi_modifier_key_code(buffer)
    else:
        raise could_not_parse_event_error()


# ============================================================================
# Main Event Parsing
# ============================================================================


def parse_event[
    origin: ImmOrigin, //
](buffer: Span[UInt8, origin], input_available: Bool, raw_mode: Bool = True) raises -> Optional[InternalEvent]:
    """Parse a terminal input event from a byte buffer.

    This is the main entry point for parsing terminal input.

    Args:
        buffer: The input buffer containing terminal input bytes.
        input_available: Whether more input may be available (affects ESC handling).
        raw_mode: Whether the terminal the bytes came from is in raw mode. In
            cooked mode the terminal translates `\\r` into `\\n`, so `\\n` means
            Enter. In raw mode that translation is disabled and `\\n` is Ctrl+J.

    Returns:
        Optional InternalEvent:
        - None: Wait for more bytes
        - Some(event): Successfully parsed event

    Raises:
        ParseError: Failed to parse event, buffer should be cleared.
    """
    if len(buffer) == 0:
        return None

    comptime ESC_BYTE = ESC.as_bytes()[0]
    var first_byte = buffer[0]
    if first_byte == ESC_BYTE:  # ESC
        if len(buffer) == 1:
            if input_available:
                # Possible ESC sequence, wait for more
                return None
            else:
                # Just ESC key
                return InternalEvent.event(Event.key(KeyEvent(KeyCode.esc(), KeyModifiers.NONE)))
        else:
            var second_byte = buffer[1]
            if second_byte == O_BYTE:
                # ESC O - SS3 sequence
                if len(buffer) == 2:
                    return None

                var third_byte = buffer[2]
                if third_byte == D_BYTE:
                    return InternalEvent.event(Event.key(KeyEvent(KeyCode.left(), KeyModifiers.NONE)))
                elif third_byte == C_BYTE:
                    return InternalEvent.event(Event.key(KeyEvent(KeyCode.right(), KeyModifiers.NONE)))
                elif third_byte == A_BYTE:
                    return InternalEvent.event(Event.key(KeyEvent(KeyCode.up(), KeyModifiers.NONE)))
                elif third_byte == B_BYTE:
                    return InternalEvent.event(Event.key(KeyEvent(KeyCode.down(), KeyModifiers.NONE)))
                elif third_byte == H_BYTE:
                    return InternalEvent.event(Event.key(KeyEvent(KeyCode.home(), KeyModifiers.NONE)))
                elif third_byte == F_BYTE:
                    return InternalEvent.event(Event.key(KeyEvent(KeyCode.end(), KeyModifiers.NONE)))
                elif third_byte >= P_BYTE and third_byte <= S_BYTE:
                    # F1-F4
                    var fn_num = 1 + third_byte - P_BYTE
                    return InternalEvent.event(Event.key(KeyEvent(KeyCode.function(fn_num), KeyModifiers.NONE)))
                else:
                    raise could_not_parse_event_error()
            elif second_byte == LBRACKET_BYTE:
                return parse_csi(buffer)
            elif second_byte == ESC_BYTE:
                # Double ESC
                return InternalEvent.event(Event.key(KeyEvent(KeyCode.esc(), KeyModifiers.NONE)))
            else:
                # Alt + key combination
                # Parse the rest recursively and add ALT modifier
                var result = parse_event(buffer[1:], input_available, raw_mode)
                if result:
                    var event = result.value()
                    var inner_event = event.as_event()
                    if inner_event:
                        match inner_event.value():
                            case .key(key):
                                var key_event = key
                                key_event.modifiers = key_event.modifiers | KeyModifiers.ALT
                                return InternalEvent.event(Event.key(key_event))
                            case _:
                                return event
                    # # For non-key events (or non-modifiable events), reconstruct the event
                    # if event.is_cursor_position():
                    #     return InternalEvent(event.as_cursor_position())
                    # elif event.is_keyboard_enhancement_flags():
                    #     return InternalEvent(event.as_keyboard_enhancement_flags())
                    # elif event.is_primary_device_attributes():
                    #     return InternalEvent(event.as_primary_device_attributes())
                return None

    elif first_byte == CR_BYTE:  # \r or \n - Enter
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.enter(), KeyModifiers.NONE)))

    # \n = 0xA, which is also the keycode for Ctrl+J. The only reason we get
    # newlines as input is because the terminal converts \r into \n for us. When we
    # enter raw mode, we disable that, so \n no longer has any meaning - it's better to
    # use Ctrl+J. Waiting to handle it here means it gets picked up later
    elif first_byte == LF_BYTE and not raw_mode:  # \n - Enter (only in cooked mode)
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.enter(), KeyModifiers.NONE)))

    elif first_byte == TAB_BYTE:  # \t - Tab
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.tab(), KeyModifiers.NONE)))

    elif first_byte == DEL_BYTE:  # DEL - Backspace
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.backspace(), KeyModifiers.NONE)))

    elif first_byte >= CTRL_A and first_byte <= CTRL_Z:  # Ctrl+A through Ctrl+Z
        var char_code = first_byte - CTRL_A + A_BYTE
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.from_byte(char_code), KeyModifiers.CONTROL)))

    elif first_byte >= CTRL_4 and first_byte <= CTRL_7:  # Ctrl+4 through Ctrl+7
        var char_code = first_byte - CTRL_4 + FOUR_BYTE
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.from_byte(char_code), KeyModifiers.CONTROL)))

    elif first_byte == CTRL_SPACE:  # Ctrl+Space
        return InternalEvent.event(Event.key(KeyEvent(KeyCode.from_string(" "), KeyModifiers.CONTROL)))

    else:
        # Try to parse UTF-8 character
        var maybe_char = parse_utf8_char(buffer)
        if not maybe_char:
            return None
        var c = maybe_char.value()
        var key_event = char_code_to_event(KeyCode.char(c))
        return InternalEvent.event(Event.key(key_event))

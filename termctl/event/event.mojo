"""Event module for terminal input handling.

This module provides functionality to read keyboard, mouse, and terminal resize events.
It includes types for representing various input events and their properties.

**Important:** Make sure to enable raw mode for keyboard events to work properly.

## Mouse and Focus Events

Mouse and focus events are not enabled by default. You have to enable them with
the EnableMouseCapture / EnableFocusChange commands.
"""


# ============================================================================
# Keyboard Enhancement Flags (bitflags)
# ============================================================================


struct KeyboardEnhancementFlags(Equatable, TrivialRegisterPassable, Writable):
    """Represents special flags that tell compatible terminals to add extra information to keyboard events.

    See https://sw.kovidgoyal.net/kitty/keyboard-protocol/#progressive-enhancement for more information.
    """

    var value: UInt8
    """The raw bits representing the enabled keyboard enhancement flags."""

    comptime DISAMBIGUATE_ESCAPE_CODES = KeyboardEnhancementFlags(0b0000_0001)
    """Represent Escape and modified keys using CSI-u sequences, so they can be unambiguously read."""
    comptime REPORT_EVENT_TYPES = KeyboardEnhancementFlags(0b0000_0010)
    """Add extra events with KeyEvent.kind set to KeyEventKind::Repeat or KeyEventKind::Release
    when keys are autorepeated or released."""
    comptime REPORT_ALTERNATE_KEYS = KeyboardEnhancementFlags(0b0000_0100)
    """Send alternate keycodes in addition to the base keycode."""
    comptime REPORT_ALL_KEYS_AS_ESCAPE_CODES = KeyboardEnhancementFlags(0b0000_1000)
    """Represent all keyboard events as CSI-u sequences."""

    def __init__(out self, value: UInt8):
        """Creates a new instance wrapping the given raw bits.

        Args:
            value: The raw bits representing the enabled keyboard enhancement flags.
        """
        self.value = value

    def __or__(self, other: Self) -> Self:
        """Returns the bitwise OR of self and other.

        Args:
            other: The other flags to combine with.

        Returns:
            A new instance with the union of both flag sets.
        """
        return Self(self.value | other.value)

    def __and__(self, other: Self) -> Self:
        """Returns the bitwise AND of self and other.

        Args:
            other: The other flags to combine with.

        Returns:
            A new instance with only the flags present in both flag sets.
        """
        return Self(self.value & other.value)

    def __xor__(self, other: Self) -> Self:
        """Returns the bitwise XOR of self and other.

        Args:
            other: The other flags to combine with.

        Returns:
            A new instance with the flags present in exactly one of the two flag sets.
        """
        return Self(self.value ^ other.value)

    def __invert__(self) -> Self:
        """Returns the bitwise complement of self.

        Returns:
            A new instance with all bits flipped.
        """
        return Self(~self.value)

    def __eq__(self, other: Self) -> Bool:
        """Checks equality with another instance.

        Args:
            other: The other instance to compare with.

        Returns:
            True if both instances have the same raw bits, False otherwise.
        """
        return self.value == other.value

    def contains(self, other: Self) -> Bool:
        """Check if this flag set contains all flags from other.

        Args:
            other: The flags to check for.

        Returns:
            True if all flags in other are set in self, False otherwise.
        """
        return (self.value & other.value) == other.value

    def insert(mut self, other: Self):
        """Insert the specified flags.

        Args:
            other: The flags to insert.
        """
        self.value = self.value | other.value

    def remove(mut self, other: Self):
        """Remove the specified flags.

        Args:
            other: The flags to remove.
        """
        self.value = self.value & (~other.value)

    def bits(self) -> UInt8:
        """Return the raw bits value.

        Returns:
            The raw bits representing the enabled keyboard enhancement flags.
        """
        return self.value

    def is_empty(self) -> Bool:
        """Check if no flags are set.

        Returns:
            True if no flags are set, False otherwise.
        """
        return self.value == 0


# ============================================================================
# Key Modifiers (bitflags)
# ============================================================================


@fieldwise_init
struct KeyModifiers(Equatable, TrivialRegisterPassable, Writable):
    """Represents key modifiers (shift, control, alt, etc.).

    Note: SUPER, HYPER, and META can only be read if
    KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES has been enabled.
    """

    var value: UInt8
    """The raw bits representing the enabled key modifiers."""

    comptime NONE = KeyModifiers(0b0000_0000)
    """No modifiers are pressed."""
    comptime SHIFT = KeyModifiers(0b0000_0001)
    """The Shift key is pressed."""
    comptime CONTROL = KeyModifiers(0b0000_0010)
    """The Control key is pressed."""
    comptime ALT = KeyModifiers(0b0000_0100)
    """The Alt (Option on macOS) key is pressed."""
    comptime SUPER = KeyModifiers(0b0000_1000)
    """The Super (Command on macOS) key is pressed."""
    comptime HYPER = KeyModifiers(0b0001_0000)
    """The Hyper key is pressed."""
    comptime META = KeyModifiers(0b0010_0000)
    """The Meta key is pressed."""

    def __or__(self, other: Self) -> Self:
        """Returns the bitwise OR of self and other.

        Args:
            other: The other modifiers to combine with.

        Returns:
            A new instance with the union of both modifier sets.
        """
        return Self(self.value | other.value)

    def __and__(self, other: Self) -> Self:
        """Returns the bitwise AND of self and other.

        Args:
            other: The other modifiers to combine with.

        Returns:
            A new instance with only the modifiers present in both modifier sets.
        """
        return Self(self.value & other.value)

    def __xor__(self, other: Self) -> Self:
        """Returns the bitwise XOR of self and other.

        Args:
            other: The other modifiers to combine with.

        Returns:
            A new instance with the modifiers present in exactly one of the two modifier sets.
        """
        return Self(self.value ^ other.value)

    def __invert__(self) -> Self:
        """Returns the bitwise complement of self.

        Returns:
            A new instance with all bits flipped.
        """
        return Self(~self.value)

    def __eq__(self, other: Self) -> Bool:
        """Checks equality with another instance.

        Args:
            other: The other instance to compare with.

        Returns:
            True if both instances have the same raw bits, False otherwise.
        """
        return self.value == other.value

    def contains(self, other: Self) -> Bool:
        """Check if this modifier set contains all modifiers from other.

        Args:
            other: The modifiers to check for.

        Returns:
            True if all modifiers in other are set in self, False otherwise.
        """
        return (self.value & other.value) == other.value

    def insert(mut self, other: Self):
        """Insert the specified modifiers.

        Args:
            other: The modifiers to insert.
        """
        self.value = self.value | other.value

    def remove(mut self, other: Self):
        """Remove the specified modifiers.

        Args:
            other: The modifiers to remove.
        """
        self.value = self.value & (~other.value)

    def is_empty(self) -> Bool:
        """Check if no modifiers are set.

        Returns:
            True if no modifiers are set, False otherwise.
        """
        return self.value == 0

    def write_to(self, mut writer: Some[Writer]):
        """Format the key modifiers joined by a '+' character.

        On macOS, control is "Control", alt is "Option", and super is "Command".

        Args:
            writer: The writer to write the formatted key modifiers to.
        """
        var parts = List[String]()
        if self.contains(Self.SHIFT):
            parts.append("Shift")
        if self.contains(Self.CONTROL):
            parts.append("Control")
        if self.contains(Self.ALT):
            parts.append("Option")  # macOS style
        if self.contains(Self.SUPER):
            parts.append("Command")  # macOS style
        if self.contains(Self.HYPER):
            parts.append("Hyper")
        if self.contains(Self.META):
            parts.append("Meta")

        if len(parts) == 0:
            return

        writer.write("+".join(parts))


# ============================================================================
# Key Event State (bitflags)
# ============================================================================


@fieldwise_init
struct KeyEventState(Equatable, TrivialRegisterPassable, Writable):
    """Represents extra state about the key event.

    Note: This state can only be read if
    KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES has been enabled.
    """

    var value: UInt8
    """The raw bits representing the key event state."""

    comptime NONE = KeyEventState(0b0000_0000)
    """The key event origins from the keypad."""
    comptime KEYPAD = KeyEventState(0b0000_0001)
    """Caps Lock was enabled for this key event."""
    comptime CAPS_LOCK = KeyEventState(0b0000_0010)
    """Num Lock was enabled for this key event."""
    comptime NUM_LOCK = KeyEventState(0b0000_0100)
    """The key event was generated by auto-repeat."""

    def __or__(self, other: Self) -> Self:
        """Returns the bitwise OR of self and other.

        Args:
            other: The other state to combine with.

        Returns:
            A new instance with the union of both state sets.
        """
        return Self(self.value | other.value)

    def __and__(self, other: Self) -> Self:
        """Returns the bitwise AND of self and other.

        Args:
            other: The other state to combine with.

        Returns:
            A new instance with only the flags present in both state sets.
        """
        return Self(self.value & other.value)

    def __eq__(self, other: Self) -> Bool:
        """Checks equality with another instance.

        Args:
            other: The other instance to compare with.

        Returns:
            True if both instances have the same raw bits, False otherwise.
        """
        return self.value == other.value

    def write_to(self, mut writer: Some[Writer]):
        """Format the key event state joined by a '+' character.

        Args:
            writer: The writer to write the formatted key event state to.
        """
        var parts = List[String]()
        if self.contains(Self.KEYPAD):
            parts.append("Keypad")
        if self.contains(Self.CAPS_LOCK):
            parts.append("Caps Lock")
        if self.contains(Self.NUM_LOCK):
            parts.append("Num Lock")

        if len(parts) == 0:
            return

        writer.write("+".join(parts))

    def write_repr_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the key event state to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        writer.write("KeyEventState(", self.value, ")")

    def contains(self, other: Self) -> Bool:
        """Check if this state contains all flags from other.

        Args:
            other: The state flags to check for.

        Returns:
            True if all flags in other are set in self, False otherwise.
        """
        return (self.value & other.value) == other.value

    def is_empty(self) -> Bool:
        """Check if no state flags are set.

        Returns:
            True if no state flags are set, False otherwise.
        """
        return self.value == 0


# ============================================================================
# Key Event Kind (using struct constants since no enums)
# ============================================================================


@fieldwise_init
struct KeyEventKind(Equatable, TrivialRegisterPassable, Writable):
    """Represents a keyboard event kind."""

    var value: UInt8
    """The specific kind of key event."""

    comptime Press = KeyEventKind(0)
    """Event for key press."""
    comptime Repeat = KeyEventKind(1)
    """Event for key auto-repeat."""
    comptime Release = KeyEventKind(2)
    """Event for key release."""

    def __eq__(self, other: Self) -> Bool:
        """Checks equality with another instance.

        Args:
            other: The other instance to compare with.

        Returns:
            True if both instances represent the same key event kind, False otherwise.
        """
        return self.value == other.value

    def write_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the key event kind to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        if self == Self.Press:
            writer.write("Press")
        elif self == Self.Repeat:
            writer.write("Repeat")
        else:
            writer.write("Release")

    def write_repr_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the key event kind to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        writer.write("KeyEventKind(", self.value, ")")


# ============================================================================
# Media Key Code (using struct constants since no enums)
# ============================================================================


@fieldwise_init
struct MediaKeyCode(Equatable, TrivialRegisterPassable, Writable):
    """Represents a media key."""

    var value: UInt8
    """The specific media key code."""

    comptime Play = MediaKeyCode(0)
    """Play."""
    comptime Pause = MediaKeyCode(1)
    """Pause."""
    comptime PlayPause = MediaKeyCode(2)
    """Play/Pause."""
    comptime Reverse = MediaKeyCode(3)
    """Reverse."""
    comptime Stop = MediaKeyCode(4)
    """Stop."""
    comptime FastForward = MediaKeyCode(5)
    """Fast Forward."""
    comptime Rewind = MediaKeyCode(6)
    """Rewind."""
    comptime TrackNext = MediaKeyCode(7)
    """Next Track."""
    comptime TrackPrevious = MediaKeyCode(8)
    """Previous Track."""
    comptime Record = MediaKeyCode(9)
    """Record."""
    comptime LowerVolume = MediaKeyCode(10)
    """Lower Volume."""
    comptime RaiseVolume = MediaKeyCode(11)
    """Raise Volume."""
    comptime MuteVolume = MediaKeyCode(12)
    """Mute Volume."""

    def __eq__(self, other: Self) -> Bool:
        """Checks equality with another instance.

        Args:
            other: The other instance to compare with.

        Returns:
            True if both instances represent the same media key, False otherwise.
        """
        return self.value == other.value

    def write_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the media key code to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        if self == Self.Play:
            writer.write("Play")
        elif self == Self.Pause:
            writer.write("Pause")
        elif self == Self.PlayPause:
            writer.write("Play/Pause")
        elif self == Self.Reverse:
            writer.write("Reverse")
        elif self == Self.Stop:
            writer.write("Stop")
        elif self == Self.FastForward:
            writer.write("Fast Forward")
        elif self == Self.Rewind:
            writer.write("Rewind")
        elif self == Self.TrackNext:
            writer.write("Next Track")
        elif self == Self.TrackPrevious:
            writer.write("Previous Track")
        elif self == Self.Record:
            writer.write("Record")
        elif self == Self.LowerVolume:
            writer.write("Lower Volume")
        elif self == Self.RaiseVolume:
            writer.write("Raise Volume")
        else:
            writer.write("Mute Volume")

    def write_repr_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the media key code to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        writer.write("MediaKeyCode(", self.value, ")")


# ============================================================================
# Modifier Key Code (using struct constants since no enums)
# ============================================================================


@fieldwise_init
struct ModifierKeyCode(Equatable, TrivialRegisterPassable, Writable):
    """Represents a modifier key.

    On macOS, control is "Control", alt is "Option", and super is "Command".
    """

    var value: UInt8
    """The specific modifier key code."""

    comptime LeftShift = ModifierKeyCode(0)
    """Left Shift."""
    comptime LeftControl = ModifierKeyCode(1)
    """Left Control."""
    comptime LeftAlt = ModifierKeyCode(2)
    """Left Option."""
    comptime LeftSuper = ModifierKeyCode(3)
    """Left Command."""
    comptime LeftHyper = ModifierKeyCode(4)
    """Left Hyper."""
    comptime LeftMeta = ModifierKeyCode(5)
    """Left Meta."""
    comptime RightShift = ModifierKeyCode(6)
    """Right Shift."""
    comptime RightControl = ModifierKeyCode(7)
    """Right Control."""
    comptime RightAlt = ModifierKeyCode(8)
    """Right Option."""
    comptime RightSuper = ModifierKeyCode(9)
    """Right Command."""
    comptime RightHyper = ModifierKeyCode(10)
    """Right Hyper."""
    comptime RightMeta = ModifierKeyCode(11)
    """Right Meta."""
    comptime IsoLevel3Shift = ModifierKeyCode(12)
    """Iso Level 3 Shift."""
    comptime IsoLevel5Shift = ModifierKeyCode(13)
    """Iso Level 5 Shift."""

    def __eq__(self, other: Self) -> Bool:
        """Checks equality with another instance.

        Args:
            other: The other instance to compare with.

        Returns:
            True if both instances represent the same modifier key, False otherwise.
        """
        return self.value == other.value

    def write_to(self, mut writer: Some[Writer]):
        """Format the modifier key (macOS style).

        Args:
            writer: The writer to write the formatted modifier key to.
        """
        if self == Self.LeftShift:
            writer.write("Left Shift")
        elif self == Self.LeftControl:
            writer.write("Left Control")
        elif self == Self.LeftAlt:
            writer.write("Left Option")  # macOS style
        elif self == Self.LeftSuper:
            writer.write("Left Command")  # macOS style
        elif self == Self.LeftHyper:
            writer.write("Left Hyper")
        elif self == Self.LeftMeta:
            writer.write("Left Meta")
        elif self == Self.RightShift:
            writer.write("Right Shift")
        elif self == Self.RightControl:
            writer.write("Right Control")
        elif self == Self.RightAlt:
            writer.write("Right Option")  # macOS style
        elif self == Self.RightSuper:
            writer.write("Right Command")  # macOS style
        elif self == Self.RightHyper:
            writer.write("Right Hyper")
        elif self == Self.RightMeta:
            writer.write("Right Meta")
        elif self == Self.IsoLevel3Shift:
            writer.write("Iso Level 3 Shift")
        else:
            writer.write("Iso Level 5 Shift")

    def write_repr_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the modifier key code to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        writer.write("ModifierKeyCode(", self.value, ")")


# ============================================================================
# Key Code
# ============================================================================


union KeyCode(Equatable, ImplicitlyCopyable, Writable):
    """Represents a key.

    On macOS, `backspace` renders as "Delete", `delete` as "Fwd Del", and
    `enter` as "Return".
    """

    case backspace()
    """The Backspace key. Called Delete on macOS."""
    case enter()
    """The Enter key. Called Return on macOS."""
    case left()
    """The Left arrow key."""
    case right()
    """The Right arrow key."""
    case up()
    """The Up arrow key."""
    case down()
    """The Down arrow key."""
    case home()
    """The Home key."""
    case end()
    """The End key."""
    case page_up()
    """The Page Up key."""
    case page_down()
    """The Page Down key."""
    case tab()
    """The Tab key."""
    case back_tab()
    """The Back Tab key, Shift + Tab."""
    case delete()
    """The Delete key. Called Fwd Del on macOS."""
    case insert()
    """The Insert key."""
    case null()
    """A null byte, which no key produces on its own."""
    case esc()
    """The Escape key."""
    case caps_lock()
    """The Caps Lock key.

    Only emitted if `KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES` has
    been enabled.
    """
    case scroll_lock()
    """The Scroll Lock key.

    Only emitted if `KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES` has
    been enabled.
    """
    case num_lock()
    """The Num Lock key.

    Only emitted if `KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES` has
    been enabled.
    """
    case print_screen()
    """The Print Screen key.

    Only emitted if `KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES` has
    been enabled.
    """
    case pause()
    """The Pause key.

    Only emitted if `KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES` has
    been enabled.
    """
    case menu()
    """The Menu key.

    Only emitted if `KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES` has
    been enabled.
    """
    case keypad_begin()
    """The Begin key on the keypad, the 5 with Num Lock off.

    Only emitted if `KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES` has
    been enabled.
    """
    case function(UInt8)
    """A function key, carrying its number: 1 for F1, 2 for F2, and so on."""
    case char(Codepoint)
    """A character key, carrying the character it produced."""
    case media(MediaKeyCode)
    """A media key.

    Only emitted if `KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES` has
    been enabled.
    """
    case modifier(ModifierKeyCode)
    """A modifier key pressed on its own.

    Only emitted if `KeyboardEnhancementFlags.REPORT_EVENT_TYPES` and
    `KeyboardEnhancementFlags.REPORT_ALL_KEYS_AS_ESCAPE_CODES` have been
    enabled.
    """

    @staticmethod
    def from_string(char: StringSpan) -> Self:
        """Creates a character key from the first codepoint of a string.

        Args:
            char: The string whose first codepoint the key produced.

        Returns:
            The character key, or the null key if the string is empty.
        """
        for codepoint in char.codepoints():
            return Self.char(codepoint)
        return Self.null()

    @staticmethod
    def from_byte(char: UInt8) -> Self:
        """Creates a character key from a byte.

        Args:
            char: The byte the key produced, which must be ASCII.

        Returns:
            The character key.
        """
        return Self.char(Codepoint(char))

    @staticmethod
    def from_u32(char: UInt32) raises -> Self:
        """Creates a character key from a Unicode codepoint value.

        Args:
            char: The codepoint value the key produced.

        Raises:
            Error: If the value is not a valid Unicode codepoint.

        Returns:
            The character key.
        """
        var codepoint = Codepoint.from_u32(char)
        if not codepoint:
            raise Error("Invalid Unicode codepoint: ", char)
        return Self.char(codepoint.value())

    def is_same_type(self, other: Self) -> Bool:
        """Returns True if self and other are the same kind of key.

        Two function keys are the same kind whatever their numbers, and two
        character keys whatever their characters.

        Args:
            other: The other key code to compare with.

        Returns:
            True if both are the same kind of key, False otherwise.
        """
        match (self, other):
            case (.backspace(), .backspace()):
                return True
            case (.enter(), .enter()):
                return True
            case (.left(), .left()):
                return True
            case (.right(), .right()):
                return True
            case (.up(), .up()):
                return True
            case (.down(), .down()):
                return True
            case (.home(), .home()):
                return True
            case (.end(), .end()):
                return True
            case (.page_up(), .page_up()):
                return True
            case (.page_down(), .page_down()):
                return True
            case (.tab(), .tab()):
                return True
            case (.back_tab(), .back_tab()):
                return True
            case (.delete(), .delete()):
                return True
            case (.insert(), .insert()):
                return True
            case (.null(), .null()):
                return True
            case (.esc(), .esc()):
                return True
            case (.caps_lock(), .caps_lock()):
                return True
            case (.scroll_lock(), .scroll_lock()):
                return True
            case (.num_lock(), .num_lock()):
                return True
            case (.print_screen(), .print_screen()):
                return True
            case (.pause(), .pause()):
                return True
            case (.menu(), .menu()):
                return True
            case (.keypad_begin(), .keypad_begin()):
                return True
            case (.function(_), .function(_)):
                return True
            case (.char(_), .char(_)):
                return True
            case (.media(_), .media(_)):
                return True
            case (.modifier(_), .modifier(_)):
                return True
            case _:
                return False

    def __eq__(self, other: Self) -> Bool:
        """Returns True if self and other are the same key.

        Args:
            other: The other key code to compare with.

        Returns:
            True if both are the same key, False otherwise.
        """
        match (self, other):
            case (.function(left), .function(right)):
                return left == right
            case (.char(left), .char(right)):
                return left == right
            case (.media(left), .media(right)):
                return left == right
            case (.modifier(left), .modifier(right)):
                return left == right
            case _:
                # Every remaining case carries no payload, so being the same
                # kind of key is the whole of being the same key.
                return self.is_same_type(other)

    def write_to(self, mut writer: Some[Writer]) -> None:
        """Writes the key to the writer.

        On macOS, Backspace is "Delete", Delete is "Fwd Del", and Enter is "Return".

        Args:
            writer: The writer to write the key code to.
        """
        match self:
            case .backspace():
                writer.write("Backspace")
            case .enter():
                writer.write("Enter")
            case .left():
                writer.write("Left")
            case .right():
                writer.write("Right")
            case .up():
                writer.write("Up")
            case .down():
                writer.write("Down")
            case .home():
                writer.write("Home")
            case .end():
                writer.write("End")
            case .page_up():
                writer.write("PageUp")
            case .page_down():
                writer.write("PageDown")
            case .tab():
                writer.write("Tab")
            case .back_tab():
                writer.write("BackTab")
            case .delete():
                writer.write("Delete")
            case .insert():
                writer.write("Insert")
            case .null():
                writer.write("Null")
            case .esc():
                writer.write("Esc")
            case .caps_lock():
                writer.write("CapsLock")
            case .scroll_lock():
                writer.write("ScrollLock")
            case .num_lock():
                writer.write("NumLock")
            case .print_screen():
                writer.write("PrintScreen")
            case .pause():
                writer.write("Pause")
            case .menu():
                writer.write("Menu")
            case .keypad_begin():
                writer.write("KeypadBegin")
            case .function(number):
                writer.write("F", number)
            case .char(character):
                writer.write(character)
            case .media(key):
                writer.write(key)
            case .modifier(key):
                writer.write(key)

    def write_repr_to(self, mut writer: Some[Writer]) -> None:
        """Writes a representation of the key to the writer.

        Args:
            writer: The writer to write the KeyCode representation to.
        """
        match self:
            case .function(number):
                writer.write("FunctionKey(", number, ")")
            case .char(character):
                writer.write("Char(", character, ")")
            case .media(key):
                key.write_repr_to(writer)
            case .modifier(key):
                key.write_repr_to(writer)
            case _:
                self.write_to(writer)


@fieldwise_init
struct MouseButton(Equatable, TrivialRegisterPassable, Writable):
    """Represents a mouse button."""

    var value: UInt8
    """The specific mouse button code."""

    comptime Left = MouseButton(0)
    """Left mouse button."""
    comptime Right = MouseButton(1)
    """Right mouse button."""
    comptime Middle = MouseButton(2)
    """Middle mouse button."""

    def write_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the mouse button to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        if self == Self.Left:
            writer.write("Left")
        elif self == Self.Right:
            writer.write("Right")
        else:
            writer.write("Middle")


# ==========================================================================
# Mouse Event Kind
# ==========================================================================


union MouseEventKind(Equatable, ImplicitlyCopyable, Writable):
    """Represents the kind of mouse event that occurred (press, release, drag, move, or scroll)."""

    case press(MouseButton)
    """Pressed mouse button, carrying the button that was pressed."""
    case release(MouseButton)
    """Released mouse button, carrying the button that was released."""
    case drag(MouseButton)
    """Moved the mouse cursor while pressing the carried button."""
    case moved()
    """Moved the mouse cursor while not pressing a mouse button."""
    case scroll_down()
    """Scrolled mouse wheel downwards (towards the user)."""
    case scroll_up()
    """Scrolled mouse wheel upwards (away from the user)."""
    case scroll_left()
    """Scrolled mouse wheel left (mostly on a laptop touchpad)."""
    case scroll_right()
    """Scrolled mouse wheel right (mostly on a laptop touchpad)."""

    def __eq__(self, other: Self) -> Bool:
        """Returns True if self and other are the same mouse event.

        Args:
            other: The other mouse event kind to compare with.

        Returns:
            True if both are the same mouse event, False otherwise.
        """
        match (self, other):
            case (.press(left), .press(right)):
                return left == right
            case (.release(left), .release(right)):
                return left == right
            case (.drag(left), .drag(right)):
                return left == right
            case (.moved(), .moved()):
                return True
            case (.scroll_down(), .scroll_down()):
                return True
            case (.scroll_up(), .scroll_up()):
                return True
            case (.scroll_left(), .scroll_left()):
                return True
            case (.scroll_right(), .scroll_right()):
                return True
            case _:
                return False

    def write_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the event to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        match self:
            case .press(button):
                writer.write("Press(", button, ")")
            case .release(button):
                writer.write("Release(", button, ")")
            case .drag(button):
                writer.write("Drag(", button, ")")
            case .moved():
                writer.write("Moved")
            case .scroll_down():
                writer.write("ScrollDown")
            case .scroll_up():
                writer.write("ScrollUp")
            case .scroll_left():
                writer.write("ScrollLeft")
            case .scroll_right():
                writer.write("ScrollRight")


@fieldwise_init
struct MouseEvent(Equatable, ImplicitlyCopyable, Writable):
    """Represents a mouse event.

    ## Platform-specific Notes

    ### Mouse Buttons
    Some platforms/terminals do not report mouse button for the
    MouseRelease and MouseDrag events. MouseButton.Left is returned if we don't know
    which button was used.

    ### Key Modifiers
    Some platforms/terminals do not report all key modifier combinations for all
    mouse event types. For example - macOS reports Ctrl + left mouse button click
    as a right mouse button click.
    """

    var kind: MouseEventKind
    """The kind of mouse event that was caused."""
    var column: UInt16
    """The column that the event occurred on."""
    var row: UInt16
    """The row that the event occurred on."""
    var modifiers: KeyModifiers
    """The key modifiers active when the event occurred."""


# ============================================================================
# Key Event
# ============================================================================


@fieldwise_init
struct KeyEvent(Equatable, ImplicitlyCopyable, Writable):
    """Represents a key event."""

    var code: KeyCode
    """The key itself."""
    var modifiers: KeyModifiers
    """Additional key modifiers."""
    var kind: KeyEventKind
    """Kind of event (Press, Repeat, Release).

    Only set if:
    - Unix: KeyboardEnhancementFlags.REPORT_EVENT_TYPES has been enabled.
    """
    var state: KeyEventState
    """Keyboard state.

    Only set if KeyboardEnhancementFlags.DISAMBIGUATE_ESCAPE_CODES has been enabled.
    """

    def __init__(
        out self, code: KeyCode, modifiers: KeyModifiers = KeyModifiers.NONE, kind: KeyEventKind = KeyEventKind.Press
    ):
        """Create a new KeyEvent with specified kind and empty state.

        Args:
            code: The key code of the event.
            modifiers: The key modifiers active during the event.
            kind: The kind of key event (Press, Repeat, Release). Defaults to Press.
        """
        self.code = code
        self.modifiers = modifiers
        self.kind = kind
        self.state = KeyEventState.NONE

    def is_press(self) -> Bool:
        """Returns whether the key event is a press event.

        Returns:
            True if the key event kind is Press, False otherwise.
        """
        return self.kind == KeyEventKind.Press

    def is_release(self) -> Bool:
        """Returns whether the key event is a release event.

        Returns:
            True if the key event kind is Release, False otherwise.
        """
        return self.kind == KeyEventKind.Release

    def is_repeat(self) -> Bool:
        """Returns whether the key event is a repeat event.

        Returns:
            True if the key event kind is Repeat, False otherwise.
        """
        return self.kind == KeyEventKind.Repeat

    def _normalize_case(self) -> KeyEvent:
        """Normalize case so that SHIFT modifier is present if an uppercase char is present."""
        var result = KeyEvent(self.code, self.modifiers, self.kind, self.state)
        var character: Codepoint
        match self.code:
            case .char(value):
                character = value
            case _:
                return result^

        # Check if uppercase ASCII letter (A-Z: 65-90)
        if character.is_ascii_upper():
            result.modifiers.insert(KeyModifiers.SHIFT)
        elif result.modifiers.contains(KeyModifiers.SHIFT):
            # Convert to uppercase if shift is pressed (a-z: 97-122)
            var char_ord = character.to_u32()
            if char_ord >= 97 and char_ord <= 122:
                # Already known to be ASCII, so the byte constructor applies
                # and no codepoint validation -- which would raise -- is needed.
                result.code = KeyCode.from_byte(UInt8(char_ord - 32))  # a->A is -32
        return result^

    def __eq__(self, other: Self) -> Bool:
        """Checks equality with another instance, normalizing case-related modifiers first.

        Must not raise: `Equatable` is not satisfied by a raising `__eq__`,
        which would leave `==` silently resolving to structural equality and
        this normalisation unreachable.

        Args:
            other: The other key event to compare with.

        Returns:
            True if both key events represent the same code, modifiers, kind, and state, False otherwise.
        """
        var lhs = self._normalize_case()
        var rhs = other._normalize_case()
        return (
            lhs.code == rhs.code and lhs.modifiers == rhs.modifiers and lhs.kind == rhs.kind and lhs.state == rhs.state
        )

    def write_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the key event to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        # TODO: Find a better way than allocating another string.
        match self.code:
            case .char(_):
                if self.modifiers.contains(KeyModifiers.SHIFT):
                    var temp = String(self.code)
                    writer.write(temp.upper())
                    return
            case _:
                pass

        self.code.write_to(writer)
        if self.modifiers != KeyModifiers.NONE:
            writer.write(" + ", self.modifiers)
        if self.kind != KeyEventKind.Press:
            writer.write(" (", self.kind, ")")
        if self.state != KeyEventState.NONE:
            writer.write(" [", self.state, "]")


# ============================================================================
# Resize
# ============================================================================


@fieldwise_init
struct Resize(Equatable, TrivialRegisterPassable, Writable):
    """A resize event with new dimensions after resize (columns, rows).

    Note that resize events can occur in batches.
    """

    var columns: UInt16
    """Number of columns after the resize event."""
    var rows: UInt16
    """Number of rows after the resize event."""


# ==========================================================================
# Event
# ==========================================================================


union Event(Equatable, ImplicitlyCopyable, Writable):
    """Represents an event."""

    case focus_gained()
    """The terminal gained focus."""
    case focus_lost()
    """The terminal lost focus."""
    case key(KeyEvent)
    """A single key event with additional pressed modifiers."""
    case mouse(MouseEvent)
    """A single mouse event with additional pressed modifiers."""
    case paste(String)
    """A string that was pasted, only emitted if bracketed paste is enabled."""
    case resize(Resize)
    """A resize event with the new dimensions. These can occur in batches."""
    case suspend()
    """The application is about to be suspended, by Ctrl+Z or `SIGTSTP`.

    The terminal has already been restored by the time this arrives, so the
    shell the user is dropped back into behaves normally. An application that
    enabled features beyond raw mode should note that they are now off.
    """
    case resume()
    """The application has been resumed after a suspend.

    Raw mode has been restored, but nothing else has: an application should
    re-enable whatever it had turned on and repaint, since the screen belongs
    to whatever ran in the meantime.
    """

    def __eq__(self, other: Self) -> Bool:
        """Returns True if self and other are the same event.

        Args:
            other: The other event to compare with.

        Returns:
            True if both are the same event, False otherwise.
        """
        match (self, other):
            case (.focus_gained(), .focus_gained()):
                return True
            case (.focus_lost(), .focus_lost()):
                return True
            case (.key(left), .key(right)):
                return left == right
            case (.mouse(left), .mouse(right)):
                return left == right
            case (.paste(left), .paste(right)):
                return left == right
            case (.resize(left), .resize(right)):
                return left == right
            case (.suspend(), .suspend()):
                return True
            case (.resume(), .resume()):
                return True
            case _:
                return False

    def write_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the event to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        match self:
            case .focus_gained():
                writer.write("FocusGained")
            case .focus_lost():
                writer.write("FocusLost")
            case .key(event):
                writer.write(event)
            case .mouse(event):
                writer.write(event)
            case .paste(content):
                writer.write(content)
            case .resize(size):
                writer.write(size)
            case .suspend():
                writer.write("Suspend")
            case .resume():
                writer.write("Resume")

    def write_repr_to(self, mut writer: Some[Writer]):
        """Writes a representation of the event to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        match self:
            case .key(event):
                writer.write("KeyEvent(", event, ")")
            case .mouse(event):
                event.write_repr_to(writer)
            case .paste(content):
                writer.write("Paste(", repr(content), ")")
            case .resize(size):
                size.write_repr_to(writer)
            case _:
                self.write_to(writer)

    def is_key_press(self) -> Bool:
        """Returns True if this is a key press event.

        Returns False for key release and repeat events (as well as for non-key events).

        Returns:
            True if this is a key press event, False otherwise.
        """
        match self:
            case .key(event):
                return event.kind == KeyEventKind.Press
            case _:
                return False

    def is_key_release(self) -> Bool:
        """Returns True if this is a key release event.

        Returns:
            True if this is a key release event, False otherwise.
        """
        match self:
            case .key(event):
                return event.kind == KeyEventKind.Release
            case _:
                return False

    def is_key_repeat(self) -> Bool:
        """Returns True if this is a key repeat event.

        Returns:
            True if this is a key repeat event, False otherwise.
        """
        match self:
            case .key(event):
                return event.kind == KeyEventKind.Repeat
            case _:
                return False

    def as_key_event(self) -> Optional[KeyEvent]:
        """Returns the key event if this is a key event, otherwise None.

        Returns:
            The KeyEvent if this is a key event, otherwise None.
        """
        match self:
            case .key(event):
                return event
            case _:
                return None

    def as_key_press_event(self) -> Optional[KeyEvent]:
        """Returns the KeyEvent if this is a key press event, otherwise None.

        Returns:
            The KeyEvent if this is a key press event, otherwise None.
        """
        if self.is_key_press():
            return self.as_key_event()
        return None

    def as_key_release_event(self) -> Optional[KeyEvent]:
        """Returns the KeyEvent if this is a key release event, otherwise None.

        Returns:
            The KeyEvent if this is a key release event, otherwise None.
        """
        if self.is_key_release():
            return self.as_key_event()
        return None

    def as_key_repeat_event(self) -> Optional[KeyEvent]:
        """Returns the KeyEvent if this is a key repeat event, otherwise None.

        Returns:
            The KeyEvent if this is a key repeat event, otherwise None.
        """
        if self.is_key_repeat():
            return self.as_key_event()
        return None

    def as_mouse_event(self) -> Optional[MouseEvent]:
        """Returns the mouse event if this is a mouse event, otherwise None.

        Returns:
            The MouseEvent if this is a mouse event, otherwise None.
        """
        match self:
            case .mouse(event):
                return event
            case _:
                return None

    def as_paste_event(self) -> Optional[String]:
        """Returns the pasted string if this is a paste event, otherwise None.

        Returns:
            The pasted string if this is a paste event, otherwise None.
        """
        match self:
            case .paste(content):
                return content.copy()
            case _:
                return None

    def as_resize_event(self) -> Optional[Tuple[UInt16, UInt16]]:
        """Returns the size as a tuple (columns, rows) if this is a resize event.

        Returns:
            A tuple of (columns, rows) if this is a resize event, otherwise None.
        """
        match self:
            case .resize(size):
                return (size.columns, size.rows)
            case _:
                return None

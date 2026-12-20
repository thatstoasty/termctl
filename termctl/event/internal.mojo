"""Internal event types used by the parser, not exposed in the public API."""
from termctl.event.event import Event, KeyboardEnhancementFlags


# ============================================================================
# Internal Event Types
# ============================================================================


@fieldwise_init
struct CursorPosition(Equatable, ImplicitlyCopyable, TrivialRegisterPassable, Writable):
    """A cursor position response (column, row)."""

    var column: UInt16
    """The cursor column position (0-based)."""
    var row: UInt16
    """The cursor row position (0-based)."""


# ============================================================================
# Internal Event
# ============================================================================


union InternalEvent(ImplicitlyCopyable, Writable):
    """An internal event.

    Encapsulates publicly available Event with additional internal
    events that shouldn't be publicly available to the crate users.
    """

    case event(Event)
    """A regular event."""
    case cursor_position(CursorPosition)
    """A response to a cursor position query."""
    case keyboard_enhancement_flags(KeyboardEnhancementFlags)
    """A response to a keyboard enhancement flags query."""
    case primary_device_attributes()
    """A response to a primary device attributes query.

    The attributes and architectural class of the terminal are not exposed in
    the public API, so the response carries nothing.
    """

    def is_event(self) -> Bool:
        """Check if this is a regular Event.

        Returns:
            True if the wrapped value is an `Event`, False otherwise.
        """
        match self:
            case .event(_):
                return True
            case _:
                return False

    def is_cursor_position(self) -> Bool:
        """Check if this is a CursorPosition response.

        Returns:
            True if the wrapped value is a `CursorPosition`, False otherwise.
        """
        match self:
            case .cursor_position(_):
                return True
            case _:
                return False

    def is_keyboard_enhancement_flags(self) -> Bool:
        """Check if this is a keyboard enhancement flags response.

        Returns:
            True if the wrapped value is a `KeyboardEnhancementFlags`, False otherwise.
        """
        match self:
            case .keyboard_enhancement_flags(_):
                return True
            case _:
                return False

    def is_primary_device_attributes(self) -> Bool:
        """Check if this is a primary device attributes response.

        Returns:
            True if this is a primary device attributes response, False otherwise.
        """
        match self:
            case .primary_device_attributes():
                return True
            case _:
                return False

    def as_event(self) -> Optional[Event]:
        """Get the Event, if this is one.

        Returns:
            The wrapped `Event`, or None if this is another kind of response.
        """
        match self:
            case .event(value):
                return value
            case _:
                return None

    def as_cursor_position(self) -> Optional[CursorPosition]:
        """Get the CursorPosition, if this is one.

        Returns:
            The wrapped `CursorPosition`, or None if this is another kind of event.
        """
        match self:
            case .cursor_position(value):
                return value
            case _:
                return None

    def as_keyboard_enhancement_flags(self) -> Optional[KeyboardEnhancementFlags]:
        """Get the keyboard enhancement flags, if this is a response to that query.

        Returns:
            The wrapped `KeyboardEnhancementFlags`, or None if this is another kind of event.
        """
        match self:
            case .keyboard_enhancement_flags(value):
                return value
            case _:
                return None

    def write_to(self, mut writer: Some[Writer]):
        """Writes a string representation of the internal event to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        match self:
            case .event(value):
                writer.write(t"InternalEvent(Event({value}))")
            case .cursor_position(value):
                writer.write(t"InternalEvent(CursorPosition({value}))")
            case .keyboard_enhancement_flags(value):
                writer.write(t"InternalEvent(KeyboardEnhancementFlags({value}))")
            case .primary_device_attributes():
                writer.write("InternalEvent(PrimaryDeviceAttributes)")

    def write_repr_to(self, mut writer: Some[Writer]):
        """Writes a representation of the internal event to the given writer.

        Args:
            writer: The writer to write the string representation to.
        """
        match self:
            case .event(value):
                writer.write(t"InternalEvent(value=Event({value}))")
            case .cursor_position(value):
                writer.write(t"InternalEvent(value=CursorPosition({value}))")
            case .keyboard_enhancement_flags(value):
                writer.write(t"InternalEvent(value=KeyboardEnhancementFlags({value}))")
            case .primary_device_attributes():
                writer.write("InternalEvent(value=PrimaryDeviceAttributes)")

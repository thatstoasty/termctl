"""Selector-parameterized terminal event readers."""

from std.collections import Deque

from termctl.event.event import Event
from termctl.event.event import KeyEvent
from termctl.event.internal import InternalEvent
from termctl.multiplex.selector import Selector

from termctl.event.unix_event_source import UnixInternalEventSource


@fieldwise_init
struct InternalEventReader[T: Selector](Movable):
    """Reads internal events from a selector-parameterized Unix event source.

    Parameters:
        T: The selector implementation used for readiness polling.
    """

    var events: Deque[InternalEvent]
    """Queued internal events ready to be returned."""
    var source: UnixInternalEventSource[Self.T]
    """Event source used to read terminal events."""

    def poll(mut self, timeout: Optional[Int]) raises -> Bool:
        """Poll for events from the event source.

        Args:
            timeout: Optional timeout for the poll operation in microseconds.

        Returns:
            True if an event was received, False if the operation timed out.

        Raises:
            Error: Propagated from the underlying event source.
        """
        while True:
            var maybe_event = self.source.try_read(timeout)
            if not maybe_event:
                return False

            self.events.append(maybe_event.take())
            return True

    def try_read(mut self) raises -> Optional[InternalEvent]:
        """Try to read a single queued internal event.

        Returns:
            An event if one is queued, otherwise None.

        Raises:
            Error: Propagated from queue operations when relevant.
        """
        if len(self.events) > 0:
            var event = self.events.popleft()
            return Optional[InternalEvent](event^)
        return None

    def read(mut self) raises -> InternalEvent:
        """Block until a single internal event is available.

        Returns:
            The next internal event.

        Raises:
            Error: Propagated from the underlying event source.
        """
        while True:
            var event = self.try_read()
            if event:
                return event.take()

            _ = self.poll(None)


@fieldwise_init
struct EventReader[T: Selector](Movable):
    """Public event reader parameterized over the selector backend.

    Parameters:
        T: The selector implementation used for readiness polling.
    """

    var reader: InternalEventReader[Self.T]
    """Internal event reader."""

    def __init__(out self, var source: UnixInternalEventSource[Self.T]) raises:
        """Initialize the reader with an explicit event source.

        Args:
            source: The selector-parameterized event source to read from.

        Returns:
            None. Initializes `self` in place.

        Raises:
            Error: Propagated from constructing the internal reader.
        """
        self.reader = InternalEventReader[Self.T](events=Deque[InternalEvent](), source=source^)

    def __init__(out self, var selector: Self.T) raises:
        """Initialize the reader with an explicit selector backend.

        Args:
            selector: The selector backend to use for terminal polling.

        Returns:
            None. Initializes `self` in place.

        Raises:
            Error: If constructing the underlying event source fails.
        """
        var source = UnixInternalEventSource[Self.T](selector^)
        self = Self(source^)

    def poll(mut self, timeout: Optional[Int]) raises -> Bool:
        """Wait for input to become available, giving up after `timeout`.

        The wait happens inside the selector, so this neither spins nor holds a
        thread: it returns the moment the terminal has something to say, or
        when the timeout runs out, whichever comes first. That is what lets a
        single-threaded loop pace itself -- pass the time remaining until the
        next frame and the wait doubles as the frame's idle period.

        Args:
            timeout: How long to wait, in microseconds. `None` blocks
                indefinitely; zero returns immediately.

        Returns:
            True if something was read, False if the timeout expired first. A
            True result does not guarantee `try_read` will yield an event --
            what arrived may have been an internal query response.

        Raises:
            Error: Propagated from the underlying event source.
        """
        return self.reader.poll(timeout)

    def try_read(mut self) raises -> Optional[Event]:
        """Take the next public event, if one is already queued.

        This never waits. Responses to terminal queries are not public events,
        so they are consumed and skipped here, which is why this can return
        `None` even immediately after `poll` returned True.

        Returns:
            The next public event, or `None` if none is queued.

        Raises:
            Error: Propagated from queue operations when relevant.
        """
        while True:
            var internal_event = self.reader.try_read()
            if not internal_event:
                return None

            ref value = internal_event.value()
            if not value.is_event():
                continue

            ref event = value.as_event()
            if event.isa[KeyEvent]():
                return Optional[Event](Event(event[KeyEvent]))
            return Optional[Event](event.copy())

    def read(mut self) raises -> Event:
        """Block until a public event is available.

        Returns:
            The next public event.

        Raises:
            Error: Propagated from the underlying event source.
        """
        while True:
            var event = self.try_read()
            if event:
                return event.take()

            _ = self.poll(None)

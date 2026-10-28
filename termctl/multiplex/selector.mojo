"""Defines the `Selector` trait shared by platform-specific I/O multiplexers."""
from std.io import RawFileDescriptor
from termctl.multiplex.event import Event


trait Selector(Deinitable, Movable):
    """Selector abstract base class.

    A selector supports registering file objects to be monitored for specific
    I/O events.

    A file object is a file descriptor or any object with a `fileno()` method.
    An arbitrary object can be attached to the file object, which can be used
    for example to store context information, a callback, etc.

    A selector can use various implementations (select(), poll(), epoll()...)
    depending on the platform. `DefaultSelector` picks the native one for the
    target at compile time.
    """

    def __init__(out self) raises:
        """Create a selector, ready for file descriptors to be registered.

        Required so that `DefaultSelector` can be constructed. It picks a
        backend with a compile-time conditional, and a type chosen that way
        only offers what this trait promises. A backend whose constructor
        cannot fail may declare it without `raises`.

        Raises:
            Error: If the backend cannot create its kernel resources.
        """
        ...

    def register(mut self, file_descriptor: RawFileDescriptor, events_to_monitor: Event) raises -> None:
        """Register a file object.

        Args:
            file_descriptor: File object or file descriptor.
            events_to_monitor: Events to monitor.

        Raises:
            Error: If the selector backend cannot register the file descriptor.
        """
        ...

    def unregister(mut self, file_descriptor: RawFileDescriptor, events_to_stop: Event) raises -> None:
        """Unregister a file object.

        Args:
            file_descriptor: File object or file descriptor.
            events_to_stop: Events to stop monitoring.

        Raises:
            Error: If the selector backend cannot update the registration.

        Note:
            If `file_descriptor` is registered but has since been closed this does nothing.
        """
        ...

    # def modify(self, file_descriptor: Int32, events: Int):
    #     """Change a registered file object monitored events or attached data.

    #     Args:
    #         file_descriptor: A file descriptor registered with the selector.
    #         events: events to monitor (bitwise mask of EVENT_READ|EVENT_WRITE).
    #         data: attached data

    #     Returns:
    #         SelectorKey instance

    #     Raises:
    #         Anything that unregister() or register() raises
    #     """
    #     ...

    def select(mut self, timeout: Optional[Int]) raises -> Dict[Int, Event]:
        """Perform the actual selection, until some monitored file objects are
        ready or a timeout expires.

        There is deliberately no default. A caller must say whether it intends
        to block or to poll, because the two differ by an idle CPU core.

        Args:
            timeout: If `None`, block until a monitored file object becomes
                ready. If timeout > 0, this specifies the maximum wait time, in
                microseconds. If timeout <= 0, the call won't block, and will
                report the currently ready file objects.

        Returns:
            List of (key, events) for ready file objects
            `events` is a bitwise mask of `EVENT_READ`|`EVENT_WRITE`.
            Empty if the timeout elapsed before anything became ready.

        Raises:
            Error: If the selector backend fails while waiting for readiness.
        """
        ...

    def close(mut self) raises:
        """Close the selector.

        This must be called to make sure that any underlying resource is freed.

        Raises:
            Error: If the selector backend fails while releasing resources.
        """
        ...

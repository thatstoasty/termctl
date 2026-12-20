"""Sends desktop notifications via terminal OSC escape sequences."""
from termctl.terminal.sgr import OSC, ST


def notify(title: StringSpan, body: StringSpan) -> None:
    """Sends a notification to the terminal.

    Args:
        title: The title of the notification.
        body: The body of the notification.
    """
    print(OSC, "777;notify;", title, ";", body, ST, sep="", end="")

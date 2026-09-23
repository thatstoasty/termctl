"""I/O multiplexing selectors for monitoring file descriptors for readiness."""
from std.sys import CompilationTarget

from termctl.multiplex.selector import Selector
from termctl.multiplex.select import SelectSelector
from termctl.multiplex.kqueue import KQueueSelector
from termctl.multiplex.epoll import EpollSelector

comptime DefaultSelector = KQueueSelector if CompilationTarget.is_macos() else EpollSelector
"""The native selector for the target: `kqueue` on macOS, `epoll` on Linux.

Chosen at compile time, so code written against it builds on both without
naming either backend. Constructed as `DefaultSelector()`, which `Selector`
requires every backend to support.
"""

"""I/O multiplexing selectors for monitoring file descriptors for readiness."""
from termctl.multiplex.selector import Selector
from termctl.multiplex.select import SelectSelector
from termctl.multiplex.kqueue import KQueueSelector
from termctl.multiplex.epoll import EpollSelector

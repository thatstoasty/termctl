from termctl.terminal import TTY


def main() raises -> None:
    # `TTY` also works as a context manager. `__enter__` yields a pointer, so
    # members are reached through `tty[]`, and `restore()` runs on block exit.
    with TTY() as tty:
        tty[].write("Hello,", " world!\n")

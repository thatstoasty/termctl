"""Terminal IO toolkit: terminal control, input events, and I/O multiplexing.

The package is split into three subpackages:

- `termctl.terminal` - control sequences and the `TTY` guard for cursor, mouse,
  screen, paste, and terminal mode management.
- `termctl.event` - reading and parsing terminal input into key, mouse, focus,
  and paste events.
- `termctl.multiplex` - `Selector` backends used to wait for a terminal file
  descriptor to become ready.
"""

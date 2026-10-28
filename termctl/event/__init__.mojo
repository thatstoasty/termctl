"""Event handling for terminal input: keyboard, mouse, and resize events."""
from termctl.event.read import EventReader
from termctl.event.event import Event, KeyCode, KeyEvent, MouseEvent, MouseEventKind
from termctl.terminal.focus import FocusChange
from termctl.terminal.mouse import MouseCapture
from termctl.terminal.paste import BracketedPaste
from termctl.terminal.query import get_background_color, get_cursor_color, get_terminal_size, query, query_osc
from termctl.terminal.screen import AlternateScreen

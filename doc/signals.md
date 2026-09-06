# Signals

A terminal application has to react to things that are not input: the window
changed size, the process is being killed, the user pressed Ctrl+Z. These
arrive as signals, and a signal handler may only touch async-signal-safe state
-- which rules out queues, allocation, and locks.

This document records how `termctl` handles that, the constraints Mojo imposes,
and what is planned.

## Constraints

Four things shape every design here. Each was established by experiment, not
assumption.

**A handler must be `abi("C")`.** Without the effect, a Mojo function passed to
`signal(2)` is treated as a compile-time generator and fails at LLVM lowering
with `cannot lower unknown attribute to LLVM: #kgen.gen<*?>`.

**There are no mutable globals.** `var` at module scope is rejected outright, so
anything a handler needs must live in a named process-global slot obtained
through `_get_global`. Populate the slot *before* installing the handler, so a
signal can never observe it mid-initialisation.

**A symbol may only be declared one way per compilation unit.** Two
`external_call`s naming the same C function with different signatures fail to
lower. In practice this means matching whatever declaration already exists --
`drain` matches the `read` signature `unix_event_source` declares, and the
handler's `write` matches the standard library's. It is also why nothing here
restores `SIG_DFL`: naming it would declare `signal` a second way.

**`signal(2)` sets `SA_RESTART` on macOS.** An installed handler does not
reliably interrupt a blocking `kevent` or `select`. A wait may still return
early and empty, because the signal interrupts the call before the handler's
side effects are visible; a loop that retries finds the pipe readable on the
next pass.

## Resize: the self-pipe

`SIGWINCH` becomes a `Resize` event through `ResizeWatcher`. The handler writes
one byte to a pipe -- `write` being async-signal-safe -- and the event source
waits on the pipe's read end alongside the terminal. Several resizes collapse
into one, because what matters is that the size changed, not how often.

The size itself comes from `terminal_size`, an `ioctl` rather than a query, so
reading it costs no round trip and does not compete with the event reader for
input. `get_terminal_size` is built on the same call, and only falls back to
querying the terminal when no standard descriptor is one.

## Termination: restoring in the handler

`SIGHUP`, `SIGINT`, `SIGQUIT` and `SIGTERM` cannot use the pipe: the process is
on its way out and the loop may never poll again. `guard_against_termination`
arms a handler that does the work itself, which is possible because `write` and
`tcsetattr` are both async-signal-safe.

The cleanup sequences are fixed rather than tracked, because each is harmless
when the feature was never enabled -- leaving an alternate screen you are not
on does nothing. That removes any need to keep the guard in step with the
application.

It is a function rather than a guard object on purpose. The state is
process-global, and Mojo destroys a value at its last use, so a guard bound to
a variable nobody touches again would disarm itself before the program it was
protecting had started. That was not hypothetical: the first version did
exactly that, and looked like it worked because the signal still interrupted
`sleep`.

The process exits with `128 + signum` rather than dying by the signal, since
re-raising would require naming `SIG_DFL`.

## Planned

**Suspend and resume.** Ctrl+Z on a terminal application today leaves a mangled
terminal in the shell and a mangled application on `fg`. The protocol is:
restore the terminal, re-raise `SIGTSTP` with default disposition so the
process actually stops, and on `SIGCONT` re-enter raw mode, re-enable whatever
was on, and force a full repaint. That last part needs the application's
cooperation, so it is a self-pipe event -- `Suspend` and `Resume` joining the
event variant -- combined with handler-side restoration.

This needs `sigaction`, both to re-raise with the default disposition and to
clear `SA_RESTART`. That has now been prototyped on macOS and works; see
*Calling sigaction* below. `struct sigaction` differs on Linux (a 128-byte
mask, plus a restorer field), so the layout still needs checking there.

**A general signal API.** Once suspend works, the self-pipe generalises: a
`SignalWatcher` over a set of signals, the handler writing one byte per signal
number, `ResizeWatcher` collapsing into a special case. Deliberately last --
the general mechanism is the least valuable of the three, and nobody is asking
`termctl` for arbitrary signal delivery yet.

## Calling sigaction

Prototyped on macOS, where all of it works. Four things are easy to get wrong,
and three of them fail in ways that look like something else entirely.

**A handler type needs `thin`.** `def(c_int) abi("C") thin` is a plain pointer;
without `thin` the type is a trait, since a bare `def` type admits closures,
and a trait cannot be a struct field.

**Do not `unsafe_origin_cast` a pointer passed to C.** Casting to an untracked
origin severs the borrow, so the compiler may destroy the struct before
`sigaction` reads it. The result is a segfault on signal delivery that looks
exactly like a bad layout or a bad function pointer. Give the wrapper a generic
origin parameter and pass the pointer with its real origin instead.

**`Optional[handler]` is not a nullable function pointer.** Its `None` leaves
the slot holding whatever was there rather than zero, so installing it crashes.
Where null is meaningful -- `SIG_DFL` -- declare the field as a plain `UInt64`
and obtain a handler's address by bitcasting a one-off struct that holds it as
a typed `thin` field.

**Argument names are part of a function type.** `def(signum: Int32)` does not
coerce to `def(Int32)`.

With those, the three things suspend and resume need are all confirmed:
clearing `SA_RESTART` (a wait that would have run its full three seconds
returned in 355ms once a signal arrived), restoring a previously installed
handler, and setting `SIG_DFL`.

Note that `signal` and `sigaction` install different addresses for the same
function -- four bytes apart -- and both work. A handler installed through
`sigaction` round-trips exactly.

## Known limitations

- **One registration per process.** The resize pipe and the termination state
  are each a single global slot, so a second watcher replaces the first rather
  than joining it. A registry keyed by signal number would fix this, and is
  worth doing alongside the general API.
- **Previous handlers are not preserved.** Arming replaces whatever was
  handling these signals, and disarming leaves the handler installed but inert
  rather than putting the old one back. Both are now possible -- see *Calling
  sigaction* -- and simply have not been done, since nothing yet needs them.
- **Falling back to the ANSI query still reads standard input.**
  `get_terminal_size` asks the kernel first and only queries the terminal when
  no standard descriptor is one, but that fallback needs raw mode and exclusive
  access to the input stream. Reaching it while an event loop is running
  consumes whatever the user has typed -- and, since the keystroke does not
  match the expected reply, raises rather than merely losing it.

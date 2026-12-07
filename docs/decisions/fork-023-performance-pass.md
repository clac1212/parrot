# Fork ADR-023 :: A performance pass at rest

Last updated: `2026.11.30` · Status: **built**

> After the 198 % CPU bug (fork-008: a stream read in a loop), the user
> asked for a pass over what Parrot costs the rest of the time. Measured:
> Parrot at rest was already near zero, except while the mouse moved, when
> the notch's pointer watch woke it at every move in every app. That watch
> now runs only while a correction waits (2 min at most). A SIGTERM quits
> cleanly, so the media stream no longer outlives Parrot. An hourly log line
> gives the CPU used, so a loop like fork-008's shows within the hour.

## 1. Measured (2026-11-30)

CPU of the running app read each second with `proc_pid_rusage` for 60 s
during normal use. Each second was counted as "mouse moving" or "mouse
still" from `CGEventSource.secondsSinceLastEventType(.mouseMoved)`:

| | mouse moving | mouse still |
|---|---|---|
| before | 12.4 ms CPU/s (1.24 % of a core), 26 s | 0.53 ms/s (0.05 %), 34 s |
| after | 0.15 ms/s (0.015 %), 8 s | 0.07 ms/s (0.007 %), 52 s |

- **The mouse was the cost.** `NotchHover` (fork-019) installed a global
  `mouseMoved` monitor at launch, for good. Every move anywhere woke Parrot
  to test the pointer against the notch, and nothing was shown 99 % of the
  time. Now it subscribes to the pending corrections and installs the monitor
  only while one waits (`testTheNotchListensToTheMouseOnlyWhileACorrectionWaits`).
- At rest otherwise: 0–0.5 % in `top`, 47–58 MB. The polls (accessibility
  every 2 s until granted, hotkey watchdog every 5 s, the 0.5–1 s watches
  after a paste) are short-lived or cheap. Nothing to cut there.

## 2. The orphaned media stream

`scripts/dev-install.sh` quits Parrot with `pkill -TERM`, and launchd stops
it the same way. AppKit doesn't handle SIGTERM: Parrot died without
`willTerminate`, and its `perl … stream` (fork-008) was re-parented to
launchd. One was left after each install; it idled until media changed and
its next write failed (seen: one alive 26 min later, 0.4 s of CPU). Now
SIGTERM does what ^C does, `NSApp.terminate`, so the stream is stopped
(checked: `kill -TERM` on the app, no `mediaremote-adapter` process left).

A PID file to kill leftovers at launch was the first idea. Rejected: it
cleans up after the leak rather than stopping it.

## 3. The hourly line

`SelfCheck` logs `health: X % of a core over the last hour` from
`getrusage`. Above 5 % it is an error line. fork-008's loop ran for days,
noticed only as a hot Mac; it would have shown in the first hour. A log
line, not a notification: information, and the doctor and bug reports read
the log.

## 4. Considered, not done

- **Timing the accessibility reads** of the watches after a paste
  (`CorrectionWatch`, `PendingDictations`, `ClipboardPasteWatch`). Nothing
  points at them: the still-mouse figure is 0.05 % with them in it. The
  hourly line will say if that changes.
- **Dropping the nightly re-transcription** (fork-009, Cohere, 8–16 min a
  day on AC power, Background QoS). It isn't overkill. Since fork-019 the
  user's own fixes are learned live, so the night is what catches the errors
  they didn't fix. Of the 6 entries learned since 2026-11-18, 5 had only
  Cohere's re-listening as evidence; 47 of 153 candidates judged were
  Cohere-only. Kept. Running it only when the Mac is idle is a possible
  next step, not done. — Removed five days later, at the user's call:
  fork-025.

## 5. When to revisit

- A `health:` error line in the log: something spins; find it with
  `sample <pid>`.
- The notch gains another always-on watcher: measure it the same way
  (mouse moving vs still).

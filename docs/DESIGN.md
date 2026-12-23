# Design

How RemoteMirror works, why it is built this way, and what was learned on the way.
The original plans are in the git history (`docs/imac-*-plan.md`, up to `d824eac`).

## Overview

```
MacBook (host, 10.77.0.1)                          iMac (client, 10.77.0.2)
ScreenCaptureKit -> VideoToolbox HEVC  --5001-->   hardware decode -> full-screen window
cursor position and shape              --5001-->   cursor drawn locally
CGEvent injection                     <--5002--    event tap / view input capture
```

Video and input use separate TLS connections: video may drop frames, input must not lose events.
Outside `--allow-reconnect`, losing either one ends the session.

**Protocol** (`Shared/Protocol.swift`): `length u32 | type u8 | payload`, little-endian, capped at
8 MB for video and 64 KB for control. Oversized frames are rejected before buffering. Version 3;
a v3 MacBook still serves a v2 iMac, not the other way round. Other mismatches are refused with an
"update both Macs" message.

## Video

- Captured at the display's native pixels, `queueDepth` 3, full-range 4:2:0, sRGB / BT.709 tagged
  end to end. Capturing at point size and upscaling looked soft and low-contrast on the 5K panel.
- HEVC, 12 Mbps, 60 fps, or 30 fps above 4K. No B-frames, a keyframe at least every 60 frames.
  Measurements: `tuning.md`.
- If the link falls behind, frames are dropped and a keyframe is forced; they never queue up.
- The cursor is not in the video. The host sends its position (120 Hz) and shape (10 Hz); the iMac
  draws it and follows its own mouse at once.
- **Display choice:** Automatic shares the external display when there is one, otherwise the
  built-in. "Fit external display to iMac" sets it to 2560x1440 HiDPI (5120x2880, exactly the
  iMac's 5K) or the largest 16:9 HiDPI mode. Display changes switch capture without ending the session.

## Input

- Keys travel as hardware keycodes plus flags, so layouts don't matter; pointer positions are
  normalized to the video area.
- While the mirror is active, an event tap on the iMac swallows and forwards all key events,
  including Cmd-Tab and Cmd-Space.
- Held keys and buttons are released on every stop path.
- **Scrolling:** gesture and momentum phases are forwarded, and fractions of a pixel are carried
  over so slow scrolls aren't lost.
- **One-finger swipes:** real Magic Mouse scrolls come with undocumented companion events (CGEvent
  type 29). The iMac forwards them and the MacBook re-posts them before the scrolls, which gives
  native back/forward. A fallback in the iMac menu sends the shortcut instead (off by default).
- **Two-finger swipes:** caught on the iMac and sent as an action; the MacBook presses its own
  configured Mission Control shortcut.
- Password fields with secure input and the login window can't be controlled through `CGEvent`.

## Session

- Sharing is opt-in every time: nothing listens while Idle, and sharing never starts by itself.
- **Start:** check permissions and link, open the listeners, start capture.
- **Stop, also on failure:** input off and keys released, capture stopped, `bye` sent, connections
  and listeners closed.
- **Automatic stop:** sleep, screen lock, unplugged cable, the escape shortcut, or macOS's own Stop
  Sharing. Closing the lid counts as sleep unless the MacBook stays awake on an external display.
- **Heartbeat** every 0.5 s; 2 s of silence closes the connection. The app then waits for the iMac
  to reconnect; the command-line tools stop unless given `--allow-reconnect`.
- Both apps keep their Mac awake while sharing. Without this, the MacBook's 1-minute idle sleep
  ended sessions during any pause.
- The iMac app polls the MacBook quietly every second and returns to its waiting window after each
  session. Against an incompatible version it retries every 10 s.

## Security

- The host listens only on `10.77.0.1` and accepts only `10.77.0.2`, so nothing is exposed on Wi-Fi.
- TLS with a 32-byte pre-shared key, then a handshake with version and nonce before any video or
  input. The key is in `~/.imacdisplay/psk` (mode 600) on both Macs, never in the repo.
- Keep Internet Sharing off, or the cable gets bridged to the internet.
- Not covered: malware running as your user, or physical access to either Mac.

## Decisions

| Decision | Reason |
|---|---|
| Each Mac builds natively in development; packages are cross-built on the MacBook | checks the client against the iMac's own SDK; the target Macs need no tools |
| Swift Testing, not XCTest | the Command Line Tools ship only Swift Testing |
| Swift 5 language mode | avoids strict-concurrency friction with AVFoundation and VideoToolbox callbacks |
| Local self-signed identity ("RemoteMirror Dev") | macOS permissions survive rebuilds and updates |
| Key in a file, not the Keychain | unsigned development builds would prompt on every rebuild |
| No `requiredInterfaceType = .wiredEthernet` | it made the iMac fail with ENETDOWN; the fixed addresses already keep traffic on the cable |
| Client retries its first connection for up to 8 s | the first launch after a rebuild can get ENETDOWN while macOS re-checks Local Network |
| Latency measured by echoing a marker | the host only uses its own clock, so no clock sync is needed |
| Start with the lid open, then close it | keeps "nothing listens while Idle" |
| 5K at 30 fps on the dummy | chosen after a live comparison: 4K at 60 fps was not sharp enough |

## Lessons

- **Invisible window on the iMac:** a leftover `loginwindow` panel (level 996, screen centre)
  swallowed clicks and scrolls. The mirror window is therefore at screen-saver level (1000); the
  real lock screen still covers it.
- **Mouse deltas:** the screenshot selection handles read event deltas, not positions, so injected
  events must set them.
- **Localized shortcuts:** macOS moves Cmd-[ and Cmd-] per keyboard layout. The MacBook finds the
  actual key with an in-memory menu, without pressing anything.
- **Replaying events:** set field 55 (event type) first; setting it last wipes the other fields.
- **Closing connections:** `sayGoodbye` must hold the connection strongly. Held weakly, the bye never
  completed and Stop took 530 ms instead of 10 ms.
- **Second host:** a port already in use must be reported as an error, not shown as "Waiting for iMac".
- **Shell scripts:** `cmd | grep -q` can fail under `pipefail` because grep exits early.

**When testing**
- Never inject Esc on the MacBook: it reached the Terminal and interrupted the agent.
- End any screenshot session a test opens; its overlay swallows later input.
- Save and restore preferences with `defaults export` / `import`. `defaults write -dict` stores
  numbers as strings, which made `screencapture` crash on every screenshot.
- Keep the iMac awake (`caffeinate`); its screen saver swallows posted events.

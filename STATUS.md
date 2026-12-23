# Status

**Release v1.4** (2026-12-06). Milestones M1-M13 done.

## Open

- [ ] 30-minute lid-closed run in real use, including the switch back when the lid opens.
- [ ] Gigabit cable: the link negotiates 100 Mbps, probably because of the cable (needs all 8 wires,
      Cat5e/Cat6). Accepted for now; it would mainly cut the 5K keyframe spikes. Keep the bitrate
      well under 90 Mbps until then.
- [ ] macOS firewall: planned on for both Macs with rules for the two apps. Off on the MacBook
      (checked 2026-12-23) and on the iMac when last checked (2026-11-22).
- [ ] Pairing key: still a file (`~/.imacdisplay/psk`, mode 600); the Keychain move planned for the
      signed app was not done.
- [ ] Two-finger double tap -> Mission Control: the action works, but the gesture's event has not
      been identified yet.
- [ ] Two-finger desktop swipe: the MacBook presses the right shortcut, but an actual desktop
      switch was not observed in the tests (that MacBook had one desktop).

## Ideas, not planned

- MacBook audio on the iMac speakers (parked).
- Clipboard sync (dropped 2026-11-22, AirDrop instead; the message type stays reserved).
- Apple Development certificate instead of the local self-signed identity.

## Machines

| | MacBook (host) | iMac 2019 (client) |
|---|---|---|
| Arch | arm64 | x86_64 |
| macOS | 26.6.2 | 15.7.7 |
| Swift (Command Line Tools) | 6.3.3 | 6.2.4 |
| Link | Belkin USB-C LAN `en9`, 10.77.0.1/24 | built-in `en0`, 10.77.0.2/24 |
| Repo | `~/Projects/iMacDisplay` | `~/iMacDisplay` (git remote `imac`) |

Versions as of 2026-11-22. SSH from the MacBook: `andrea@10.77.0.2`, key only.

`caffeinate -dims` was left running on both Macs for unattended tests; its PID is in
`~/.imacdisplay/caffeinate.pid` on each.

## Releases

| Version | Date | Changes |
|---|---|---|
| v1.4 | 2026-12-06 | Download & Install on both Macs; the MacBook passes update notices to the iMac (protocol 3) |
| v1.3.1 | 2026-12-06 | macOS's own Stop Sharing ends the session; version in the menu |
| v1.3 | 2026-12-06 | "Releases on GitHub…" menu item; update check with GitHub sign-in (removed in v1.4) |
| v1.2 | 2026-11-24 | Magic Mouse gestures; update check; version mismatch reported (protocol 2) |
| v1.1 | 2026-11-23 | lid closed with an HDMI dummy at 5K; keep-awake; logs; screenshot drags; app icon |
| v1.0.1 | 2026-11-22 | installer detects the Ethernet adapter |
| v1.0 | 2026-11-22 | menu bar app, waiting app, installers |

## Test results

Latest recorded result per milestone. The last full regression on record (M3-M13 and the feedback
tests) passed for v1.2. For v1.4, the update notice was tested against a 1.4 and a 1.3.1 client.

| | Test | Result |
|---|---|---|
| M1 | protocol, both architectures | 10 vectors encoded on one Mac verify on the other; tampered input rejected |
| M2 | capture and hardware encode | 28.9 fps; H.264 and HEVC pass |
| M3 | transport and display | client frame vs host screenshot 0.960 with the M9 defaults; wrong key, wrong address and plain TCP rejected |
| M4, M9 | latency | median 32.7 / p95 45.1 ms with the defaults, see `docs/tuning.md` |
| M5 | keyboard | 60 key events, text matches exactly; dead man's switch works |
| M6 | mouse and scroll | 7 of 7 clicks on target, error 0.00 pt |
| M7 | shortcuts, pause, escape | all 13 checks pass |
| M8 | reconnect | client back 1.4 s after the host dropped, keyframe first |
| M10 | MacBook app | 20 start/stop cycles, Stop max 23 ms, nothing left behind; unplugged cable detected in 0.9 s |
| M11 | iMac waiting app | full screen 1.6 s after the host starts; back to idle when it ends |
| M12 | install / uninstall | real run on both Macs; full uninstall and reinstall on the iMac |
| M13 | display switching | continues at 57 fps after a switch; live switch to the real dummy 1.26 s; lid closed, session continued |
| `fb-*` | keep-awake, screenshot selection, swipes | pass; the swipe and screenshot control runs fail as intended |

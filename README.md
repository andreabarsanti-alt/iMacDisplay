# iMacDisplay (RemoteMirror)

Use a 2019 Intel iMac as display, keyboard and mouse for a MacBook Pro over a direct Ethernet
cable. Two native Swift apps, both called RemoteMirror: a menu bar app on the MacBook that shares
its screen, and a waiting app on the iMac that goes full screen when sharing starts.

- Median latency about 33 ms at 60 fps from the built-in display (HEVC, 100 Mbps link)
- Native 5K on the iMac with the MacBook's lid closed, using an HDMI dummy plug
- Keyboard, mouse, system shortcuts (Cmd-Tab, Cmd-Space) and Magic Mouse swipes
- Encrypted, only over the cable; nothing listens unless you are sharing

| Document | Contents |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | install, update, lid closed, second MacBook, uninstall |
| [docs/DESIGN.md](docs/DESIGN.md) | how it works, security, decisions and their reasons, lessons learned |
| [docs/tuning.md](docs/tuning.md) | latency and quality measurements |
| [STATUS.md](STATUS.md) | current state, open items, ideas, test results |

## Use

MacBook menu bar icon -> **Start Sharing**.

| Shortcut | On | Effect |
|---|---|---|
| Ctrl-Option-Cmd-Z | iMac | hide the mirror and use the iMac; again to come back |
| Ctrl-Option-Cmd-Q | iMac | end the session |
| Ctrl-Option-Cmd-S | MacBook | stop sharing |

Logs: `~/Library/Logs/RemoteMirror/` (`MacBook.log`, `iMac.log`).

## Development

Only the Command Line Tools are needed, not Xcode. One Swift package:

| Folder | Contents |
|---|---|
| `Shared/` | protocol, framing, link security, update check |
| `HostCore/` | capture, encoder, servers, input injection, session and state machine |
| `HostApp/`, `Host/` | MacBook menu bar app; command-line host used by the tests |
| `Client/` | iMac app |
| `Tests/`, `scripts/` | unit tests; end-to-end tests and dev tools |
| `packaging/` | installers and package build |

The agent or developer works on the MacBook and drives the iMac over SSH on the cable; the iMac
builds its own client. `scripts/setup/` prepares the link, SSH key and signing identity.

| Task | Command |
|---|---|
| Check both Macs and the link | `scripts/preflight.sh` (`QUICK=1` for a short run) |
| Unit tests | `scripts/test.sh` |
| End-to-end tests (iMac connected and awake) | `scripts/m3-test.sh` ... `m13-test.sh`, `scripts/fb-*-test.sh` |
| Latency at several settings | `scripts/m9-tune.sh` |
| Send code to the iMac | `git push imac` |
| Build the signed apps | `scripts/build-host-app.sh` (MacBook), `scripts/build-client-app.sh` (iMac) |
| Command-line session | `scripts/session.sh` |
| Stop the command-line host and the test client | `scripts/killall.sh` |
| Build the release packages (version from the `v*` tag) | `packaging/package.sh` |

Each script's header describes what it checks.

**Rules**
- Keep `swift-tools-version` and the deployment target within what the iMac supports.
- An agent never runs sudo or changes system settings, the firewall or the signing setup; it asks.
- Run the full test suite after any broad change.
- `touch STOP` in the repo root halts Claude Code: a hook blocks every tool call until the file is
  removed. The end-to-end test scripts check it too.
- If a test fails after three different fixes, write the findings in `STATUS.md` and ask.

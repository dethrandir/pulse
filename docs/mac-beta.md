# macOS beta check list

A quick check for someone with an Apple Silicon Mac running macOS 15 or later. It takes about ten minutes.

1. **Install line**: Run `curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | bash` -> it downloads the package, checks SHA-256, installs `Pulse.app` into `/Applications` (or `~/Applications` if `/Applications` is not writable), links `~/.local/bin/pulse`, and prints no errors. (If `~/.local/bin` is not in `PATH`, add the line it prints to `~/.zshrc` and open a new terminal.)
2. **First start**: Open Pulse from Finder or Applications (no Gatekeeper "Open Anyway" prompt when installed via `curl`) -> a black terminal window opens with a live shell prompt and the red heartbeat icon appears in the Dock.
3. **Non-US keyboard & Option characters**: On Turkish Q (or another non-US layout), type `Option+Q` (`@`), `Option` brackets/symbols, and accented letters like `ğ ü ş ı ö ç` -> characters appear normally and no pane shortcut fires.
4. **Cmd keys**: Test `Cmd+D` (new pane), `Cmd+W` (close pane), `Cmd+Shift+Enter` (zoom), `Cmd+Option+arrows` (move focus), `Ctrl+Cmd+arrows` (move pane), `Cmd+1`/`Cmd+2` (workspaces), `Cmd+,` (settings), `Cmd+C`/`Cmd+V` (copy/paste), `Cmd+N` (new window, expect a second Dock icon), and `Cmd+Q` (warns once if a program is running) -> each key does what it says without sending garbage to the shell.
5. **Header drag, double-click, and window buttons**: Move the pointer to the top edge to reveal the header bar, drag the empty bar space, double-click it, and click red, yellow, and green -> dragging moves the window, double-click follows your macOS title-bar setting (Zoom/Fill/Minimize), and the three buttons close, minimize, and enter fullscreen.
6. **Edge resize**: Drag each window edge and corner -> the window resizes smoothly and the terminal text reflows cleanly.
7. **Drop-down from another app**: Switch to another app (e.g. Finder or a browser) and press ``Ctrl+` `` (the physical key just below `Esc`) -> Pulse's drop-down slides down at the top edge below the menu bar/notch; press ``Ctrl+` `` again -> it hides and focus returns to the previous app.
8. **Drop-down over a full-screen app**: Enter full screen in another app and press ``Ctrl+` `` -> the drop-down appears over the full-screen app, accepts typing, and hides again cleanly.
9. **Two displays** (if you have one): Move the pointer to the second display and press ``Ctrl+` `` -> the drop-down opens on the display under the pointer with proper width, height, and menu-bar spacing; dragging a normal window between displays keeps text sharp.
10. **Notification click**: Run `sleep 3 && pulse notify "Test from Pulse"` and switch to another app -> a macOS notification appears; clicking it brings Pulse forward to that pane.
11. **Link click**: Print a URL (e.g. `echo https://example.com`) and open it via right-click > **Open link** (also note whether `Cmd+click` or `Ctrl+click` works) -> the URL opens in your default browser.
12. **Start at login**: Enable login start in **Settings > Drop-down** (or run `pulse --autostart on`), restart or log out and back in, then press ``Ctrl+` `` -> the drop-down opens without launching Pulse first. (Turn it off again with `pulse --autostart off` if you do not want it.)
13. **Uninstall**: Run `curl -fsSL https://raw.githubusercontent.com/dethrandir/pulse/main/install.sh | bash -s -- --uninstall` -> Pulse.app, `~/.local/bin/pulse`, caches, and the login item are removed while `~/.config/pulse-terminal` stays; running it a second time says `Pulse is not installed.` and succeeds.

## What to send back if something goes wrong

- Your macOS version (Apple menu > **About This Mac**) and Mac model (plus whether you use a notch display or a second monitor).
- Your keyboard layout (e.g. Turkish Q, US, German) and physical layout (ISO vs ANSI).
- Which numbered step failed, what you pressed or clicked, and what happened instead.
- Output of `pulse --autostart status` (for step 12) and whether Pulse was installed in `/Applications` or `~/Applications`.
- If the drop-down misbehaved, the contents of `"$TMPDIR/pulse-$(id -u)/drop-down-mac.log"` (or `/tmp/pulse-$(id -u)/drop-down-mac.log`).
- A screenshot or short screen recording if the issue is visual (alignment, fonts, notch, Dock icon).

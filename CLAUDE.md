# Drag

A macOS desktop widget and quick launcher: a worn red cigarette pack floats over everything, open. Each of its five cigarettes is an app the user picked on first run (any app or website). Clicking one opens it; hover raises it and shows a pill. AI apps burn: they stand lit end up with a glowing ember, and their length shrinks as quota is used (tokens today and limits in the pill). Plain apps stay unlit at full length.

It is satire about AI dependence, so the joke has to land in a 6-second screen recording. **How it looks is the top priority.** When a choice trades looks for features, choose looks.

## Status

- `web/` was run and checked in headless Chromium (before the two-click flow): hover opens the pack, it returns and closes, and zero frames render when idle.
- The Swift code compiles (Swift 6.3) and the app runs.
- The Codex log format is undocumented. `token_count` events checked against real files (Dec 2026): `info.total_token_usage`/`last_token_usage`, `rate_limits.primary` with `window_minutes` 43200 on the Go plan (shown as monthly).

## Commands

```bash
swift build                      # compile check
swift run                        # run from source; must start in the project root so ./web is found
swift run Drag --usage           # print what each cigarette would show (limits, counts, tokens) and exit
swift run Drag --snapshot out.png [--js "drag.pointer(70,100)"]   # render the real panel to a PNG and quit
./scripts/make-app.sh --run      # build dist/Drag.app and open it
python3 -m http.server -d web    # design work: http://localhost:8000 runs the widget with sample data
./scripts/build-site.sh          # copy web/ into docs/pack for the website, then: python3 -m http.server -d docs
open dist/Drag.app --args --demo   # made-up usage for recording: Claude nearly burnt out, every other filled slot lit at a random length
```

Needs macOS 13+ and Xcode 15+ command line tools. No package dependencies. "Open at login" works only from the built app.

## How it fits together

```
Sources/Drag/             native shell: window, mouse, launching, usage
  DragApp.swift           entry point, no Dock icon; --usage prints usage and exits
  AppDelegate.swift       menu bar item, menu, 20 s usage refresh, daily open counts, --snapshot
  Slots.swift             Slot (app or website, name, usage source), SlotStore, LengthWindow, AI auto-detection
  SetupWindow.swift       SwiftUI "Fill your pack" window: first run and "Choose apps…"
  PackController.swift    floating panel, click-through, web view bridge
  PackPanel.swift         NSPanel settings; InputView (drag to move, click)
  Usage.swift             shared types, reader per slot, log helpers; ClaudeUsage.swift, CodexUsage.swift read each source
  HotKey.swift            Control+Option+D shows or hides the pack
web/                      everything you see
  pack-scene.js           the 3D pack (three.js r128). Knows nothing about macOS or usage
  widget.js               behaviour: hover, click to open, pill text, share card, sample data
  index.html              layout; positions are percentages of the panel
scripts/                  make-app.sh (universal app + dist/Drag.zip), claude-statusline.sh, build-site.sh
docs/                     the website (GitHub Pages from /docs): index.html, pack.png, pack/ = copy of web/ (?embed), fonts/
```

The scene runs in a transparent `WKWebView`. Swift handles all mouse input because hover does not reach a web view in an inactive app reliably. Messages:

- Swift to JS: `drag.pointer(x,y)` returns `none`, `pack` or `cig`; also `drag.leave()`, `drag.click(x,y)`, `drag.setApps([{id,name,lit}])`, `drag.setUsage([...])`, `drag.keepOpen(bool)`, `drag.card()`
- JS to Swift: `{type:'ready'}`, `{type:'open', id}`, `{type:'error', message}`

Slots are ids `"0"`…`"4"`, stored as JSON in the `slots` default. Usage, open counts and `open` messages all use the slot id.

## Rules that are easy to break

1. **Clicks pass through empty space.** The panel ignores the mouse unless the pointer is on the pack itself. Do not swap the hit test for a rectangle.
2. **Idle costs nothing.** `pack-scene.js` renders only while something moves. No idle float, no endless loop. Idle embers are a still frame; smoke drifts only for a few seconds after hover, a click or a usage change (except with `--demo`, for recordings, where it never stops). The pointer timer runs only while the pointer is inside the panel.
3. **Never take focus.** The panel stays non-activating and cannot become key.
4. **Never show a guess as a fact.** Claude and Codex show limits those tools report. The others only know how often Drag opened them, so their text says "estimate". If there is no data, say so.
5. **Local only.** No network calls, no reading of tokens, cookies or keychain items, no calls to private usage endpoints.
6. **No new permissions** without asking Ayush, Accessibility included.

## Where usage comes from

Each slot's usage source is Auto, Claude limits, Codex limits, Opens today (estimate) or None. Auto: `com.anthropic.*` or claude.ai is Claude; `com.openai.codex` or chatgpt.com/codex is Codex; other known AI apps and sites are Opens; anything else is None (unlit, full length).

| Source | Length | Daily count | Tokens today |
|---|---|---|---|
| Claude | `rate_limits` from the Claude Code status line, saved by `scripts/claude-statusline.sh` | prompts in `~/.claude/projects/**/*.jsonl` | assistant `message.usage`, all four fields incl. cache reads, once per `message.id` (lines repeat per content block) |
| Codex | `rate_limits` in `token_count` events, `~/.codex/sessions/**/rollout-*.jsonl` | `user_message` events | `last_token_usage.total_tokens`, once per running total |
| Opens | 1 minus opens today / 20 (`defaults write app.drag.pack opensPerPack 30` changes it) | times opened from Drag | unknown, not shown |

Other AI apps (ChatGPT chat, Gemini, Perplexity, Copilot…) keep no usage on disk, and rules 4 and 5 forbid guessing or fetching it, so Opens is the most they can get.

"Length follows" (setup window and menu, default `lengthWindow` = tightest) picks Session (5-hour), Weekly (or monthly) or whichever is tighter; a missing window falls back to the tighter one.

Claude's limits need a one-time connection, because the session logs do not contain them: Claude Code hands its real limits only to a status line command. The setup window's "Real limits" section has **Connect…** (`ClaudeConnect.swift`), which, after the user confirms the exact change:

- copies `scripts/claude-statusline.sh` (bundled in Contents/Resources) to `~/Library/Application Support/Drag/`
- saves an existing `statusLine` to `previous-statusline.json` and its command to `next-statusline`, which our script still feeds, so the user's own status line keeps working
- backs up `~/.claude/settings.json` to `settings.json.drag-backup`, then sets `statusLine` to our script (quoted path: it has a space). The file is rewritten with sorted keys; an unparseable file is refused, never overwritten
- **Disconnect** restores the previous entry, or removes ours

Never edit that file any other way, and never without that confirmation. Limits appear for Pro, Max and Ultra plans after a session's first reply, and update only while Claude Code runs, so the pill adds "as of …" once they are 15 minutes old (Codex too).
Reference: https://code.claude.com/docs/en/statusline

The standalone Codex app was merged into ChatGPT in July 2026 and the merged app uses the bundle id `com.openai.codex`, so Auto gives the ChatGPT app Codex limits.

## Look

- Change the `LOOK` block at the top of `pack-scene.js` first: red, worn red, grain, wrinkle depth, roughness, exposure.
- Matte, grainy, creased card: a pack carried in a pocket for a week. Nothing glossy, no outlines, no cartoon shading.
- Dark red, white, black, a little gold. Abril Fatface for the wordmark, Instrument Sans for the rest.
- Drag is its own brand. Do not copy any real cigarette pack's layout, lettering or crest.
- Cigarettes show the name and, for app slots, the app's own icon as macOS draws it (`NSWorkspace.icon(forFile:)`, like the Dock). Never bundle logo images or fetch favicons; website slots show the name only.
- The front is the wordmark and the warning, nothing else.
- Warnings are deadpan, about AI habits, never about real illness or death. Three short lines each, 23 characters at most; a random one, changed every 30 minutes.
- Check every visual change at Small (190 x 258) over both a light and a dark wallpaper.

## Next

1. Test the floating panel over a full-screen app, on a second display and across Spaces.
2. Connect the Claude status line and confirm the percentage matches `/usage` in Claude Code.
3. Setup window: check its layout on screen (never seen yet), and offer the Claude status line setup from it.
4. At Small, the front text is too fine. Try a simpler front (wordmark and curl only) below about 220 px wide.
5. Put the rendered pack on the share card.
6. Sounds, off by default: strike on click, soft exhale.
7. Release: own app icon, Developer ID signing, notarization, a DMG and a landing page. Plan on direct download, since App Store review is likely to object to the tobacco theme.

## Website and releases

- `docs/index.html` is the brutalist landing page, one file. Its hero is the live widget in an iframe (`pack/index.html?embed`, preview data, transparent). Run `scripts/build-site.sh` after any change in `web/`, so the site's pack matches the app.
- The download buttons point at `github.com/USER/REPO/releases/latest/download/Drag.zip`, worked out from the `USER.github.io/REPO` address. With a custom domain, fill in `<meta name="drag-repo" content="user/repo">`.
- To release: `./scripts/make-app.sh`, then make a GitHub release and attach `dist/Drag.zip` (the asset name must stay `Drag.zip`). Update the version and size on the page when they change.
- `og:image` is relative; once the site address is known, make it absolute so link previews show the pack.


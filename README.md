# Cursor Usage

A lightweight macOS menu bar app that shows your current Cursor plan usage for the billing cycle.

No browser tab, no manual cookie paste — Cursor Usage reads your session from the local Cursor IDE database and fetches usage from Cursor's dashboard API.

## Features

- **Menu bar percent** — shows `totalPercentUsed` from your current billing cycle
- **Usage dropdown** — plan name, billing cycle, included/auto/API meters, on-demand spend when enabled
- **Period picker** — shows % of period budget already used (daily/weekly can exceed 100% if you're ahead of pace; monthly caps at your plan limit)
- **Auto-refresh** — on launch and every 5 minutes (configurable: 1–30 minutes)
- **Menu bar style** — percentage text or filled ring icon
- **Manual refresh** — click Refresh in the dropdown anytime

## Requirements

- macOS 14 (Sonoma) or later
- [Cursor IDE](https://cursor.com) installed and signed in on this Mac
- Xcode Command Line Tools (`xcode-select --install`)

## Build and run

```bash
git clone <this-repo>
cd cursor-usage
bash scripts/package.sh
open CursorUsage.app
```

Install to `/Applications`:

```bash
bash scripts/package.sh --install --open
```

First launch of an unsigned app may require right-click → Open.

## How it works

1. Reads `cursorAuth/accessToken` from Cursor's local SQLite database at  
   `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`
2. Derives a `WorkosCursorSessionToken` cookie from the JWT
3. Calls `GET https://cursor.com/api/usage-summary`

The token is read fresh on every refresh and is **never stored** by this app.

Install to `/Applications` for **Open at login** to work reliably.

## Limitations

- Uses Cursor's **undocumented** dashboard API — may break without notice
- Individual accounts with a signed-in Cursor IDE on this Mac only
- Some team/enterprise account types may not expose `individualUsage.plan` in the summary response
- Not signed with an Apple Developer ID

## Project layout

```
Sources/CursorUsage/
  App.swift           # MenuBarExtra UI
  TokenProvider.swift # Read auth from Cursor IDE DB
  CursorAPI.swift     # Fetch usage-summary
  UsageStore.swift    # Refresh timer & display state
scripts/
  package.sh          # Build .app bundle
```

## License

MIT

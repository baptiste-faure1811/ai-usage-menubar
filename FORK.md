# About this fork

This fork of [burakgon/ai-usage-menubar](https://github.com/burakgon/ai-usage-menubar)
adds two things.

## Renew Claude login

When Claude Code's login expires and nothing renews it (for example when
Claude Code is only used from the Claude desktop app, upstream issue #49):

- The Claude card shows a **Renew login** button.
- A notification offers **Renew login** or **Ignore**.

Renewing runs `claude -p` once with a tiny request on Haiku, without tools or
MCP servers. Claude Code renews its own login with its refresh token, so no
browser or sign-in is needed, and AI Usage still never renews the token
itself (upstream issue #44). The Claude card is refreshed right after, and on
success AI Usage clears its notifications. If Claude Code is truly logged out,
run `claude` in Terminal, then `/login`.

## Updating from upstream releases

The official updater is replaced. Once a day the app checks the latest
upstream release. **Update** (in the panel, or Settings) runs
`scripts/fork-update.sh`, which:

1. merges that release tag into `main` in this folder,
2. builds the app (the running app keeps working meanwhile),
3. replaces the app, reopens it, and pushes `main` to this fork on GitHub.

If the merge conflicts or the build fails, the folder is reset and the app is
left untouched; a notification says so. Log:
`~/Library/Logs/AI Usage Fork/update.log`.

The app finds this folder through the `AIUsageForkRepository` Info.plist key,
set to the folder it was built from. Keep the folder and Xcode installed.

The fork's own code lives in `AIUsage/Fork/`; changes to upstream files are
kept small so upstream releases merge cleanly.

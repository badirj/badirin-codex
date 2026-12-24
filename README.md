# Codex Panel

A native macOS app for working with up to five ChatGPT accounts in one window. It uses the installed Codex runtime and supports concurrent tasks, per-account usage, and reviewed conversation handoffs.

## Get started

1. Install the [ChatGPT desktop app](https://chatgpt.com/download/) or the [Codex CLI](https://learn.chatgpt.com/docs/quickstart).
2. Build the app using the commands below, then open **Codex Panel**.
3. Account 1 uses the Mac’s primary Codex session by default. To connect a separate account in that slot, open **Account settings** and choose **Use a separate account in this slot**.
4. Connect other accounts with **Sign in with ChatGPT**. In your browser, select the intended email address and workspace.
5. Choose a project by entering a folder path or browsing in Finder. Separate folders or Git worktrees help avoid conflicting edits during concurrent tasks.

| Shortcut | Action |
| --- | --- |
| ⌘1–⌘5 | Switch accounts |
| ⌘0 | View all accounts and tasks |
| ⌘N | New chat |
| ⌘O | Choose a project |
| ⌘, | Account settings and usage |
| ⌘↩ | Send |
| ⌃⌘S | Toggle the sidebar |

## Hand off a conversation

1. Finish or stop the current task, then choose **Handoff**.
2. Review the destination account, project folder, editable summary, and next request. Remove private details before sharing.
3. Choose **Hand off and continue**. The destination starts a new Codex chat in the same folder. Use the link menu to navigate between the original and the continuation.

The app prepares context locally using the original request, recent visible messages, file paths reported by Codex, and recognized test commands. The destination receives the reviewed context as a new message and uses its own quota and workspace policies. Internal model state, tool approvals, raw terminal output, and attachments are excluded.

## Storage

The primary profile uses `~/.codex`. Other profiles use separate Codex state directories under `~/Library/Application Support/Codex Panel/Profiles/`. Codex can store credentials in an `auth.json` file inside the private profile directory. Keep profile directories out of Git. The profiles run under the same macOS user and therefore share that user’s operating-system permissions.

Codex stores local chat history. The panel stores profile preferences, recent project paths, and references between linked chats. Unsent drafts stay in memory. Disconnecting a separate account signs out that profile and leaves its existing local history on disk.

## Build and test

Requires macOS 14 or later and Swift 5.10 or later. The app prefers the runtime bundled with ChatGPT for macOS and falls back to the installed Codex CLI. The build is signed ad hoc for local use.

```sh
swift test
./scripts/build.sh
open "dist/Codex Panel.app"
```

Tests use temporary profiles. The end-to-end fixture uses Python 3 and a loopback server with synthetic responses. Screen tests render sample accounts and conversations under `.build/screens`.

[Codex App Server documentation](https://learn.chatgpt.com/docs/app-server) · [Codex authentication](https://learn.chatgpt.com/docs/auth?surface=cli)

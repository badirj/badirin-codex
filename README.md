# Codex Panel

A native macOS app for working with up to five ChatGPT accounts in one window. It uses the installed Codex runtime and supports concurrent tasks, per-account usage, and reviewed conversation handoffs.

## Install

Download the app ZIP from [GitHub Releases](https://github.com/badirj/badirin-codex/releases), unzip it, and move **Badirin Codex.app** to Applications. The release is a universal macOS binary for Apple silicon and Intel. It uses an ad hoc signature and is not Apple-notarized. If macOS blocks the download, you can build and run the app locally from the source below.

You’ll need macOS 14 or later and your own ChatGPT sessions. The app uses the Codex runtime from an existing ChatGPT or Codex CLI installation. It does not bundle the runtime or include a subscription.

## Connect accounts

1. Install the [ChatGPT desktop app](https://chatgpt.com/download/) or the [Codex CLI](https://learn.chatgpt.com/docs/quickstart).
2. Open **Badirin Codex** from Applications or open your locally built copy.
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

## Usage limits and shared chats

When Codex reports a usage limit, the chat shows **Review handoff**. The panel checks connected accounts and recommends an available account with reported capacity. It checks for unsent drafts and active edits in the same folder. Review the chosen account and summary, then confirm to send. An account with unknown usage is never recommended automatically.

Open **Shared chats** in the sidebar to see conversations linked by handoffs, including multi-account chains. Each group lists its participants and opens each account’s own chat. Participant names use the local account alias or the part of the email before the @ sign. A replaced profile cannot open the old account’s chat.

Right-click a recent chat to open it, review a handoff, rename it, reveal its project folder, or copy its chat ID. Right-click a chat message to copy its text or tool details.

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

The default test suite uses temporary profiles. To run the separate live test with five signed-in accounts, run `CODEX_PANEL_LIVE_TEST=1 swift test --filter LiveAccountTests`. It sends six real Codex requests and uses your accounts’ usage allowances. The end-to-end fixture uses Python 3 and a loopback server with synthetic responses. Screen tests render sample accounts and conversations under `.build/screens`.

The source is available under the [MIT License](LICENSE).

[Codex App Server documentation](https://learn.chatgpt.com/docs/app-server) · [Codex authentication](https://learn.chatgpt.com/docs/auth?surface=cli)

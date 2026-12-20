# PulseBar

PulseBar is a macOS menu bar monitor in the spirit of RunCat. A small runner speeds up with CPU load. Click it for a compact dashboard of CPU, memory, network, disks, AI usage, and SSH servers.

The menu bar character can be the built-in PulseBar cat, or a RunCat runner. RunCat characters are PNG keyframes: each frame is 36 px tall and 10 to 100 px wide, with a transparent background. Runner Gallery packs those frames in a zip with `metadata.json`. Import a zip, a folder of frames, or the PNG files in Settings. Monochrome runners follow the menu bar color. Color runners keep their original colors.

## What it tracks

- **This Mac:** CPU, memory, swap, network download and upload.
- **Disks:** the internal disk, plus external or removable volumes when they are mounted.
- **ChatGPT:** the shared ChatGPT and Codex allowance, read from the latest Codex session files in `~/.codex/sessions`. OpenAI does not publish a ChatGPT usage API, so this updates after Codex has run on this Mac.
- **Antigravity:** quota from `agy usage --json` when the Antigravity CLI is installed and signed in.
- **OpenAI API:** token usage and spend from the organization Usage and Costs APIs. Those calls need an Admin API key. OpenAI has no remaining-credit endpoint, so Settings accepts the balance from the Billing page and estimates what is left from spend after that time.
- **DeepSeek API:** remaining balance from `GET /user/balance`. Spend is the drop in that balance.
- **Grok:** plan limit from `grok usage --json` when the Grok CLI is signed in, and prepaid API balance plus token usage from the xAI Management API.
- **SSH servers:** hosts from `~/.ssh/config`. Turn a host on in Settings. PulseBar connects with your SSH keys and reads CPU, memory, load, network, and disks. Password prompts are disabled.

Secrets stay in the macOS keychain.

## Build and run

Requires macOS 14 or later and Xcode command line tools.

```bash
./scripts/build-app.sh
open dist/PulseBar.app
```

Print one snapshot without opening the menu bar:

```bash
swift run PulseBar --dump
```

## Settings

Open Settings from the dashboard or by right-clicking the menu bar item.

1. Paste an OpenAI Admin API key if you want API token usage.
2. Enter the current OpenAI credit balance if you want a remaining-credit estimate.
3. Paste a DeepSeek API key for the remaining balance.
4. For Grok API billing, paste a Management key and the team ID from the xAI console.
5. Turn on the SSH hosts you want to watch.

Launch at login works from `dist/PulseBar.app`.

## Notes

- The app is not sandboxed, because it reads local CLI state, SSH config, and mounted volumes.
- SSH checks use `BatchMode`, so a host that needs a password or a key passphrase typed at a prompt shows as unreachable.
- ChatGPT numbers are the last limits Codex recorded. They can lag behind chats that happened only on the web or on another machine.
- Antigravity quota needs `agy` 1.5.22 or later. Signing in with a Gemini API key does not expose `agy usage`.

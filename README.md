# PulseBar

PulseBar is a macOS menu bar monitor in the spirit of RunCat. A small runner speeds up with CPU load. Click it for a compact dashboard of CPU, memory, network, disks, AI usage, and SSH servers.

The menu bar character can be the built-in PulseBar cat, or a RunCat runner. RunCat characters are PNG keyframes: each frame is 36 px tall and 10 to 100 px wide, with a transparent background. Runner Gallery packs those frames in a zip with `metadata.json`. Import a zip, a folder of frames, or the PNG files in Settings. Monochrome runners follow the menu bar color. Color runners keep their original colors.

## What it tracks

- **This Mac:** CPU, memory, swap, network download and upload.
- **Disks:** the internal disk, plus external or removable volumes when they are mounted.
- **ChatGPT:** the shared ChatGPT and Codex allowance. PulseBar asks the signed-in Codex CLI for live limits with `codex app-server` and `account/rateLimits/read`. If that live read fails, it falls back to the last rate-limit snapshot in `~/.codex/sessions`.
- **Antigravity:** quota from `agy usage --json` after `agy login --status` confirms a Google sign-in. A Gemini API key does not expose plan quota.
- **OpenAI API:** token usage and spend from the organization Usage and Costs APIs. Those calls need an Admin API key. OpenAI has no remaining-credit endpoint, so Settings accepts the balance from the Billing page and estimates what is left from spend after that time.
- **DeepSeek API:** remaining balance from `GET /user/balance`. Spend is the drop in that balance.
- **Grok:** plan limit from `grok usage --json` after `grok login`. PulseBar does not read the Grok login token or call the private billing proxy. Prepaid API balance still uses the xAI Management API.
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

1. Sign in to the subscription CLIs on this Mac: `codex login`, `agy login`, and `grok login`. Settings shows whether each one is connected.
2. Paste an OpenAI Admin API key if you want API token usage.
3. Enter the current OpenAI credit balance if you want a remaining-credit estimate.
4. Paste a DeepSeek API key for the remaining balance.
5. For Grok API billing, paste a Management key and the team ID from the xAI console.
6. Turn on the SSH hosts you want to watch.

Launch at login works from `dist/PulseBar.app`.

## Notes

- The app is not sandboxed, because it reads local CLI state, SSH config, and mounted volumes.
- SSH checks use `BatchMode`, so a host that needs a password or a key passphrase typed at a prompt shows as unreachable.
- ChatGPT limits are live when Codex is signed in with that ChatGPT account. The session-file fallback can lag behind chats that happened only on the web or on another machine.
- Antigravity quota needs `agy` 1.5.22 or later. Signing in with a Gemini API key does not expose `agy usage`.
- Grok plan usage comes from the signed-in Grok CLI. PulseBar does not reuse `~/.grok/auth.json`.

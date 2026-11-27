# Codex Meter

See how much of your weekly Codex allowance is left, right in the macOS menu bar.

<img src="docs/menu-bar.png" width="192" alt="Example menu bar showing three days until reset, 72% remaining, and two banked resets">

The countdown is on the left. The bar shrinks as you use your allowance. The reset arrow shows how many resets you have banked. A raised dot means at least one expires within seven days. Click for exact dates.

[Install page](https://ensomniac.github.io/codex-meter/) · [Latest release](https://github.com/ensomniac/codex-meter/releases/latest)

## Install

Requires macOS 13 Ventura or later, on Apple silicon or Intel, and a current Codex CLI or supported desktop app signed in to an account with a weekly Codex limit. If you’re new to Codex, start with the [Codex CLI setup guide](https://developers.openai.com/codex/cli/).

### Homebrew

```sh
brew install ensomniac/tap/codex-meter && brew services start codex-meter
```

This builds the app locally and starts it in your menu bar. Homebrew manages launch at login. Run the command as your usual macOS user. To update:

```sh
brew update && brew upgrade codex-meter && brew services restart codex-meter
```

### Mac download

[Download Codex Meter for Mac](https://github.com/ensomniac/codex-meter/releases/latest/download/Codex-Meter.dmg) · [Release notes and checksums](https://github.com/ensomniac/codex-meter/releases/latest)

Open the disk image, drag **Codex Meter** into **Applications**, then open the installed app. Manage startup from **Settings → Launch at Login** inside the meter. If macOS requests login-item approval, the same menu opens System Settings.

The prebuilt download is ad-hoc signed and has no Apple notarization. If Gatekeeper blocks it, the Homebrew install above builds from the published source. Apple also documents how to approve an individual download you trust. [Apple’s first-open instructions](https://support.apple.com/en-us/102445)

### Build it yourself

With Apple’s Command Line Tools installed:

```sh
git clone https://github.com/ensomniac/codex-meter.git
cd codex-meter
./install.sh
```

The installer builds the native app in `~/Applications` and starts it with a per-user LaunchAgent. Choose one installation method per Mac.

## Usage and privacy

The meter asks your local Codex CLI for the account’s rate limits every minute and when the Mac wakes. It selects the seven-day Codex window and displays the remaining percentage. The app makes no model requests, stores no account credentials, and includes no analytics. Codex handles authentication and its own network connections.

If the meter shows a dash, click it for the status. Check that Codex is signed in and up to date. For a custom CLI installation, run `which codex` in Terminal and select that executable under **Settings → Choose Codex CLI…**. If Codex only provides the number of banked resets, the menu identifies missing expiration details.

## Remove

**Homebrew:** `brew services stop codex-meter && brew uninstall codex-meter`.

**Mac download:** Turn off **Launch at Login**, quit the meter, and move the app from Applications to the Trash.

**Source install:** Run `./uninstall.sh` from your checkout.

Built by [Ryan Martin](https://github.com/ensomniac). Independent project, distributed under the [MIT License](LICENSE).

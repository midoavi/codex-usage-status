# Codex Usage Status
A free independent menu bar utility for Apple silicon Macs with macOS 13 or later. [Download and setup](https://codex.gedalius.com/).

## Install

[Download the signed Mac installer](https://codex.gedalius.com/CodexUsageStatus-1.1.0.pkg), open the package, and launch CodexUsageStatus from Applications. Sign in to Codex on this Mac so the utility can read limits through the local Codex executable.

Or install with [Homebrew](https://github.com/midoavi/homebrew-tap) and launch the app from Applications.

```sh
brew install --cask midoavi/tap/codex-usage-status
```

![Menu bar panel with remaining usage and reset times](https://codex.gedalius.com/panel.png)
![Daily usage history](https://codex.gedalius.com/daily.png)

## Reading your limits
Click the menu bar balance for reset times and history. Under General choose refresh frequency or clear history after an account switch. Display offers text and ring modes. Notifications includes thresholds, renewal, unused balance reminders and forecast warnings. Updates controls Sparkle checks, downloads, restart and foreground behavior.

Forecasts need at least four consecutive readings over 15 minutes with a drop of two or more percentage points. A gap over 15 minutes, an increase, a missing window or a reset starts a new series. Estimates use up to one hour for the session or 24 hours for the week. Pace alerts are optional and fire at most once per limit per cycle if projected depletion is at least five minutes early. They depend on successful refreshes while awake.

Daily use sums observed decreases in each allowance separately. A decrease belongs to the local date of the later reading. A dash indicates missing comparisons. Rapid changes, sleep and resets may produce undercounts. Session points may exceed 100 on days with multiple cycles. Utilization averages the final readings within six minutes before each observed reset. The daily budget distributes the weekly balance evenly over the remaining time.

## Build
Run `zsh Build.command` with Xcode Command Line Tools on Apple silicon. This builds an isolated preview with Sparkle updates disabled. The script verifies the Sparkle release archive against its published digest. To test, set SPARKLE_DIR to the folder containing Sparkle.framework and run `zsh Verify.command`. Test fixtures use simulated limits. No signing keys are required for previews.

[Privacy](https://codex.gedalius.com/privacy.html) · [Changelog](https://codex.gedalius.com/changelog.html). Independent of OpenAI. Sparkle is distributed under its own license.

[Report an issue](https://github.com/midoavi/codex-usage-status/issues) with your macOS version, app version and steps to reproduce. Remove account details and tokens from screenshots and logs.

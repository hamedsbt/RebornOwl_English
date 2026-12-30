 <p align="center"><img src="src/res/drawable-nodpi/reborn_owl.png" width="128" alt="RebornOwl"></p>

# 🦉 RebornOwl in English

An LSPosed module for Duolingo: subscription tiers, XP boosts, date and region overrides, unlimited time, answer validation, level unlocking, and debug access are all handled on the client side. It does not modify server-side subscriptions or your phone's system settings.

## 📦 Installation

1. Make sure LSPosed (or a compatible Xposed implementation) is installed on your phone. The module statically declares `com.duolingo` as its scope in the manifest. Simply enable the module in LSPosed after installation.
2. Install this module (`minSdk 26`, Android 8.0 or later), then reopen Duolingo. A draggable owl will appear on the right side of the host app's interface. Tap it to open the edge-mounted settings panel. By default, only "Unlock Premium" and "Unlimited Time" are enabled; all other switches are disabled.
3. After changing the switches, tap "Restart" in the bottom-right corner of the panel to reload Duolingo with the new configuration. This only restarts the host app process and does not change your phone's system time.
4. The debug menu is not accessible from the settings panel. Rapidly tap the owl icon next to the title at least three times to open the host app's debug menu.
5. The module's own settings page can be accessed through its launcher icon or the module settings in LSPosed.

## ✨ Features

🦉 Floating Entry · 💎 Unlock Premium · 🚀 XP Boost · ⚡ Instant Completion · 📅 Date Override · 🌏 Region Override · ⏱️ Unlimited Time · ✅ Force Correct Answers · 🛠️ Debug Mode · 🔓 Unlock Lessons · 🔄 Restart

Switch changes are saved immediately and persist across subsequent launches. If date or region parameters are invalid (for example, if a future date remains in the configuration), the corresponding switch will be reverted, and a Toast will explain the reason.

## ⚠️ Known Limitations

The latest round of testing was performed on Duolingo 6.106.5 (2503), including rebuilding, installation over the existing version, and feature-loading checks. No questions were answered, and no lessons or progress were submitted. The following limitations still exist in the current implementation.

- **Instant Completion does not grant XP**: The lesson length is set to zero questions, resulting in zero base session XP. Multiplying zero by any multiplier still produces zero.
- **Premium features are client-side only**: Server-side subscriptions, AI features, and Max-exclusive permissions remain unchanged. Features such as video calls, whose availability is determined by the host app itself, may still be inaccessible.
- **Server acceptance of XP multipliers is unverified**: Only the consistency between the UI preview and the submitted fields has been confirmed. No network traffic was captured to compare the actual settlement results.
- **Debug menu**: Eligibility checks have been bypassed, but individual debug menu entries have not been tested or verified.
- **Date and region overrides**: Server acceptance of historical dates, Streak Repair, and Streak Freeze recovery have not been verified.
- **Question type coverage**: Timers, answer validation, and lesson unlocking have only been tested on selected lesson types. Other question types and server-side settlement have not been individually verified.

## 📜 Open-Source License

Third-party APIs and the GitHub icon are each governed by their respective original licenses. See [THIRD_PARTY.md](THIRD_PARTY.md).

💚 **Open-source project intended for learning and knowledge sharing. Please do not resell it, out of respect for your parents and family.**

The above represents the project's guiding principles. Rights concerning code copying, modification, distribution, and other uses are governed by the [MIT License](LICENSE).

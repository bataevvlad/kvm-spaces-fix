# kvm-spaces-fix

Make **⌃← / ⌃→** (switch desktop) and the other Spaces shortcuts work on a Mac
that you control through a **software KVM**, such as Dell Display and Peripheral
Manager (DDPM) Network KVM.

## The problem

You share one keyboard and mouse between several Macs with a software KVM. On the
Mac you control remotely, typing works and ⌘Tab works, but:

- **⌃← / ⌃→** do not switch desktops. In Finder they just move the file selection.
- **⌃1, ⌃2…** do not jump to a desktop.
- **⌃↑** does not open Mission Control.

On that Mac's own keyboard, all of these work.

## Why it happens

A software KVM types on the remote Mac by *injecting* key events. Apps accept
them, but macOS does not treat them as its own Spaces shortcuts. You can see the
difference in the event flags (see [Check your KVM](#check-your-kvm)). Here is ⌃→
from each source:

| Source | Flags | Meaning |
|---|---|---|
| Real Mac keyboard | `0xA40101` | Control + **fn** + numeric pad + device bits |
| Dell DDPM Network KVM | `0x20040000` | Control + the "synthetic event" bit, **no fn** |

Rewriting the shortcut in System Settings does not help. We tried both
"Control only" and the exact flags DDPM sends.

## The fix

The fix is a small [Hammerspoon](https://www.hammerspoon.org) module that runs
on the **remote** Mac. When ⌃+arrow or ⌃+number comes from a known KVM app, the
module drops it and sends the same key again the way a real keyboard does.
macOS then switches desktops itself, with its normal animation. Every other key
passes through untouched, and so does everything typed on that Mac's own
keyboard.

The same idea fixes this bug inside other KVM projects: see
[Legato #31](https://github.com/tvolk131/legato/pull/31) and
[libvirtualhid #154](https://github.com/LizardByte/libvirtualhid/pull/154).
This repo fixes it from the outside, for KVM apps you cannot change.

## Tested

| KVM | macOS | ⌃← ⌃→ | ⌃1…⌃9, ⌃↑ |
|---|---|---|---|
| Dell DDPM 2.3.0.2004 Network KVM | 26.5 (controlled Mac) | ✅ works | not tested yet |

Deskflow, Synergy, Barrier, Input Leap, ShareMouse, and the remote-desktop
hosts RustDesk, Sunshine and TeamViewer are recognized by name. They have the same
reported symptom, but **none of them has been tested with this fix yet**. If you try one, please open an issue with the
result.

## Install

On the Mac you control **through** the KVM:

```bash
git clone https://github.com/bataevvlad/kvm-spaces-fix.git
cd kvm-spaces-fix
bash install.sh
```

The installer:

1. Installs Hammerspoon if you don't have it. It uses Homebrew if present,
   otherwise the official GitHub release, after checking its code signature.
2. Copies `kvm-spaces-fix.lua` to `~/.hammerspoon/` and adds one `require` line
   to your `init.lua`. It backs up your existing `init.lua` first and keeps it.
3. Opens **System Settings → Privacy & Security → Accessibility**. Turn on
   **Hammerspoon** there, then click the Hammerspoon menu bar icon →
   **Reload Config**.

If you already use Hammerspoon, you can skip the installer. Copy
`kvm-spaces-fix.lua` into `~/.hammerspoon/` and add this line to `init.lua`:

```lua
kvmSpacesFix = require("kvm-spaces-fix")
```

### Before you test

- **You need at least 2 desktops.** Open Mission Control and press **+** at the
  top right.
- **⌃1 … ⌃9 are off by default in macOS.** Turn them on in System Settings →
  Keyboard → Keyboard Shortcuts → Mission Control.

### ⚠️ Dell DDPM: KVM may drop when you grant Accessibility

Right after Hammerspoon gets Accessibility permission, DDPM on that Mac may lose
the KVM connection and say it lost accessibility. This happened every time in
our tests. To fix it, go to the same Accessibility page, switch **DDPM** off and
on again, then quit and reopen DDPM. You only have to do this once.

## Check your KVM

To check whether your KVM has the same problem, open the Hammerspoon Console on
the remote Mac (menu bar icon → Console) and run:

```lua
kvmSpacesFix.diagnose(30)
```

For the next 30 seconds, press ⌃→ once on the KVM keyboard and once on the Mac's
own keyboard. Each press is printed with its flags and the app that sent it:

```
diagnose: key=right keycode=124 flags=0x20040000 source=pid 44043 Qisda.DDPM
diagnose: key=right keycode=124 flags=0xA40101 source=real keyboard
```

If the KVM line has no `0x800000` bit (fn), this fix should help.

### My KVM app is not recognized

Find its bundle id in the diagnose output or the log, then add it in `init.lua`
**after** the `require` line:

```lua
table.insert(kvmSpacesFix.config.bundleIDs, "com.example.mykvm")
kvmSpacesFix.start()
```

Please open an issue or a pull request so others get it too.

## Log

`~/Library/Logs/kvm-spaces-fix.log` records:

- which app sent the injected keys;
- whether that app was recognized as a KVM;
- when the event tap had to be restarted.

It never records what you type. `diagnose()` logs key names and flags, and only
while it runs.

## Uninstall

```bash
bash uninstall.sh
```

This removes the module and its line from `init.lua`. Hammerspoon itself stays
installed; drag it to the Trash if you don't need it.

## What else does not work through a software KVM

- **⌘Tab** works through DDPM, so this module does not touch it.
- **Universal Control** and Dell Network KVM do not work at the same time: Dell
  disconnects its KVM when Universal Control is on.
- A hardware USB KVM (for example, the one built into many monitors) does not
  have this problem. The Mac sees a real keyboard.

## License

MIT

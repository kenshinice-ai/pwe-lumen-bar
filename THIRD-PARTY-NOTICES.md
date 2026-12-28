# Third-party notices

**The released app contains one third-party component: Sparkle**, from 1.2.2 on.
It checks for, downloads and installs new versions.

| Component | Where it is | Licence |
|---|---|---|
| [Sparkle](https://sparkle-project.org) | `Contents/Frameworks/Sparkle.framework` | MIT, with the licences of the parts it bundles. Full text: `Contents/Resources/Sparkle-LICENSE.txt` in the app, `Third-party licences` in the disk image |

The source in this repository contains no third-party code: `Package.swift`
declares no dependencies, nothing is vendored, and no font, image or library
from anyone else is in it. Sparkle is downloaded when the app is built.

What it uses from the system:

| Source | What for |
|---|---|
| Apple frameworks — AppKit, SwiftUI, CoreGraphics, IOKit, CoreAudio, ScreenCaptureKit | Everything the app does |
| Apple private interfaces — `SkyLight`, `CoreDisplay`, `DisplayServices`, `IOAVService` | Rotation, the HiDPI mode table, brightness on Apple panels, DDC/CI over I²C |

The private interfaces are resolved with `dlsym` at run time and each one
degrades on its own if it disappears — `pwelumenctl compat` reports what
resolved on the machine in front of you. They are Apple's, not ours, and are
used from a directly distributed app: this is one of the reasons the app cannot
go to the Mac App Store.

The PWE wing in the icon and the interface is generated from
`01 BRAND ASSETS/source/wing_gen.py` and is the property of PWE Group Pty Ltd.

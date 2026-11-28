# PWE Lumen Bar — what ../ship-check.sh allows in this app (pwe-release, references/apps.md).
#   ../ship-check.sh "<PWE Lumen Bar.app>" --profile scripts/ship-check.profile --source Sources
# Five Mach-O from 1.2.2: PWELumenBar, pwelumenctl, and Sparkle's Sparkle, Autoupdate and Updater,
# which link through @rpath inside the bundle. None of them has entitlements.

# Loopback: a test update feed may be plain http on 127.0.0.1 only (LumenBarCore/UpdateFeed.swift).
# The shipped feed is https and sits in the signed Info.plist.
allow ^127\.0\.0\.1$

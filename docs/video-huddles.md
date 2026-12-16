# Buzz Video on Apple Silicon

The `video-stable` branch adds a browser video room to one Team channel.
The camera button opens the room's prejoin screen. It does not start a
second audio call in Buzz or ring anyone. People on stock Buzz can use
the same room URL. Active and joinable Buzz calls keep their controls.

## Build on this Mac

Use a checkout with the local `video-stable` branch and its original
v1.0.19 base. Install Xcode, Node.js 26, pnpm, the repository's Rust
toolchain and CMake. Copy the `BUZZ_VIDEO_HUDDLE` example from
[.env.example](../.env.example) into a private, ignored `.env.local`.
Set the community origin, channel ID and an authenticated HTTPS meeting
address. The destination and channel ID are embedded in the app. Keep
credentials out of them. The build selects this community on first use.

Run `scripts/build-video-stable.sh` to check for updates and build.
Use `scripts/build-video-stable.sh --rebuild` after changing local settings.
Open `.scratch/video-builds/current/Buzz Video.app` and sign in with
your existing Buzz identity. This is an ad hoc signed debug build for local
use. It has its own bundle identifier and sign-in return link. Leave the
official app installed. The private build does not use the official updater.

## How tracking works

The script checks the upstream [promoted Stable feed](releases.md), skips
an unchanged release and fork revision after signature verification, and
refuses downgrades. For a new version it checks the release tag against
`SOURCE_COMMIT`, applies the committed feature diff to a temporary checkout,
and verifies the version and Apple signing team of the official helper
bundle. It uses the local stock app if it matches, otherwise downloads
the matching upstream Mac archive. Building runs code from that release.
The script never commits, pushes, publishes or launches a build.

The Huddle tests, type check, native build, room configuration check
and signature verification must pass before the `current` symlink changes.
Each build records the Stable version, upstream commit and fork revision
beside the app. Reopen the app via `current` to use the latest build.
Prior builds remain available by version under `.scratch/video-builds`.

For automatic checks, a user LaunchAgent can run the script by absolute
path at login and every six hours with Node and the build tools on PATH.
Keep the checkout and its ignored files in place. If the check fails,
the last verified app stays available. Review the failure locally, adapt
the feature or build script to upstream changes on `video-stable`, commit
the fix and rerun the script. Do not publish the local configuration,
logs or built app.

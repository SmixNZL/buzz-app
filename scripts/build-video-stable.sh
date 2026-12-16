#!/bin/bash
# Build an isolated Apple Silicon app from the promoted Buzz Stable source.
set -euo pipefail
umask 077
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
cache="$root/.scratch"
builds="$cache/video-builds"
mkdir -p "$builds"
if [[ ${1:-} != --locked ]]; then
  exec /usr/bin/lockf -t 0 "$cache/video-build.lock" /bin/bash "$root/scripts/build-video-stable.sh" --locked "$@"
fi
shift
[[ $(uname -sm) == "Darwin arm64" ]]
base=8cdfc8845a26a85c3102eb344cb87846cfd70957
fork=$(git rev-parse --verify 'refs/heads/video-stable^{commit}')
git merge-base --is-ancestor "$base" "$fork"
download() {
  curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 --connect-timeout 15 --max-time 300 "$@"
}
releases=https://github.com/block/buzz-app/releases/download
version=$(download "$releases/stable-feed/latest.json" | node -e '
  const {version} = JSON.parse(require("node:fs").readFileSync(0,"utf8"));
  if (!/^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/.test(version)) process.exit(1);
  console.log(version);')
echo "$(date -u) Buzz Stable $version"
if [[ -e "$builds/current/version" ]]; then
  previous=$(cat "$builds/current/version")
  node -e '
    const parts = s => s.split(".").map(Number);
    const old = parts(process.argv[1]), next = parts(process.argv[2]);
    for (let i=0; i<3; i++) {
      if (old[i] > next[i]) throw Error("Refusing a Stable downgrade");
      if (old[i] < next[i]) break;
    }' "$previous" "$version"
  if [[ "$previous" == "$version" && $(cat "$builds/current/fork") == "$fork" && ${1:-} != --rebuild ]]; then
    codesign --verify --deep --strict "$builds/current/Buzz Video.app"
    echo 'Current private build is up to date.'
    exit 0
  fi
fi
[[ -s .env.local ]]
tmp=$(mktemp -d "$cache/video-work.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
sourceCommit=$(download "$releases/v$version/SOURCE_COMMIT")
[[ "$sourceCommit" =~ ^[a-f0-9]{40}$ ]]
if [[ $(git rev-parse -q --verify "refs/tags/v$version^{commit}" || true) == "$sourceCommit" ]]; then
  git clone --quiet --no-hardlinks --single-branch --branch "v$version" "$root" "$tmp/src"
else
  git -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=120 clone --quiet --depth=1 \
    --single-branch --branch "v$version" https://github.com/block/buzz-app.git "$tmp/src"
fi
[[ $(git -C "$tmp/src" rev-parse HEAD) == "$sourceCommit" ]] || {
  echo 'Release source does not match the upstream tag.' >&2
  exit 1
}
# Apply only the reviewed feature changes. Never update or reset the working checkout.
git diff --binary "$base" "$fork" -- src/features/huddle/video-room{,.test}.ts \
  src/bundled/huddles/HuddleLauncher{,.test}.tsx vite.config.ts docs/buzz-help.md > "$tmp/feature.patch"
git -C "$tmp/src" apply --check "$tmp/feature.patch"
git -C "$tmp/src" apply "$tmp/feature.patch"

# The macOS host explicitly claims buzz:// on launch even with a different
# Info.plist. Keep that scheme with stock Buzz. Only the sign-in return link
# needs to focus this app. Stop if upstream changes either integration point.
node --input-type=module - "$tmp/src/src-tauri/src" <<'JS'
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
function replaceOnce(file, before, after) {
  const path = join(process.argv[2], file);
  const source = readFileSync(path, "utf8");
  if (source.split(before).length !== 2) throw Error("Review upstream changes to " + file);
  writeFileSync(path, source.replace(before, after));
}
replaceOnce("deep_links.rs", 'const SCHEME: &str = "buzz";', 'const SCHEME: &str = "buzz-video";');
replaceOnce("deep_links.rs", "    match app.state::<DeepLinks>().push(raw) {",
  '    if raw == "buzz-video://" { focus_main(app); return; }\n    match app.state::<DeepLinks>().push(raw) {');
replaceOnce("oauth_callback/return.html", 'href="buzz://"', 'href="buzz-video://"');
JS

# Reuse the matching official helper binaries. Never launch the downloaded app.
official=/Applications/Buzz.app
appVersion() { /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$1/Contents/Info.plist"; }
if [[ $(appVersion "$official" 2>/dev/null || true) != "$version" ]]; then
  download "$releases/v$version/Buzz_${version}_aarch64.app.tar.gz" -o "$tmp/official.tar.gz"
  tar -xzf "$tmp/official.tar.gz" -C "$tmp"
  official="$tmp/Buzz.app"
fi
codesign --verify --deep --strict -R='anchor apple generic and identifier "xyz.block.buzz.desktop" and certificate leaf[subject.OU] = "EYF346PHUG"' "$official"
[[ $(appVersion "$official") == "$version" ]]
cp "$official"/Contents/Resources/bin/{buzz,buzz-agent-command,goose-acp} "$tmp/src/src-tauri/resources/bin/"

# Only pass the video binding to the build. No developer credentials or upstream updater.
node --input-type=module - "$tmp/src/.env.local" <<'JS'
import { parseEnv } from "node:util";
import { readFileSync, writeFileSync } from "node:fs";
const raw = parseEnv(readFileSync(".env.local", "utf8")).BUZZ_VIDEO_HUDDLE;
if (!raw) throw Error("Set BUZZ_VIDEO_HUDDLE in .env.local first.");
const { community, channelId, url } = JSON.parse(raw);
const value = JSON.stringify({community,channelId,url});
if (/['\r\n$]/.test(value)) throw Error("Unsupported video configuration");
writeFileSync(process.argv[2], "BUZZ_VIDEO_HUDDLE='" + value + "'\nBUZZ_DEFAULT_COMMUNITY_URL=" + community + "\n");
JS

cd "$tmp/src"
export PATH="$cache/rust/cargo/bin:$cache/tools/node_modules/.bin:$cache/cmake/cmake/data/bin:$PATH"
if [[ -x "$cache/rust/cargo/bin/rustc" ]]; then
  export RUSTUP_HOME="$cache/rust/rustup" CARGO_HOME="$cache/rust/cargo"
  RUSTUP_TOOLCHAIN=$(sed -n 's/^channel = "\([0-9.]*\)"/\1/p' rust-toolchain.toml)
  [[ "$RUSTUP_TOOLCHAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  export RUSTUP_TOOLCHAIN
  rustup toolchain list | grep -q "^$RUSTUP_TOOLCHAIN-" || rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal
fi
export CARGO_TARGET_DIR="$cache/video-target" CARGO_PROFILE_DEV_DEBUG=0 CARGO_INCREMENTAL=0 CARGO_BUILD_JOBS=6
unset BUZZ_UPDATER_PUBLIC_KEY BUZZ_UPDATER_ENDPOINT BUZZ_UPDATER_CHANNELS BUZZ_VIDEO_HUDDLE
pnpm install --frozen-lockfile --ignore-scripts
node_modules/.bin/vitest run src/features/huddle src/bundled/huddles
node_modules/.bin/tsc --noEmit
node_modules/.bin/tauri build --debug --bundles app --config \
  '{"identifier":"local.buzzvideo.desktop","version":"'"$version"'","productName":"Buzz Video","build":{"beforeBuildCommand":"node_modules/.bin/vite build"},"plugins":{"deep-link":{"desktop":{"schemes":["buzz-video"]}}}}' -- --locked

node --input-type=module <<'JS'
import { parseEnv } from "node:util";
import { readFileSync, readdirSync } from "node:fs";
const room = JSON.parse(parseEnv(readFileSync(".env.local","utf8")).BUZZ_VIDEO_HUDDLE);
const ok = readdirSync("dist/assets").some(name => {
  if (!name.endsWith(".js")) return false;
  const data = readFileSync("dist/assets/" + name,"utf8");
  return data.includes(room.channelId) && data.includes(room.url);
});
if (!ok) throw Error("Video room missing from bundle");
JS
app="$CARGO_TARGET_DIR/debug/bundle/macos/Buzz Video.app"
[[ $(appVersion "$app") == "$version" ]]
codesign --force --sign - --entitlements src-tauri/entitlements.plist "$app"
codesign --verify --deep --strict "$app"
dest=$(mktemp -d "$builds/$version.XXXXXXXX")
mv "$app" "$dest/"
printf '%s\n' "$version" > "$dest/version"
printf '%s\n' "$fork" > "$dest/fork"
printf '%s\n' "$sourceCommit" > "$dest/upstream"
ln -s "$dest" "$tmp/verified"
mv -fh "$tmp/verified" "$builds/current"
echo "Verified private build at $builds/current/Buzz Video.app"

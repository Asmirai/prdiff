#!/bin/zsh
# prdiff を Mac のアプリ（prdiff.app）にする。Xcode は要らない（Command Line Tools の swiftc を使う）。
#
#   ./mac/build.sh build      mac/build/prdiff.app を作る
#   ./mac/build.sh install    ビルドして /Applications に入れる（動いている prdiff は終了する）
#   ./mac/build.sh uninstall  /Applications から外す（~/.cache/prdiff の解説とやりとりは残す）
#
# server.ts・index.html・依存のパッケージをアプリの中に入れるので、ビルドした後は clone を動かしても消してもよい。
# server.ts や index.html を直したときは、ビルドし直す。
set -euo pipefail

HERE=${0:A:h}
ROOT=${HERE:h}
BUILD="$HERE/build"
APP="$BUILD/prdiff.app"
INSTALLED="/Applications/prdiff.app"
# 新しい Command Line Tools は、今の OS より新しい版を対象にビルドすることがあり、そのアプリは起動しない。対象を明示する
TARGET="$(uname -m)-apple-macos14.0"

build_app() {
  command -v bun >/dev/null || { echo "bun が見つかりません。https://bun.sh から入れてください。" >&2; exit 1; }
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/app"

  swiftc -O -target "$TARGET" "$HERE/main.swift" -o "$APP/Contents/MacOS/prdiff" -framework AppKit -framework WebKit
  cp "$HERE/Info.plist" "$APP/Contents/Info.plist"

  # サーバーと画面、本番で使うパッケージだけを入れる
  local res="$APP/Contents/Resources/app"
  cp -R "$ROOT/server.ts" "$ROOT/index.html" "$ROOT/package.json" "$ROOT/bun.lock" "$ROOT/src" "$res/"
  (cd "$res" && bun install --production --frozen-lockfile --silent)

  # アイコン：octicons の git-pull-request を、角の丸い緑の四角に白で置く
  local tmp=$(mktemp -d)
  mkdir "$tmp/AppIcon.iconset"
  swiftc -O -target "$TARGET" "$HERE/make_icon.swift" -o "$tmp/make_icon" -framework AppKit
  "$tmp/make_icon" "$res/node_modules/@primer/octicons/build/svg/git-pull-request-24.svg" "$tmp/AppIcon.iconset"
  iconutil -c icns "$tmp/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "$tmp"

  # 手元で使うだけなので、その場かぎりの署名で足りる（特別な許可は使わない）
  codesign --force --sign - "$APP" 2>/dev/null
  echo "作った: $APP"
}

quit_running() { osascript -e 'if application id "net.asmirai.prdiff" is running then tell application id "net.asmirai.prdiff" to quit' >/dev/null 2>&1 || true; }

case ${1:-build} in
  build) build_app ;;
  install)
    build_app
    quit_running
    rm -rf "$INSTALLED"
    cp -R "$APP" "$INSTALLED"
    echo "入れた: $INSTALLED" ;;
  uninstall)
    quit_running
    rm -rf "$INSTALLED"
    echo "外した: $INSTALLED" ;;
  *) echo "使い方: $0 build|install|uninstall" >&2; exit 1 ;;
esac

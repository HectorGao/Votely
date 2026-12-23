#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
MODE="${1:-run}"
case "$MODE" in
    run|--build-checks|--verify|--debug|--logs|--telemetry|--build|--smoke|--check-stack|--check-paper|--check-wheel|--check-controls|--check-minute|--check-guide|--check-english|--check-interactions) ;;
    *) echo "usage: $0 [--build|--build-checks|--verify|--smoke|--check-stack|--check-paper|--check-wheel|--check-controls|--check-minute|--check-guide|--check-english|--check-interactions|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac
CONFIG="${CONFIGURATION:-debug}"
APP="$PWD/dist/Votely.app"
if [[ $MODE == --build-checks || $MODE == --smoke || $MODE == --check-* ]]; then
    CONFIG=debug
    APP="$PWD/.build/Checks/Votely.app"
fi
CONTENTS="$APP/Contents"
BIN="$CONTENTS/MacOS/Votely"
# Do not stop any other copy of the app, or overwrite a running executable.
if pgrep -f "^$BIN( |$)" >/dev/null; then
    if [[ $MODE == --build ]]; then
        echo "请先退出当前项目下的 Votely，以免覆盖运行中的应用。" >&2
        exit 1
    fi
    /usr/bin/osascript -e "tell application \"$APP\" to quit"
    for attempt in {1..50}; do
        if ! pgrep -f "^$BIN( |$)" >/dev/null; then break; fi
        sleep 0.1
    done
    if pgrep -f "^$BIN( |$)" >/dev/null; then echo "Votely 仍在运行，已保留原文件。" >&2; exit 1; fi
fi
swift build -c "$CONFIG" --product Votely
BUILD="$(swift build -c "$CONFIG" --show-bin-path)"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Frameworks"
SPARKLE=".build/artifacts/sparkle/Sparkle"
/usr/bin/ditto "$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$CONTENTS/Frameworks/Sparkle.framework"
/bin/cp "$SPARKLE/LICENSE" "$CONTENTS/Resources/Sparkle-LICENSE"
/usr/bin/install -m 755 "$BUILD/Votely" "$BIN"
/bin/cp Resources/Info.plist "$CONTENTS/Info.plist"
/usr/bin/plutil -lint Resources/en.lproj/Localizable.strings Resources/en.lproj/InfoPlist.strings Resources/zh-Hans.lproj/InfoPlist.strings
/usr/bin/ditto Resources/en.lproj "$CONTENTS/Resources/en.lproj"
/usr/bin/ditto Resources/zh-Hans.lproj "$CONTENTS/Resources/zh-Hans.lproj"
if [[ $APP == "$PWD/.build/Checks/Votely.app" ]]; then
    /usr/bin/plutil -replace CFBundleIdentifier -string io.github.HectorGao.Votely.Checks "$CONTENTS/Info.plist"
fi
SYMBOL="Sources/Votely/Support/VotelySymbol.swift"
if [[ ! -e .build/Votely.icns || script/make_icon.swift -nt .build/Votely.icns || "$SYMBOL" -nt .build/Votely.icns ]]; then
    /usr/bin/swiftc "$SYMBOL" script/make_icon.swift -o .build/make_icon
    .build/make_icon .build/Votely.iconset
    /usr/bin/iconutil -c icns -o .build/Votely.icns .build/Votely.iconset
fi
/bin/cp .build/Votely.icns "$CONTENTS/Resources/Votely.icns"
/usr/bin/plutil -lint "$CONTENTS/Info.plist"
/usr/bin/codesign --force --sign - --timestamp=none "$APP"
/usr/bin/codesign --verify --deep --strict "$APP"
echo "$APP"
case "$MODE" in
    --build|--build-checks) exit 0 ;;
    --debug) exec /usr/bin/lldb -- "$BIN" ;;
    --smoke|--check-*)
        QA="$(mktemp -d "${TMPDIR:-/tmp}/VotelyCheck.XXXXXX")"
        echo "Checks: $QA"
        if [[ $MODE == --smoke ]] && /usr/bin/say -v '?' | grep '^Tingting ' >/dev/null; then
            /usr/bin/say -v Tingting -o "$QA/voice.aiff" '明天下午四点半提醒我，五点前把评审稿发给林老师。'
            /usr/bin/say -v Tingting -o "$QA/after.aiff" '给花浇水，半个小时之后提醒我。'
            /usr/bin/say -v Tingting -o "$QA/week.aiff" '一周后提醒我整理照片。'
            /usr/bin/say -v Tingting -o "$QA/before.aiff" '明天下午五点之前提醒我。'
            /usr/bin/say -v Tingting -o "$QA/meeting.aiff" '明天下午三点开会，提前半个小时提醒我。'
            /usr/bin/say -v Tingting -o "$QA/repeat.aiff" '每周五下午四点提醒我写周报。'
            /usr/bin/say -v Tingting -o "$QA/split.aiff" '买牛奶，然后取快递，最后写周报。'
            /usr/bin/say -v Tingting -o "$QA/example.aiff" '去买牛奶，然后取快递。'
        fi
        if [[ $MODE == --check-minute || $MODE == --check-guide ]] && /usr/bin/say -v '?' | grep '^Tingting ' >/dev/null; then
            /usr/bin/say -v Tingting -o "$QA/minute.aiff" '一分钟后提醒我喝水。'
            if [[ $MODE == --check-guide ]]; then
                /usr/bin/say -v Tingting -o "$QA/list.aiff" '十分钟后提醒我取快递，然后买牛奶，最后写周报。'
            fi
        fi
        /usr/bin/open -n -W "$APP" --env "VOTELY_CHECK_MODE=$MODE" \
            --env "VOTELY_CHECK_LANGUAGE=${VOTELY_CHECK_LANGUAGE:-zh-Hans}" --args --smoke "$QA"
        cat "$QA/result.txt"
        grep -q "^PASS$" "$QA/result.txt"
        ;;
    --verify)
        /usr/bin/open -n "$APP"
        sleep 2
        /usr/bin/pgrep -f "^$BIN( |$)"
        ;;
    --logs|--telemetry)
        /usr/bin/open -n "$APP"
        /usr/bin/log stream --info --style compact --predicate 'process == "Votely"'
        ;;
    run) /usr/bin/open -n "$APP" ;;
esac

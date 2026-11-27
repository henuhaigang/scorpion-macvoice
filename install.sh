#!/bin/zsh
set -euo pipefail

SCRIPT_DIR=${0:A:h}
BINARY_NAME=macvoice
LABEL=com.scorpion.macvoice
CLEAN_LABEL=com.scorpion.macvoice.logclean
SUPPORT_DIR="$HOME/Library/Application Support/MacVoice"
APP_DIR="$HOME/Applications/MacVoice.app"
AGENT_DIR="$HOME/Library/LaunchAgents"
PLIST="$AGENT_DIR/$LABEL.plist"
CLEAN_PLIST="$AGENT_DIR/$CLEAN_LABEL.plist"
LOG_DIR="$HOME/Library/Logs/MacVoice"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

action=${1:-install}

case "$action" in
uninstall)
    launchctl unload "$CLEAN_PLIST" 2>/dev/null || true
    launchctl unload "$PLIST" 2>/dev/null || true
    pkill -f "$APP_DIR/Contents/MacOS/$BINARY_NAME" 2>/dev/null || true
    rm -f "$CLEAN_PLIST"
    rm -f "$PLIST"
    rm -rf "$APP_DIR"
    rm -rf "$SUPPORT_DIR"
    rm -f "$SCRIPT_DIR/$BINARY_NAME"
    print "MacVoice 已卸载"
    ;;
install)
    swiftc -O -swift-version 5 -o "$SCRIPT_DIR/$BINARY_NAME" \
        "$SCRIPT_DIR/Config.swift" \
        "$SCRIPT_DIR/AudioController.swift" \
        "$SCRIPT_DIR/HotKeyManager.swift" \
        "$SCRIPT_DIR/VolumeHUD.swift" \
        "$SCRIPT_DIR/DDCController.swift" \
        "$SCRIPT_DIR/SystemKeyInterceptor.swift" \
        "$SCRIPT_DIR/KeyLogger.swift" \
        "$SCRIPT_DIR/AppMenu.swift" \
        "$SCRIPT_DIR/main.swift"
    mkdir -p "$SUPPORT_DIR" "$HOME/Applications" "$AGENT_DIR" "$LOG_DIR"
    rm -rf "$SUPPORT_DIR/MacVoice.app"
    mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
    cp "$SCRIPT_DIR/MacVoice.app/Contents/Info.plist" "$APP_DIR/Contents/Info.plist"
    cp -R "$SCRIPT_DIR/MacVoice.app/Contents/Resources/." "$APP_DIR/Contents/Resources/"
    cp "$SCRIPT_DIR/$BINARY_NAME" "$APP_DIR/Contents/MacOS/$BINARY_NAME"
    chmod +x "$APP_DIR/Contents/MacOS/$BINARY_NAME"
    codesign --force --deep --sign - --identifier "$LABEL" "$APP_DIR"
    xattr -d com.apple.provenance "$APP_DIR" "$APP_DIR/Contents/Info.plist" "$APP_DIR/Contents/MacOS/$BINARY_NAME" 2>/dev/null || true
    "$APP_DIR/Contents/MacOS/$BINARY_NAME" --config >/dev/null

    "$LSREGISTER" -f "$APP_DIR"

    launchctl unload "$PLIST" 2>/dev/null || true
    rm -f "$PLIST"
    pkill -f "$APP_DIR/Contents/MacOS/$BINARY_NAME" 2>/dev/null || true

    cat > "$CLEAN_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$CLEAN_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/sh</string>
        <string>-c</string>
        <string>: > "$LOG_DIR/stdout.log"; : > "$LOG_DIR/stderr.log"</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>3</integer>
        <key>Minute</key>
        <integer>0</integer>
    </dict>
</dict>
</plist>
EOF

    launchctl unload "$CLEAN_PLIST" 2>/dev/null || true
    launchctl load "$CLEAN_PLIST"

    print "MacVoice 已安装：$APP_DIR"
    print "已注册到 Launchpad；开机不再自动启动。"
    print "以后在 Launchpad 点击 MacVoice 图标即可启动服务。"
    print "配置  : $SUPPORT_DIR/config.json"
    print "日志  : $LOG_DIR/（每天 03:00 自动清空）"
    ;;
*)
    print "用法: $0 [install|uninstall]"
    exit 2
    ;;
esac

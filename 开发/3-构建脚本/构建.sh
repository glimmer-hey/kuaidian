#!/bin/bash
# 编译并打包「快捷一点」
# 用法：./构建.sh            本地构建（自签名证书）
#      DEVELOPER_ID="Developer ID Application: xxx (TEAMID)" ./构建.sh --release
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="快捷一点"
FINAL_APP="$ROOT/4-构建产物/$APP_NAME.app"
INFO="$ROOT/2-资源文件/应用信息.plist"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO")
MODE="${1:-local}"

# 在临时暂存区编译并签名，校验通过后再用 ditto 复制回项目，避免同步盘 /
# 备份软件给 bundle 反复加 FinderInfo / fileprovider 等扩展属性导致 codesign 失败。
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/kuaidian-build.XXXXXX")"
APP="$STAGE/$APP_NAME.app"
trap 'rm -rf "$STAGE"' EXIT

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$INFO" "$APP/Contents/Info.plist"
cp "$ROOT/2-资源文件/应用图标.icns" "$APP/Contents/Resources/AppIcon.icns"

ARCH="$(uname -m)"
if [ "$ARCH" != "arm64" ]; then
    echo "警告：当前是 $ARCH，本项目只面向 Apple 芯片"
fi

swiftc -O -swift-version 5 \
  -target "arm64-apple-macos13.0" \
  -framework Cocoa -framework ApplicationServices -framework ServiceManagement \
  -o "$APP/Contents/MacOS/LauncherBar" \
  "$ROOT"/1-源码/*.swift

chmod +x "$APP/Contents/MacOS/LauncherBar"

# 暂存区在本地磁盘，仍统一清一次扩展属性，作为额外保险。
xattr -cr "$APP" 2>/dev/null || true

# ---------- 签名 ----------
if [ "$MODE" = "--release" ]; then
    IDENTITY="${DEVELOPER_ID:-}"
    if [ -z "$IDENTITY" ]; then
        echo "错误：--release 需要 DEVELOPER_ID 环境变量，例如"
        echo "  DEVELOPER_ID=\"Developer ID Application: Your Name (TEAMID)\" ./构建.sh --release"
        exit 1
    fi
    codesign --force --deep --options runtime --timestamp --sign "$IDENTITY" "$APP"
    echo "已用 Developer ID 签名（含硬化运行时），可送公证。"
else
    # 固定证书签名：重新编译后辅助功能授权仍然有效
    #
    # 两个密码都不写在代码里，而是存在 macOS 登录钥匙串：
    #   kuaidian-signing-keychain  签名钥匙串（lb-signing.keychain-db）的解锁密码
    #   kuaidian-signing-p12       sign/lb-signing.p12 备份文件的加密密码
    # 换了机器读不到时，会提示你输入，并可选存回钥匙串。
    SIGN_ID="LauncherBar Local Signing"
    KEYCHAIN="$HOME/Library/Keychains/lb-signing.keychain-db"
    ORIG_KEYCHAINS="$(security list-keychains -d user | tr -d '"' | xargs)"
    # 证书备份默认放本机 Application Support，可用 KUAIDIAN_SIGNING_P12 指定
    P12="${KUAIDIAN_SIGNING_P12:-$HOME/Library/Application Support/Kuaidian/signing/lb-signing.p12}"

    # read_secret <钥匙串服务名> <环境变量名> <提示语> [是否允许存回]
    read_secret() {
        local svc="$1" envvar="$2" prompt="$3" store="${4:-no}" val=""
        val=$(security find-generic-password -s "$svc" -a "$USER" -w 2>/dev/null || true)
        if [ -z "$val" ]; then
            val="$(printenv "$envvar" 2>/dev/null || true)"
        fi
        if [ -z "$val" ] && [ -t 0 ]; then
            read -r -s -p "$prompt" val; echo
            if [ -n "$val" ] && [ "$store" = "yes" ]; then
                if security add-generic-password -s "$svc" -a "$USER" \
                     -w "$val" -U -T /usr/bin/security >/dev/null 2>&1; then
                    echo "  已存入系统钥匙串，以后构建不再询问。"
                fi
            fi
        fi
        printf '%s' "$val"
    }

    # 换机器 / 重装系统后，从备份恢复证书
    if [ ! -f "$KEYCHAIN" ] && [ -f "$P12" ]; then
        echo "未发现签名钥匙串，准备从备份 lb-signing.p12 恢复…"
        KCPASS="$(read_secret kuaidian-signing-keychain KEYCHAIN_PASS \
                  "输入新钥匙串密码（自己定，12 位以上建议随机，输入不回显）: " yes)"
        P12PASS="$(read_secret kuaidian-signing-p12 P12_PASS \
                  "输入证书备份 lb-signing.p12 的密码: " yes)"

        if [ -z "$KCPASS" ] || [ -z "$P12PASS" ]; then
            echo "缺少密码，跳过恢复，本次退回 ad-hoc 签名。"
        else
            security create-keychain -p "$KCPASS" "$KEYCHAIN" >/dev/null 2>&1 || true
            security unlock-keychain -p "$KCPASS" "$KEYCHAIN" >/dev/null 2>&1 || true
            if security import "$P12" -k "$KEYCHAIN" -P "$P12PASS" \
                 -T /usr/bin/codesign -A 2>&1 | grep -q "imported"; then
                security set-key-partition-list -S apple-tool:,apple:,codesign: \
                    -s -k "$KCPASS" "$KEYCHAIN" >/dev/null 2>&1 || true
                echo "签名证书已恢复。"
            else
                echo "证书导入失败：密码不对，或文件已损坏。"
            fi
        fi
    fi

    # codesign 只在钥匙串搜索列表里找身份；临时把签名钥匙串加进去，签完恢复。
    security list-keychains -d user -s "$KEYCHAIN" $ORIG_KEYCHAINS >/dev/null 2>&1 || true

    signed=0
    if [ -f "$KEYCHAIN" ]; then
        KCPASS="$(security find-generic-password -s kuaidian-signing-keychain -a "$USER" -w 2>/dev/null || true)"
        if [ -z "$KCPASS" ]; then
            KCPASS="$(printenv KEYCHAIN_PASS 2>/dev/null || true)"
        fi
        if [ -z "$KCPASS" ]; then
            KCPASS="$(read_secret kuaidian-signing-keychain KEYCHAIN_PASS \
                      "输入签名钥匙串密码: " yes)"
        fi
        if [ -n "$KCPASS" ] && \
           security unlock-keychain -p "$KCPASS" "$KEYCHAIN" >/dev/null 2>&1; then
            if codesign --force --deep --sign "$SIGN_ID" --keychain "$KEYCHAIN" "$APP" >/dev/null 2>&1; then
                signed=1
            fi
        elif [ -n "$KCPASS" ]; then
            echo "提示：签名钥匙串密码不匹配（可能换过系统或恢复过备份）。"
            echo "      重新设置：security set-keychain-password \\"
            echo "        ~/Library/Keychains/lb-signing.keychain-db"
        fi
    fi

    if [ "$signed" -eq 0 ]; then
        echo "警告：未找到签名证书，退回 ad-hoc（授权会在每次编译后失效）"
        codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
    fi
    security list-keychains -d user -s $ORIG_KEYCHAINS >/dev/null 2>&1 || true
fi

# 签名在暂存区完成并校验通过后，再复制回项目目录（原地验签可能受扩展属性影响）。
if ! codesign --verify --strict "$APP" >/dev/null 2>&1; then
    echo "错误：暂存区应用签名校验失败，未覆盖项目产物。"
    exit 1
fi
rm -rf "$FINAL_APP"
mkdir -p "$ROOT/4-构建产物"
ditto "$APP" "$FINAL_APP"
xattr -cr "$FINAL_APP" 2>/dev/null || true

echo "构建完成: $FINAL_APP  (v$VERSION)"
echo "签名信息："
codesign -dv --verbose=2 "$APP" 2>&1 | grep -E "Authority|Signature" | head -3

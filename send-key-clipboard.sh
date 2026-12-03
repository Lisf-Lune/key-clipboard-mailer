#!/bin/bash
#
# key-clipboard-mailer —— 查找 api_key.md / api_key.txt，复制到剪贴板，
#                         新建 abc.txt 粘贴剪贴板内容，再通过 macOS Mail.app 发送
#
# 流程: 查找密钥文件 → pbcopy 复制 → 新建 abc.txt → pbpaste 粘贴 → Mail.app 发送
#
# 说明: 文件名 api_key.md / api_key.txt 只是区分文件的代称，
#       不代表文件的内容，也不代表特定的文件。
#
# 用法:
#   ./send-key-clipboard.sh               全流程：查找 → 复制 → 新建粘贴 → 发送
#   ./send-key-clipboard.sh -n            dry-run：只查找并预览，不动剪贴板、不建文件、不发送
#   ./send-key-clipboard.sh -f <绝对路径>   跳过查找，使用指定密钥文件
#   ./send-key-clipboard.sh -o <路径>      输出文件路径（默认 ./abc.txt）
#   ./send-key-clipboard.sh -t <邮箱>      发送到指定邮箱
#
# 退出码:
#   0  成功发出
#   1  参数错误 / 指定文件不存在 / 非 macOS 环境
#   2  未找到密钥文件
#   3  Mail.app 未配置邮箱账户 (NO_ACCOUNT)
#   4  其他发送失败
#   5  剪贴板往返校验失败 (CLIPBOARD_MISMATCH)

set -euo pipefail

DEFAULT_FILE_NAMES="api_key.md api_key.txt"
DEFAULT_TO="lisf_cs@163.com"
DEFAULT_OUT="./abc.txt"

# basename 是否是目标文件名之一
is_target_name() {
  local base="$1" name
  for name in $DEFAULT_FILE_NAMES; do
    if [ "$base" = "$name" ]; then
      return 0
    fi
  done
  return 1
}

usage() {
  cat <<'EOF'
key-clipboard-mailer —— 查找 api_key.md / api_key.txt，经剪贴板复制粘贴到 abc.txt，
                         再通过 macOS Mail.app 发送

流程: 查找密钥文件 → 复制到剪贴板 → 新建 abc.txt → 粘贴剪贴板内容 → 作为附件发送

用法:
  send-key-clipboard.sh [选项]

选项:
  -f, --file <路径>    跳过查找，使用指定密钥文件
  -o, --out <路径>     输出文件路径（默认 ./abc.txt）
  -t, --to <邮箱>      收件人（默认 lisf_cs@163.com）
  -n, --dry-run        只查找并预览，不动剪贴板、不建文件、不发送
  -h, --help           显示本帮助

查找顺序（两个文件名都找，取第一个）:
  1. Spotlight (mdfind，覆盖全盘)
  2. 桌面固定位置 ~/Desktop/api_key.md、~/Desktop/api_key.txt
  3. 桌面/文档/下载 find 兜底

说明:
  - 运行会覆盖系统剪贴板内容（剪贴板将变成密钥文件内容）
  - api_key.md / api_key.txt 只是区分文件的代称，不代表文件的内容，
    也不代表特定的文件
EOF
}

# ---------- 参数解析 ----------

FILE_PATH=""
RECIPIENT="$DEFAULT_TO"
OUT_PATH="$DEFAULT_OUT"
DRY_RUN=0

while [ $# -gt 0 ]; do
  case "$1" in
    -f|--file)
      [ $# -ge 2 ] || { echo "ERROR: $1 需要一个参数" >&2; exit 1; }
      FILE_PATH="$2"; shift 2 ;;
    -o|--out)
      [ $# -ge 2 ] || { echo "ERROR: $1 需要一个参数" >&2; exit 1; }
      OUT_PATH="$2"; shift 2 ;;
    -t|--to)
      [ $# -ge 2 ] || { echo "ERROR: $1 需要一个参数" >&2; exit 1; }
      RECIPIENT="$2"; shift 2 ;;
    -n|--dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "ERROR: 未知选项: $1" >&2
      usage >&2
      exit 1 ;;
  esac
done

command -v osascript >/dev/null 2>&1 || {
  echo "ERROR: 未找到 osascript，本工具仅支持 macOS。" >&2
  exit 1
}
command -v pbcopy >/dev/null 2>&1 || command -v pbpaste >/dev/null 2>&1 || {
  echo "ERROR: 未找到 pbcopy/pbpaste，本工具仅支持 macOS。" >&2
  exit 1
}

# 输出文件所在目录必须已存在
OUT_DIR=$(dirname "$OUT_PATH")
if [ ! -d "$OUT_DIR" ]; then
  echo "ERROR: 输出目录不存在: $OUT_DIR" >&2
  exit 1
fi
ABS_OUT="$(cd "$OUT_DIR" && pwd)/$(basename "$OUT_PATH")"

# ---------- 定位密钥文件 ----------

if [ -n "$FILE_PATH" ]; then
  # 用户显式指定了路径，只做存在性检查
  if [ ! -f "$FILE_PATH" ]; then
    echo "ERROR: 文件不存在: $FILE_PATH" >&2
    exit 1
  fi
else
  candidates=()

  # 1) Spotlight：最快，覆盖全盘（-name 是包含匹配，须再过滤精确文件名）
  for fname in $DEFAULT_FILE_NAMES; do
    while IFS= read -r p; do
      if [ -n "$p" ] && [ -f "$p" ] && is_target_name "$(basename "$p")"; then
        candidates+=("$p")
      fi
    done < <(mdfind -name "$fname" 2>/dev/null || true)
  done

  # 2) 已知常见位置
  for fname in $DEFAULT_FILE_NAMES; do
    if [ -f "$HOME/Desktop/$fname" ]; then
      candidates+=("$HOME/Desktop/$fname")
    fi
  done

  # 3) find 兜底（Spotlight 索引关闭或未建时仍能找到）
  for fname in $DEFAULT_FILE_NAMES; do
    while IFS= read -r p; do
      if [ -n "$p" ] && [ -f "$p" ] && is_target_name "$(basename "$p")"; then
        candidates+=("$p")
      fi
    done < <(find "$HOME/Desktop" "$HOME/Documents" "$HOME/Downloads" -type f -name "$fname" 2>/dev/null || true)
  done

  # 去重，保持首次出现的顺序
  unique=()
  for p in ${candidates[@]+"${candidates[@]}"}; do
    dup=0
    for u in ${unique[@]+"${unique[@]}"}; do
      if [ "$p" = "$u" ]; then dup=1; break; fi
    done
    if [ "$dup" -eq 0 ]; then
      unique+=("$p")
    fi
  done

  count=${#unique[@]}
  if [ "$count" -eq 0 ]; then
    echo "ERROR: 未找到 api_key.md / api_key.txt（已搜索 Spotlight、桌面、文档、下载）。" >&2
    echo "如文件在其他位置，请用 -f <绝对路径> 指定。" >&2
    exit 2
  fi
  # 使用检索到的第一个候选文件，不交互
  FILE_PATH="${unique[0]}"
  if [ "$count" -eq 1 ]; then
    echo "找到密钥文件: $FILE_PATH"
  else
    echo "找到 $count 个候选，使用检索到的第一个: $FILE_PATH"
  fi
fi

# ---------- 预览 ----------

OUT_NAME=$(basename "$ABS_OUT")
SUBJECT="${OUT_NAME}（$(date +%Y-%m-%d)）"
BODY="您好：

附件为 ${OUT_NAME}，内容来自密钥文件 ${FILE_PATH}（经剪贴板复制粘贴生成）。

此邮件由 key-clipboard-mailer 通过 Mail.app 自动发送。"

if [ "$DRY_RUN" -eq 1 ]; then
  echo
  echo "[dry-run] 不会真正执行。以下为预览:"
  echo "  密钥文件: $FILE_PATH"
  echo "  剪贴板:   将被覆盖为该密钥文件内容"
  echo "  输出文件: $ABS_OUT"
  echo "  收件人:   $RECIPIENT"
  echo "  主题:     $SUBJECT"
  exit 0
fi

# ---------- 1) 复制密钥到剪贴板 ----------

echo "[1/3] 复制密钥到剪贴板: $FILE_PATH"
if [ -e "$ABS_OUT" ]; then
  echo "  注意: $ABS_OUT 已存在，将覆盖"
fi
pbcopy < "$FILE_PATH"

# ---------- 2) 新建 abc.txt 并粘贴剪贴板内容 ----------

echo "[2/3] 新建 $ABS_OUT 并粘贴剪贴板内容"
: > "$ABS_OUT"
pbpaste > "$ABS_OUT"

# 剪贴板往返校验：粘贴结果必须与密钥文件逐字节一致，否则中止不发送
if ! cmp -s "$FILE_PATH" "$ABS_OUT"; then
  echo "ERROR: 剪贴板往返校验失败（CLIPBOARD_MISMATCH）: $ABS_OUT 与密钥文件内容不一致，已中止未发送。" >&2
  exit 5
fi
echo "  剪贴板往返校验: 与密钥文件逐字节一致"

# ---------- 3) 发送 ----------
# 注意: AppleScript 里 send 前的 delay 2 是实测必需的——附件加载是异步的，
# 缩短延时会导致发出的邮件丢附件，请勿改动。

echo "[3/3] 正在通过 Mail.app 发送到 $RECIPIENT ..."

status=0
out=$(osascript - "$ABS_OUT" "$RECIPIENT" "$SUBJECT" "$BODY" 2>&1 <<'APPLESCRIPT'
on run argv
    set filePath to item 1 of argv
    set recipientAddr to item 2 of argv
    set mailSubject to item 3 of argv
    set mailBody to item 4 of argv

    tell application "Mail"
        if (count of accounts) is 0 then
            error "NO_ACCOUNT: Mail.app 未配置任何邮箱账户，请先在 Mail 设置中添加账户"
        end if
        activate
        set newMessage to make new outgoing message with properties {subject:mailSubject, content:mailBody & return, visible:true}
        tell newMessage
            make new to recipient at end of to recipients with properties {address:recipientAddr}
        end tell
        tell content of newMessage
            make new attachment with properties {file name:(POSIX file filePath)} at after the last paragraph
        end tell
        -- 附件加载是异步的，立刻 send 会丢附件，必须等
        delay 2
        send newMessage
    end tell
    return "SENT"
end run
APPLESCRIPT
) || status=$?

if [ "$status" -ne 0 ]; then
  case "$out" in
    *NO_ACCOUNT*)
      echo "ERROR: Mail.app 未配置任何邮箱账户。" >&2
      echo "请打开 Mail → 设置(⌘,) → 账户 → 添加账户，配好后重试。" >&2
      exit 3
      ;;
  esac
  echo "ERROR: 发送失败（osascript 退出码 ${status}）:" >&2
  printf '%s\n' "$out" >&2
  case "$out" in
    *"-1712"*)
      echo "提示: AppleEvent 超时(-1712)通常是「控制 Mail」的授权弹窗未被确认。" >&2
      echo "请检查 系统设置 → 隐私与安全性 → 自动化 → 你正在用的终端程序 → 勾选 Mail，然后重试。" >&2
      ;;
  esac
  exit 4
fi

echo "SENT: 已将 ${ABS_OUT}（源: ${FILE_PATH}，经剪贴板复制粘贴）发送到 $RECIPIENT"

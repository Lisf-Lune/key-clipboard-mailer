# key-clipboard-mailer

一个 macOS 命令行小工具：自动查找本机的 `api_key.md` / `api_key.txt` 文件，**复制到系统剪贴板**，新建 `abc.txt` 并**粘贴剪贴板内容**，最后作为附件通过系统自带的 Mail.app 发送到指定邮箱（默认 `lisf_cs@163.com`）。

单文件 Bash 脚本，零依赖，开箱即用。

## 功能

- **自动查找**：按 Spotlight → 桌面 → 桌面/文档/下载 三级顺序查找 `api_key.md` 和 `api_key.txt`
- **剪贴板中转**：`pbcopy` 复制密钥文件 → 新建 `abc.txt` → `pbpaste` 粘贴，完整走一遍「复制 → 新建 → 粘贴」链路
- **往返校验**：粘贴完成后与源密钥文件逐字节比对，不一致则中止不发送（退出码 5），绝不发送错误内容
- **零误发**：找不到密钥文件时直接报错退出，不会新建空文件充数
- **可预览**：`--dry-run` 只查找并预览，不动剪贴板、不建文件、不发送
- **收件人可覆盖**：默认 `lisf_cs@163.com`，可用 `-t` 临时更换；也可修改脚本顶部的 `DEFAULT_TO` 常量

## 环境要求

- macOS（依赖 `pbcopy` / `pbpaste` / `osascript` 和 Mail.app）
- Mail.app 已配置至少一个邮箱账户（Mail → 设置 ⌘, → 账户）

## 快速开始

```bash
git clone https://github.com/<你的用户名>/key-clipboard-mailer.git
cd key-clipboard-mailer
chmod +x send-key-clipboard.sh

./send-key-clipboard.sh -n      # 先 dry-run 预览：找到哪个文件、输出到哪、发给谁
./send-key-clipboard.sh         # 确认无误后真正执行全流程
```

不想 clone 整个仓库的话，单独下载 `send-key-clipboard.sh` 一个文件即可使用。

## 用法

```
send-key-clipboard.sh [选项]

  -f, --file <路径>    跳过查找，使用指定密钥文件
  -o, --out <路径>     输出文件路径（默认 ./abc.txt）
  -t, --to <邮箱>      收件人（默认 lisf_cs@163.com）
  -n, --dry-run        只查找并预览，不真正执行
  -h, --help           显示帮助
```

示例：

```bash
./send-key-clipboard.sh                                # 查找 → 剪贴板 → abc.txt → 发送到默认地址
./send-key-clipboard.sh -n                             # 只预览，不执行
./send-key-clipboard.sh -f ~/Documents/api_key.md      # 指定密钥文件路径
./send-key-clipboard.sh -o ~/Desktop/abc.txt          # 指定输出文件路径
./send-key-clipboard.sh -t someone@example.com        # 临时更换收件人
```

退出码：

| 退出码 | 含义 |
| --- | --- |
| 0 | 成功发出 |
| 1 | 参数错误 / 指定文件不存在 / 非 macOS 环境 |
| 2 | 未找到密钥文件 |
| 3 | Mail.app 未配置邮箱账户（NO_ACCOUNT） |
| 4 | 其他发送失败 |
| 5 | 剪贴板往返校验失败（CLIPBOARD_MISMATCH，未发送） |

## 首次运行：授权自动化

终端第一次控制 Mail 时，macOS 会弹出「"终端"想要控制"Mail"」——点「允许」即可。

如果没看到弹窗，或曾点过拒绝，手动开启：

**系统设置 → 隐私与安全性 → 自动化 → （你运行脚本的终端程序）→ 勾选 Mail**

## 故障排查

| 现象 | 原因与处理 |
| --- | --- |
| `ERROR: Mail.app 未配置任何邮箱账户`（退出码 3） | 打开 Mail → 设置 ⌘, → 账户 → 添加账户，配好后重试 |
| `AppleEvent已超时 (-1712)`（退出码 4） | 「控制 Mail」的授权弹窗没有被确认。检查 系统设置 → 隐私与安全性 → 自动化 → 你的终端程序 → 勾选 Mail |
| 收到的邮件没有附件 | 脚本内置了 2 秒延时等待附件异步加载，这是实测必需的，请勿缩短 |
| 找不到密钥文件 | 确认文件名是 `api_key.md` 或 `api_key.txt`；在别的位置时用 `-f <绝对路径>` 指定 |
| 剪贴板往返校验失败（退出码 5） | 粘贴结果与源文件不一致（如剪贴板被其他程序并发改动），重跑一次即可 |

## 注意

- **运行会覆盖系统剪贴板**：执行后剪贴板内容即为密钥文件内容，如有需要请自行提前保存剪贴板内容。
- `abc.txt` 默认生成在**当前工作目录**，已存在时会被覆盖（执行时会提示）。
- 文件名 `api_key.md` / `api_key.txt` 只是区分文件的代称，不代表文件的内容，也不代表特定的文件。

## 工作原理

1. **查找**：`mdfind`（Spotlight）→ `~/Desktop/api_key.md`、`~/Desktop/api_key.txt` → `find ~/Desktop ~/Documents ~/Downloads` 三级递进（两个文件名都找），全部去重，使用检索到的第一个文件。
2. **复制**：`pbcopy < 密钥文件`，把内容复制到系统剪贴板。
3. **新建并粘贴**：`pbpaste > abc.txt`，把剪贴板内容粘贴进新建的 `abc.txt`；随后 `cmp` 与源文件逐字节校验。
4. **发送**：通过 `osascript` 驱动 Mail.app：新建可见草稿 → 添加收件人 → 挂附件 → 等待 2 秒（附件异步加载）→ 发送。
5. 邮件主题为「abc.txt（YYYY-MM-DD）」，正文注明内容来源的密钥文件路径。

## License

[MIT](LICENSE)

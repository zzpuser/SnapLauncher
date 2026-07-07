# SnapLauncher

macOS 菜单栏的 vibecoding web 项目快速启动器。

把散落在本地的 Next.js / Vite / Bun / Deno / FastAPI / Streamlit / Go / Docker Compose 项目集中到菜单栏，一键启停，自动开浏览器，独立日志窗。支持 `bin/dev`、Process Compose、Procfile（Overmind）等多服务编排入口。

![macOS](https://img.shields.io/badge/macOS-14%2B-blue) ![Swift](https://img.shields.io/badge/Swift-5.10-orange) ![License](https://img.shields.io/badge/license-MIT-green)

## 特性

- 🪶 **常驻菜单栏**：popover 自适应高度，失焦自动收
- 🎯 **自动推断启动命令**：优先识别项目自带入口 `bin/dev`（按 shebang 选解释器）、Process Compose、Procfile（Overmind），再识别 Node (pnpm/yarn/npm) / Bun / Deno / Go (air/go run) / Docker Compose / Python (uv + streamlit/uvicorn/flask/django)
- ⚡ **并行运行多项目**：互不阻塞
- 🌐 **自动开浏览器**：从日志正则抓 `http://localhost:xxxx`；识别不到时可配置兜底端口，8 秒后自动启用
- 🛠️ **端口冲突体检**：启动/重启前 lsof 预检 + 弹窗征询，Next.js `.next/dev/lock` 自动清理
- 🔄 **重启 App 接管孤儿进程**：进程启动时间校验杜绝 PID 复用误判，退出事件即时感知，端口自动反查
- 🌈 **日志窗带 ANSI 渲染**：⌘A 全选 / ⌘C 复制 / ⌘F 搜索 / 一键导出
- 🤖 **AI Agent 快捷启动**：项目右键「用 Claude Code / Codex 打开」→ 调外部终端（Terminal.app / Ghostty / iTerm2）
- 🔐 **进程组管理**：SIGTERM 优雅退出 + 8s 兜底 SIGKILL，崩溃与主动停止区分显示
- 🇨🇳 **完整中文 UI**
- 🚀 **开机自启**（SMAppService）

## 安装

[Releases](../../releases) 下载最新的 `SnapLauncher-x.y.z.dmg`，双击挂载后把 SnapLauncher 拖到 Applications 文件夹。

> 首次启动如被 Gatekeeper 拦截：右键 → 打开（应用为 ad-hoc 签名，未购买 Developer ID）。

## 开发

```bash
brew install xcodegen
xcodegen generate
open SnapLauncher.xcodeproj
```

构建 Release：

```bash
xcodebuild -project SnapLauncher.xcodeproj -scheme SnapLauncher \
  -configuration Release -derivedDataPath ./build-release \
  CODE_SIGN_IDENTITY="-" clean build
```

跑单元测试（84 个）：

```bash
xcodebuild -project SnapLauncher.xcodeproj -scheme SnapLauncher \
  -destination 'platform=macOS' test
```

## 技术栈

- Swift 5.10 / SwiftUI / `@Observable`
- macOS 14+
- xcodegen 管理工程
- `NSStatusItem + NSPopover.transient` 自管菜单栏（避开 SwiftUI MenuBarExtra 的 sheet 兼容问题）
- 子进程通过 `/bin/zsh -ilc` 启动，继承用户 PATH，`setpgid` 进程组管理

## License

MIT

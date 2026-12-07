<p align="center">
  <img src="docs/screenshots/icon-cobalt.png" width="112" height="112" alt="ZiNote Icon" />
</p>

<h1 align="center">ZiNote</h1>

<p align="center">
  <strong>原生、克制、本地优先的 macOS 个人笔记与效率工作空间</strong><br />
  集 Markdown 笔记、待办清单、日历规划、单人白板与可选 AI 写作助手于一体
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B%20(Apple%20Silicon)-2E5BFF?style=flat-square" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-5.9%20%2F%20SwiftUI%20%2B%20AppKit-F05138?style=flat-square" alt="Swift" />
  <img src="https://img.shields.io/badge/version-v1.0.1-1E7E4C?style=flat-square" alt="v1.0.1" />
  <img src="https://img.shields.io/badge/license-Apache--2.0-blue?style=flat-square" alt="Apache-2.0" />
</p>

<p align="center">
  <strong>中文</strong> · <a href="README_EN.md">English</a>
</p>

---

## 界面预览

### 笔记写作工作空间
<img src="docs/screenshots/notes-workspace.png" alt="ZiNote Notes Workspace" width="100%" />

### 待办清单与日历规划
<img src="docs/screenshots/todo-workspace.png" alt="ZiNote Todo Workspace" width="100%" />
<img src="docs/screenshots/calendar-workspace.png" alt="ZiNote Calendar View" width="100%" />

---

## 核心特性

- **纯原生 macOS 体验**：基于 SwiftUI 与 AppKit 打造，零 Electron 负担，启动迅速、输入跟手，支持浅色 / 深色自动跟随与「钴蓝 / 霜白 / 珊瑚」三套主题配色及配套应用图标（支持外部 JSON 自定义皮肤）。
- **本地优先的 Markdown 存储与外部文件直开**：每篇笔记独立保存为标准 `.md` 文件及本地附件目录，可自由选择与迁移数据文件夹；支持从 Finder「打开方式」或 `⌘O` 直接打开外部 `.md` / `.markdown` 文件，在主界面内联编辑（双击弹出独立窗口）并无损差异化保存回原路径，配合侧栏「本地文件」分组与本地文件夹管理，数据完全掌握在自己手中。
- **流畅块级与富文本编辑**：
  - 支持 `/` 快捷命令（支持拼音与英文检索）、Markdown 快捷输入、多级标题、悬浮大纲、最多六栏布局、自适应列宽表格（支持边框 `+` 引导插行/插列与整行多格智能复制粘贴）、可折叠/可切换语言/一键复制的代码块；
  - 圈选文字即弹出简洁浮动工具栏（字体、字号、对齐、加粗、斜体、下划线、删除线、文字色、高亮、格式刷与转待办）；
  - 智能粘贴网页图文与富文本内容并自动缓存本地图片。
- **待办清单与日历联动**：
  - 内置「今天 / 本周待办 / 收集箱 / 所有待办 / 已完成」及自定义清单，支持优先级、重复规则、关联笔记、逾期折叠与一键撤销完成；
  - 月 / 周 / 日三视图日历，支持拖拽排期、任务与关联文档图层折叠控制。
- **内置单人离线白板**：支持思维导图、图形、便签、文本、连线箭头、分区画框、泳道图、PlantUML 文本绘图及 PNG / PDF 导出，数据随笔记离线保存。
- **可选 AI 写作助手（自带 API Key）**：支持 DeepSeek 及兼容 OpenAI 格式的云端或本地模型（如 Ollama），选区改写与问答结果先预览、由用户确认后再插入或替换；API Key 加密保存在本地应用私有目录。
- **全局快捷键**：内置并支持自定义「快速新增待办（`⌘⌥⇧T`）」与「快速添加文档（`⌘⌥⇧N`）」等系统级快捷键。

---

## 下载与安装

1. 前往本仓库右侧的 **[Releases](../../releases)** 页面，下载最新版本安装包：
   - 推荐：`ZiNote-1.0.1-macOS-arm64.dmg`（可视化拖拽安装）
   - 免安装：`ZiNote-1.0.1-macOS-arm64.zip`
2. 打开 `.dmg` 后，将 **ZiNote** 拖入右侧 **Applications** 文件夹即可完成安装：

<p align="center">
  <img src="docs/screenshots/dmg-installer.png" alt="ZiNote DMG Installer" width="540" />
</p>

### 首次打开提示「Apple 无法验证“ZiNote”」怎么办？

当前开源发布包采用本地 ad-hoc 签名并开启 macOS App Sandbox（尚未经过 Apple Developer ID 公证）。从网络下载后首次打开时，macOS Gatekeeper 会弹出安全提示——这不是软件故障。核验 `SHA256SUMS.txt` 确认文件完整后，可通过 macOS 系统设置放行：

1. 弹窗出现时点击 **「完成」**（不要点「移到废纸篓」）；
2. 打开 **「系统设置 → 隐私与安全性」**，下滑到「安全性」区域；
3. 找到关于「已阻止使用“ZiNote”」的提示，点击 **「仍要打开」** 并验证密码或触控 ID，之后即可正常双击使用。

> 如需面向大众免提示分发，可配合 Apple Developer ID 证书签名并完成 Apple 公证（Notarization）。

> 你也可以在 Releases 中下载 `SHA256SUMS.txt` 校验安装包完整性：
> ```bash
> shasum -a 256 -c SHA256SUMS.txt
> ```

---

## 从源码构建

### 环境要求

- macOS 14.0（Sonoma）或更高版本
- Xcode Command Line Tools（Swift 5.9+）

### 一键构建

```bash
git clone https://github.com/duo8099-ops/ZiNote.git
cd ZiNote
chmod +x scripts/build.sh
./scripts/build.sh
```

构建完成后会在 `dist/ZiNote.app` 生成可直接运行的应用程序，双击或执行 `open dist/ZiNote.app` 即可启动。

---

## 隐私与安全

- **无账号、无遥测、无云端强制同步**：所有笔记、附件、待办与白板数据均保存在你本机的本地文件夹中。
- **AI 请求透明可控**：仅在你主动配置模型并发起提问/改写时，才会向你所配置的接口地址发送当前选中或引用的内容；不配置 AI 也可完全离线使用全部笔记、待办、日历与白板功能。

---

## 参与贡献

欢迎通过 Issue 反馈 Bug、提出建议，或提交 Pull Request 共同完善 ZiNote。详情请参阅 [CONTRIBUTING.md](CONTRIBUTING.md)。

---

## 开源协议

本项目基于 [Apache License 2.0](LICENSE) 协议开源。

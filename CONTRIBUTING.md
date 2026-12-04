# Contributing to ZiNote / 参与贡献

感谢你对 ZiNote 的关注！欢迎提交 Issue、建议或 Pull Request。  
Thank you for your interest in ZiNote! Issues, feature suggestions, and pull requests are warmly welcome.

## 提交 Issue / Reporting Issues

提交 Bug 反馈时，建议附上：
- macOS 版本与芯片架构（Apple Silicon / Intel）
- ZiNote 版本号（菜单栏 `ZiNote → 关于 ZiNote`）
- 复现步骤、预期行为与实际表现（如有截图更好）

## 本地开发与构建 / Local Development

```bash
# 编译调试版 / Debug build
swift build

# 构建可运行的 Release App / Build signed Release app
chmod +x scripts/build.sh
./scripts/build.sh
open dist/ZiNote.app
```

## 提交 Pull Request / Pull Requests

1. Fork 本仓库并创建清晰命名的特性/修复分支（如 `fix/todo-fold` 或 `feat/export-pdf`）。
2. 保持改动聚焦、代码简洁，不提交个人数据、API Key、`.DS_Store` 或构建产物。
3. 在 macOS 上实际构建并验证交互无回归后提交 PR，并在说明中写清改动原因与测试步骤。

## 开源协议 / License

提交至本项目的贡献将默认遵循本仓库的 [Apache License 2.0](LICENSE) 协议。

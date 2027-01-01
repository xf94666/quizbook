# AGENTS.md

本仓库是 **SlipBook**：客户端在 `flutter_app/`（Flutter，Android + Windows，版本见 `flutter_app/pubspec.yaml`），配套有账号服务 `server/`、账号中心 `auth-center/`、回归测试 `tests/` 与脚本 `tools/`。

## 按任务按需阅读（不要全量盲读）

| 任务类型 | 先读 |
| --- | --- |
| 日常开发、构建、分支、发版 | `.agents/skills/slipbook-dev/SKILL.md` |
| 本机路径、keystore、证书指纹、GitHub 鉴权 | `.local/dev-local.md`（不提交 Git） |
| 改动验证与回归矩阵 | `.agents/skills/verify-slipbook/checklists.md`（Flutter 见 `flutter_app/TESTING.md`） |
| 复杂新需求 / 跨模块大改造 | `.agents/skills/feature-delivery/SKILL.md` |
| Bug、报错、异常排查 | `.agents/skills/troubleshoot/SKILL.md` |
| 用户明确要求并行 / 多模块无依赖拆分 | `.agents/skills/fast-parallel/SKILL.md`（配合 `agent-progress-monitor`） |
| Shell / 构建 / ADB / Git 报错速查 | `docs/command-failure-playbook.md` |
| 需求与验收状态（唯一主表） | `docs/requirements.md` |
| 当前架构、已知坑、验证约定 | `docs/ai/STATE.md` |
| 每次改动记录 | `docs/ai/CHANGELOG.md` |
| 复杂需求方案 / 活文档 | `docs/plans/`（模板 `_template.md`） |
| 重要且不易回退的决策 | `docs/adr/`（模板 `0000-template.md`） |

## 硬性红线

- **不擅自合并/推送**：未获用户明确“合并 / merge”授权，不合并 PR、不直接推送 `main`。
- **隔离分支**：一个任务一个分支/worktree，从最新 `origin/main` 切出；不顺手改无关文件。
- **保密与干净工作区**：不提交 keystore、私钥、证书、token、密码、数据、日志、截图或构建产物。
- **Android 签名身份**：发版必须复用本机原始签名 keystore，禁止在空 worktree 中自动生成新 keystore。
- **改动范围锁**：动手前用 3–5 行写清「改什么 / 明确不改什么 / 验收路径 / 文件边界」。
- **验证先证据**：改动后必须跑对应检查与回归；没有本次实际运行的新鲜输出，不宣称“已修复/已通过”。
- **状态同步**：改动涉及 `#n`、`Bn`、`§4`、`模板` 时，在同一分支更新 `docs/requirements.md` 对应行，并在 `docs/ai/CHANGELOG.md` 追加一条记录；复杂改动更新 `docs/plans/`，架构/踩坑变化更新 `docs/ai/STATE.md`，重大且不易回退的决定补 `docs/adr/`。不再新建分散的反馈分析/验收文档。
- **Android 真机安装**：统一走 `pwsh -NoProfile -File flutter_app/scripts/install_android.ps1`（自动处理小米/HyperOS 静默安装校验与崩溃检查），不要用文件管理器或 `am start` 触发安装页。

## 并行与流程轻量原则

- **小改动 / 单模块任务**：默认单代理完成「范围锁 → 定位或测试 → 最小修改 → 验证汇报」，不强行套用 5 角色与多代理编排。
- **多模块无依赖任务 / 用户说“并行”**：按「独立 worktree/分支 + 修改文件不重叠」拆分子任务；同一文件修改、有依赖步骤、合并与发版必须串行。角色模型与巡检阈值见 `.agents/skills/fast-parallel/SKILL.md`。

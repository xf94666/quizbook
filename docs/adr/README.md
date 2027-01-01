# 重要决策记录（ADR）

这里只记录重大且不易回退、会影响后续实现或发布方式的决定。小改动不需要 ADR。

- 状态：`Proposed`（提议中）｜`Accepted`（已接受）｜`Superseded`（被新 ADR 取代）｜`Deprecated`（不再适用）
- 已接受的 ADR 不改写正文；改变主意时新建一条 ADR，并把旧条目标为 `Superseded by ADR NNNN`。
- 模板：[0000-template.md](0000-template.md)

## 索引

| 编号 | 标题 | 状态 |
| --- | --- | --- |
| [0001](0001-rename-to-slipbook.md) | 全面更名为 SlipBook 并保留原 Android 签名身份 | Accepted |
| [0002](0002-windows-disable-msbuild-filetracker.md) | Windows 构建关闭 MSBuild 文件跟踪，避免链接器卡死 | Accepted |

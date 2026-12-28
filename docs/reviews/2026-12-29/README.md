# 审计与方案 · 2026-12-29

对象：PWE Lumen Bar 1.2.2（`fe0410e`）。从代码负责人和用户两个方向各走一遍。只有文档和图，没有改代码。

| 文件 | 看什么 |
|---|---|
| [01-audit.md](01-audit.md) | 发现了什么，证据在哪一行 |
| [02-plan.md](02-plan.md) | 怎么改，选哪种，先后顺序，怎么验 |
| [HANDOFF.md](HANDOFF.md) | 等 Lee 的事，真机确认步骤，接手顺序 |

## 一句话

底子好，但安全网有三个洞，可能让人没画面。先发一个小版本 1.2.3 补上，再做 1.3.0。

## 图

1. [审计总览](svg/01-overview.svg)
2. [结构和薄弱点](svg/02-architecture.svg)
3. [用户路径](svg/03-user-journey.svg)
4. [三个「没画面」的改动前后](svg/04-before-after.svg)
5. [先后顺序](svg/05-roadmap.svg)
6. [界面改动](svg/06-ui-proposals.svg)

![审计总览](svg/01-overview.svg)

![结构和薄弱点](svg/02-architecture.svg)

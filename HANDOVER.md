# PWE Lumen Bar — 交接文档 / Handover

> 最后更新：2026-12-31 · 约 12,000 行 Swift · 已安装于 `/Applications/PWE Lumen Bar.app`
> Last updated 31 Dec 2026 · ~12,000 lines of Swift · installed at `/Applications/PWE Lumen Bar.app`
>
> 仓库 / Repository：<https://github.com/kenshinice-ai/pwe-lumen-bar>（**公开** / public，2026-09-01 起）
> 产品页 / Product page：<https://pwestudio.site/lumen> · 使用指南 `/lumen/guide`
> 自 1.2.0 起**免费、开源（MIT 协议）**，没有 Pro、没有密钥；支持页 <https://pwestudio.site/support>
> 品牌与命名的全部决定见 [BRANDING.md](BRANDING.md) / every branding and naming decision is in BRANDING.md

---

## 等 Lee

- **[动手] 用一次 1.3.0 的面板和设置窗口** — 面板、四页设置、调亮度时右上角的提示，有不顺手的告诉我 · 不看则按现在的样子留着 · 自 2026-12-31
- **[动手] 实测 DDC 断电后输入能不能把屏唤回** — 接上 Philips 27B1U3900，用卡片断电，再动鼠标、按键，看屏回不回来；结果决定「唤醒」一词是否只留「从显示器睡眠恢复」一义（`PowerEngine` 里「先让它亮起来」那句提示两种办法都写着）· 不测则那句提示和「唤醒」一词都定不下来 · 自 2026-10-07

---

## 阶段

- **[阶段] 维护** — 下一步：看 1.3.0 的反馈 · 负责：PWE Lumen Bar 会话 · 卡在：没有 · 自 2026-12-31

---

## 一、这是什么 / What this is

macOS 菜单栏显示器控制器，**全部 M 系列芯片 + macOS 26 及以上**。Intel 路径已从代码中移除。

A macOS menu bar display controller. **Every M-series chip, macOS 26 and later** — the Intel code paths have been removed, not just disabled.

对外可以直说「所有 M 芯片都支持」，理由不是乐观，是代码形状：每一代 M 芯片驱动显示器走的都是同一套
Apple Silicon 栈（CGS 模式表 / SkyLight / DisplayServices / IOAVService），而这里**没有一处按机型名分支** ——
私有符号一律 `dlsym`，取不到就单独降级。M1（第一代）与 M4 Max（目前最新一代的顶配）两端都全绿，
中间几代用的是同一批符号。**没跑过的是 Ultra**：它能驱动的屏更多，多屏路径本身是通用的，
但屏数上限那一档没有实机。

```bash
./scripts/build-app.sh --install     # 构建、用 Developer ID 签名、装进 /Applications 并启动
./scripts/package.sh --notarize      # 发布：签名 + 公证 + 装订 + dist/ 里的 .dmg
.build/debug/pwelumenctl             # 命令行，与 app 共用引擎和设置
```

> **构建产物不在仓库里。** 项目住在 iCloud Drive，file provider 会在几秒内把
> `com.apple.FinderInfo` 贴回目录，而 codesign 拒绝签名或校验带它的 bundle
> （`resource fork, Finder information, or similar detritus not allowed`），
> 清掉也会立刻回来。所以一切要带签名的东西都在 `$TMPDIR` 下组装，只有最终的 .dmg 回到 `dist/`。

---

## 二、已在真机验证过的硬件 / Hardware actually tested

两台机器，两个芯片世代，两个系统大版本 / Two machines, two chip generations, two major OS versions:

| 机器 | 系统 | 自检 |
|---|---|---|
| MacBook Air **M1** | macOS 27.0 (26A5425a) | 全绿 |
| MacBook Pro Mac16,5 **M4 Max** | macOS **26.6.2** (25G83) | 全绿，16 项 |

M4 Max 那台是 2026-09-01 补测的，它同时验证了声明里的 macOS 26 地板 —— 在那之前 26 是「支持但没实机跑过」。

| 显示器 | 通道 | 结论 |
|---|---|---|
| MacBook Air M1 内建屏 | `DisplayServices` | 亮度、旋转、8 个模式（5 个 HiDPI） |
| Apple Studio Display 5K | `DisplayServices` | **完全不响应 DDC** —— Apple 屏用自有协议 |
| Philips 27B1U3900 4K | DDC/CI | 亮度 `0x10`、对比度 `0x12`、音量 `0x62`、capabilities `0xF3`、EDID 全部通过 |
| **两台** Studio Display 同时接在 M4 Max 上 | `DisplayServices` | 各 26 个模式（10 个 HiDPI）、亮度可读写、旋转**探测为支持**（未实际转）、两块屏身份互不串（`key=1552-44602-…` 后段序列号不同） |

**两台屏同时在线这件事本身是新证据。** `pwelumenctl diag` 报「external DDC channels: 2」：
两条 `IOAVService` 通道各自绑定成功、互不覆盖，而两端都不应答 VCP —— 与 Apple 屏用自有协议一致。
所以**多通道的绑定与隔离已经跑过**，仍然没跑过的是「两台**第三方**显示器同时收发 DDC」。

两套协议并存的架构成立：能力按屏运行时探测，探不到就在界面上灰掉并说明原因。

Both protocol families coexist: capabilities are probed per display at run time, and anything unavailable is greyed out with the reason stated rather than silently doing nothing.

---

## 三、必须知道的 API 陷阱 / API traps you must know

这些是踩出来的，不是查文档查到的。改动相关代码前请先读。

Learned the hard way, not from documentation. Read before touching the related code.

1. **旋转必须用 SkyLight** — `SLSSetDisplayRotation(displayID, degrees)`，不带 connection id。
   IOKit 的 `IOServiceRequestProbe(kIOFBSetTransform)` 是 Intel 时代的路径，在 M1 上对**每一块屏**都返回 `kIOReturnUnsupported`，曾让我得出「内建屏不能旋转」的错误结论 —— **内建屏其实可以转**，macOS 只是把选项藏了。

2. **HiDPI 模式只在私有 CGS 表里** — 公开的 `CGDisplayCopyAllDisplayModes` 对内建屏只返回 3 个模式，连当前正在用的那个都不在里面。`kCGDisplayShowDuplicateLowResolutionModes` 在这版系统上**完全无效**。结构体偏移见 `CGSModeTable.swift`，偏移 184 处是自述长度 212，可作版本护栏。

3. **EDID 走 I2C `0x50`**，不是 DDC 的 `0x37`。Apple Silicon 的 IORegistry 里根本没有 EDID 块。

4. **`kCGDisplaySupportsRotation` 会虚报 `true`**。
   另：C 函数 `CGVirtualDisplayCreate` 在 macOS 27 上不存在，但这**不等于**虚拟屏做不了 ——
   Objective-C 类 `CGVirtualDisplay` / `CGVirtualDisplayDescriptor` / `CGVirtualDisplaySettings` /
   `CGVirtualDisplayMode` 在 macOS 27.0.1 上都在（2026-10-02 实测），TargetBridge、monitorOS 都用它们。
   这里早先的「不存在所以做不了」是测错了对象。虚拟屏有意不进本应用，归 PWE iMac Display。

5. **`.clear` 混合模式在 PDF 上下文里不生效**，会退化成用当前颜色实心涂满（画图标时踩过，改用奇偶填充和反向裁剪）。

6. **DDC 断电不可逆** — Philips 27B1U3900 上 `VCP 0xD6 = 0x05` 会让显示器连同它的 `DCPAVServiceProxy` 一起从系统消失，没有任何软件途径唤醒，只能按物理电源键。**所以「熄屏」一律走软断开**，DDC 断电和输入源切换都必须带确认弹窗。

---

7. **`Contents/Resources` 里的可执行文件必须单独签名。** `pwelumenctl` 随包发布，
   而 `Resources` 不在 codesign 视为「嵌套代码」的位置 —— 只签 bundle 会把它当**资源**封装，
   里面的 Mach-O 仍然没签。本地一切正常，公证会因为这一个文件整份驳回（没有 Developer ID、
   没有安全时间戳、没有 hardened runtime 三条错误）。两个脚本现在都是由内向外签。
   **`notarytool submit --wait` 在被驳回时仍然返回 0** —— Invalid 是状态不是错误 ——
   所以 `package.sh` 自己读状态，不是 Accepted 就打印 Apple 的日志并退出。

8. **iCloud Drive 会让 codesign 失败** —— file provider 在几秒内给目录贴上
   `com.apple.FinderInfo`，codesign 拒绝签名或校验带它的 bundle，`xattr -cr` 清掉后它立刻
   回来。**要签名的东西一律在仓库外组装**（两个脚本都这么做了）。
   测试同理：`swift test` 要给 `.xctest` 签名，所以一律带 `--scratch-path "$TMPDIR/…"`。

9. **私有的 `CGSConfigureDisplayEnabled` 不理会配置作用域。**（2026-09-24 实测）用
   `.forAppOnly` 熄掉一块屏，发起的进程正常退出后，那块屏**没有**亮回来（退出后 3 秒、7 秒各查一次）。
   所以 WindowServer 不会替我们撤销熄屏，恢复只能靠自己：`OffDisplayStore` 把熄灭记录写进共享设置，
   退出时主动点亮，崩溃后重启时对账。别再指望「换个作用域就崩溃安全」。

10. **点亮的返回值不是证据。** 屏幕处于显示器睡眠时调用点亮，调用报成功、屏却没回来；唤醒后同样的
    调用立即生效。曾经的代码据此删掉了记录，于是一块仍熄着的屏在 app 里彻底丢失。现在一律
    `PowerEngine.turnBackOn` —— 点亮后**观察**它出现在在线列表里（按 ID 或身份，最多 3 秒），
    看到了才删记录；没看到就保留那一行并说明原因。

11. **一次配置里批量点亮多个 ID，一个失败全体作废。** 命令行兜底扫描曾把 1…64 放进同一个配置，
    不存在的 ID 被拒后整个配置失效，真正熄着的那块也没亮。现在每个 ID 一次配置，只在接受时提交。

---

## 四、架构 / Architecture

```
LumenBarCore/    引擎，无 UI，可被命令行完整驱动
  Dyn             私有符号一律 dlsym；取不到就降级，绝不在启动时崩
  Defaults        app 与 CLI 的共享设置域（见下方「已修的系统性问题」）
  CGSModeTable    私有模式表 + 布局版本护栏
  ConnectionType  连接方式识别，决定 DDC 闸门
  DDC / DDCCapabilities   I2C 通道与显示器自报能力
  SignalInfo      HDR / EDR / 色彩空间 / 位深 / 信号编码
  ModeEngine BrightnessEngine AudioEngine RotationEngine
  PowerEngine InputEngine CaptureEngine ColorEngine
  ArrangementEngine PresetEngine DisplayDetails HiDPIOverride
  SettingsStore DisplayNameStore
  OffDisplayStore 被熄掉的屏的持久记录 —— 熄屏后唯一能把它找回来的东西
LumenBarUI/      菜单、控制器、快捷键、媒体键、OSD、设置窗、URL 命令
PWE Lumen Bar/        应用外壳（纯 AppKit，自管 NSStatusItem —— MenuBarExtra 收不到滚轮事件）
pwelumenctl/     命令行
Tests/LumenBarCoreTests/  纯值测试：熄屏守卫、记录对账（swift test --scratch-path "$TMPDIR/pwelumenbar-test"）
```

---

## 五、两个曾经的系统性缺陷 / Two systemic defects, now fixed

这两个值得单独记，因为它们**不表现为报错，只表现为「功能好像没生效」**。

Worth calling out because neither produced an error — both just made features quietly not work.

- **app 与 CLI 曾经用不同的设置存储**。CLI 是裸二进制，`UserDefaults.standard` 落在它自己的域里。在菜单里存的场景，命令行读不到；命令行锁定的显示器，运行中的 app 永远不会执行。现已统一到 `com.pwegroup.pwelumenbar.settings`（`Defaults.shared`）。**任何新增设置都必须走它，不要用 `UserDefaults.standard`。**

- **设置存储曾在启动时读入内存后不再重读**，跨进程写入完全看不见。现在全部读写直连存储。

- **卡片持有的 `DisplayInfo` 会过期**。CoreGraphics 在任何重配置后重新分配显示器 ID，用旧 ID 操作是静默失败。所有会动硬件的操作都必须先经 `live(_:)` 按 EDID 身份重新解析。

---

## 六、免费与开源 / Free and open source

1.2.0 起没有 Pro，也没有授权。所有功能免费，源代码用 MIT 协议。Lee 2026-10-14 定。

Since 1.2.0 there is no Pro tier and no licence. Every feature is free; the source is MIT.

**为什么**：到 2026-10-14，本机账本签发过的 Pro 授权是 0 张，所以没有付费用户受影响。
这一类工具（MonitorControl、OpenDisplay、TargetBridge）几乎都免费开源；而这个应用会调私有接口、
要管理员密码写 `/Library`，开源让人看得到它做了什么。

**协议**：`LICENSE` 是 MIT，加一段品牌保留，照 PWE Monitor 的写法。
- 代码可以随便用、改、再分发。
- PWE 的名字、翅膀标识（`Sources/LumenBarUI/Brand/BrandMark.swift`）和应用图标不在授权内。
- 别人分发自己的构建，必须换名字和图标。

**1.2.0 删掉了什么**：
- `LicenseStore.swift`、设置里的 Pro 一节、卡片菜单里的锁、`pwelumen://activate`、`pwelumenctl license`。
- `tools/`（`issue.sh`、`sign-license.swift`、邮件模板、`Licence Terms.txt`）。
- 磁盘映像里的「Licence Terms.txt」，换成 `LICENSE.txt`。
  原来条款里「两个软件无法撤销的操作」那一段，搬进了 `scripts/read-me-first.txt`。
- 测试机上旧版写下的 `licenseEmail` / `licenseKey` 设置项不再被读取，留着无害。

**支持与致谢**：应用里只有一个入口。
- 设置 › 关于 有「源代码」和「支持 PWE…」两个链接。
- 「支持 PWE…」打开 `https://pwestudio.site/support`。所有免费的 PWE 工具共用这一页（`Brand.support`）。
- 换收款渠道只改那一页，不用发新版。
- 应用里不弹窗、不计天数、不锁功能。这是定下的规矩，不是暂时没做。
- `.github/FUNDING.yml` 指向同一页。

**签名保险库**：`~/.pwe-lumenbar-signing/` 已删除（2026-10-14，Lee 授权）。
- 删前内容：签名私钥、只有表头的账本、空的 licenses 目录。本机没有找到别的副本。
- 后果：再也签不出 1.1.x 的 Pro 密钥。没有人持有过这种密钥，所以没有人受影响。

**仍然成立**：上不了 Mac App Store。原因是私有 API、不能沙盒、辅助功能事件拦截、
向 `/Library` 写管理员文件，每条都是拒绝项。只能直接分发。
正式版继续用 Lee 的 Developer ID 签名并公证。免费不等于不签名：签名让用户免去「应用已损坏」的警告，
更新后辅助功能授权也不会掉。

---

## 七、当前未决 / Open items

1. ~~**签名**~~ **已解决**：`build-app.sh` 与 `package.sh` 都用
   `Developer ID Application: Li Liu (2SQV3H5MH9)` 签名，钥匙串里有私钥，公证用
   `PWE_NOTARY` 这个 keychain profile。**开发构建也签**，因为 macOS 把辅助功能授权绑在
   代码签名哈希上 —— ad-hoc 每次重建都会静默作废它。现在签名跨构建稳定，授权不会再掉。
2. **媒体键接管仍未在真机验证**。死锁 bug 已修（回调本就在主线程，却又
   `DispatchQueue.main.sync` 等自己）。签名问题已经排除，现在只差**按一次 F1**。
   注意 M4 Max 那台目前接的是两台 Studio Display —— 它们的音量走 USB 音频端点，
   有音量控制，所以按 `AudioEngine.displayOwningOutput` 的规则**音量键会交还 macOS**；
   要测「接管」那一支，得接回那台 Philips。
3. **Ultra 芯片未测** —— M1 与 M4 Max 全绿，中间几代同一套接口，所以「全部 M 系列」这个说法成立；
   Ultra 唯一的差别是能驱动更多屏，而多屏路径本身是通用的（两屏已实测）。真接到一台 Ultra 上，
   `pwelumenctl compat` 五秒就能自证。

4. **DDC 多通道配对仍未测** —— 两条通道的绑定与隔离已经在 M4 Max + 两台 Studio Display 上跑过，
   但两端都不应答 VCP。真正没验证的是「两台**第三方**显示器同时收发 DDC」，需要两台非 Apple 屏。
5. **`Colorimetry` / `PixelEncoding` 枚举含义未知**。IORegistry 以裸整数暴露，无公开文档。当前只报告能确定的（RGB=0、位深、动态范围），其余按原始值展示 —— **不要凭猜测给它们贴标签**。
6. ~~定价、产品页~~ **已取消定价**：1.2.0 起免费开源，见 §六。
7. **界面图**：从 1.3.0 起，文档和站点里的界面图由 `scripts/docs-figures.py` 画，用的是 App 自己的视图和真的控件。
   改了界面就运行它，再运行 `scripts/docs-en-figures.py`（两张手绘示意图的英文版）和 `scripts/site-figures.py`（复制到工具站）。
   开发时看一眼：`swift run pwelumenshots --ui <文件夹> [panel|settings-general|…]`，中英、深浅各一张。
   原理：视图放进屏幕外的窗口，用 `cacheDisplay` 画自己，不需要录屏权限。`ImageRenderer` 画不出 AppKit 控件，不要换回去。
8. **1.1.2 熄屏加固里没在真机上跑过的部分**（本机是合盖的 M4 Max + 两台 Studio Display）：
   - 「接外接屏时自动收起内建屏」和那两条一次性建议 —— 需要内建屏在线，合盖测不了；
   - 「剩下的屏背光是 DDC 关的」那条守卫 —— Studio Display 不响应 DDC，只有单元测试覆盖；
   - 被软断开的屏**重启后**是否还熄着 —— 没有重启这台机器来验证；
   - 面板里收起行的样子 —— 由用户肉眼确认，我没有截到图。
   睡眠中点亮失败只复现过一次（空闲进入的显示器睡眠）；`pmset displaysleepnow` 触发的睡眠下点亮是成功的。
9. **GitHub Sponsors 已经写进 `.github/FUNDING.yml`**（2026-12-29 核对）。支持页上的按钮归「PWE Tools AI 设计」会话。
   - 改支持页前先读 `site/README.md`：页头、页脚由工具站的 `chrome.py` 生成，标记里面的内容不能手改。
   - 应用里不用改：它只链到支持页。

10. **Sparkle 自动更新：1.2.2 已发布（2026-11-28）**。之后每一版都要给 DMG 签 Sparkle 签名，把 edSignature、length、build 交给工具站会话。
    共用做法在 `07 TOOLS/AUTO-UPDATE.md`，规矩在 `07 TOOLS/HANDOFF.md` §0 第 12 条。本仓库改了这些：
    - `LumenBarUI/Updater.swift`：Sparkle 的 `SPUUpdater`，定时检查不抢焦点，找到的版本显示在 ⋯ 菜单和设置里。
      只有编译条件 `LUMEN_SPARKLE` 在时才链接 Sparkle；`swift test` 和截图工具编出的是一个永远不检查的空壳。
    - `LumenBarCore/UpdateFeed.swift`：更新清单地址、测试用的 `PWE_UPDATE_FEED`（只认 https 或 127.0.0.1 的 http）、旧开关的一次性迁移。
      旧开关开着的人：打开 Sparkle 的检查，但不自动下载，下次有新版时由 Sparkle 的窗口问。旧的三个键迁移后删掉。
    - 删了 `UpdateCheck.swift` 和它的测试；`check-shared-sources.py` 的 `COPIES` 删了 Lumen 一行。
    - `pwelumenctl updatecheck` 改成读 App 自己的 Info.plist，核对清单地址、公钥、签名要求、不发系统信息、默认关闭。要运行 App 里面那份。
    - `scripts/build-app.sh`：用 `../sparkle-deps.sh` 取 Sparkle，只给 App 链接，嵌进 `Contents/Frameworks`（去掉头文件、模块和 XPC 服务），写 Info.plist 的八个键，由内向外签名；
      App 没链接 Sparkle、或 `pwelumenctl` 链接了 Sparkle，都会让构建失败。
    - `scripts/package.sh`：ship-check 用 `scripts/ship-check.profile`（5 个 Mach-O，允许 `127.0.0.1`）；公证后用 `sign_update --account pwe-tools` 给 DMG 签名，打印要交给工具站的三个值。
    - 设置里的说明、`Read Me First`、两份指南都改成「自动下载并安装，默认关闭，请求里带 App 名、版本号和系统语言」（2026-11-28 实测 1.2.2 的请求头：User-Agent `PWE Lumen Bar/1.2.2 Sparkle/2.9.6`、`Accept-Language: en-AU,en;q=0.9`，另有 Accept、Accept-Encoding、Connection）。
    端到端测试（2026-11-28，本机，测完已复原）：
    - 1.2.2 候选包：`package.sh --notarize` 通过，App 和 DMG 都公证并钉好票据，ship-check 通过（5 个 Mach-O）。
    - 本机起 127.0.0.1 的签名清单，开一份 1.2.1 构建：启动后约 1 秒找到 1.2.2 并下载，退出后约 4 秒装好。
      装好的那份：`spctl` 为 `Notarized Developer ID`，`stapler validate` 通过，主程序和候选包逐字节相同。
    - 改动过的清单（签名不再匹配）：报 `SUSparkleErrorDomain 1000`，没有下载，版本仍是 1.2.1。
    - 测试改过的 `com.pwegroup.pwelumenbar` 里的 `SU*` 键已全部删掉；本机装的 1.2.1 已重新打开。
    发布（2026-11-28）：tag `v1.2.2` → 1ff8fb5，GitHub release 带 DMG 和 SHA256SUMS，工具站部署 59a10972。
    DMG sha256 `42cee6c5…5983`，2505268 字节；GitHub、线上两份逐字节相同。
    线上实测：一个 1.2.1 构建读线上清单，0.15 秒找到 1.2.2，下载后退出，约 2 秒装好；装好的那份公证有效，主程序与线上 DMG 相同。
    已装 1.2.1 及更早版本的人，要手动下载一次 1.2.2；从 1.2.2 起才自动更新。

11. **1.3.0（2026-12-31）**：修复和界面一起发。修复来自分支 `claude/fixes-2026-12-29-x3jiv1`，逐项编号和当时的验收表在那条分支的
    `docs/HANDOFF-fixes-2026-12-29.md`。Lee 2026-12-31 定：不做真机验收，直接发。
    行为变了的：
    - 只剩虚拟屏或 AirPlay 屏时，拒绝熄掉最后一块真的屏。想改回来：`PowerEngine.swift` 的 `case .onlyVirtual` 改成 `break`。
    - 场景改了分辨率或方向时，问一次，15 秒不回答就还原。想改回来：`applyPreset` 里去掉那次提问，直接 `keepPreset()`。
    - 没有真的屏亮着时，自动点亮熄着的屏。DDC 断过电又回来的显示器，由 `DarkMonitors` 判断它算亮还是算黑。
    - 面板底部的 ⋯ 里不再有语言、记忆、收起、快捷键、登录项这五个开关，只在设置里有。
    **没有在真机上验证的**：拔掉外接屏后自动点亮内建屏；显示器待机时怎么回答 D6；带竖屏的场景；从 SSH 里点亮屏；两台非 Apple 屏的 DDC 配对。
    发布（2026-12-31）：tag `v1.3.0` → 147cdf2，GitHub release 带 DMG 和 SHA256SUMS，工具站部署 6b22be7a。
    DMG sha256 `3bab669a…894a`，2763155 字节；GitHub、线上两份逐字节相同。
    线上实测：1.2.2 读线上清单，0.2 秒内找到 1.3.0，自动下载，退出后约 2 秒装好；装好的那份公证有效，主程序与发布的相同。
    `v1.3.0` 这个标签用旧版 Swift 编译器（GitHub 的 macos-15）构建会报错，`main` 从 1ba721d 起修好；安装包不受影响。
    2026-12-16 外部审查提的三条已核实并修好：场景没有 15 秒还原、`set-mode --revert` 的试用被存成永久设置、两台同型号屏都写到第一块。

---

## 八、诊断 / Diagnostics

app 与 CLI 共写 `~/Library/Logs/PWE Lumen Bar/pwelumenbar.log`（统一日志对 ad-hoc 签名的菜单栏应用不可靠，这是备用通道）。

```bash
pwelumenctl log 50          # 最近 50 行，两个进程共用
pwelumenctl diag            # 每块屏走哪条通道
pwelumenctl details 2       # 完整信息：物理尺寸、PPI、HDR、色彩空间、EDID
pwelumenctl caps 2          # 显示器自报的 DDC capabilities
pwelumenctl hidpi 2 show    # 预览强制 HiDPI 会写什么（不安装）
```

---

## 九、安全约定 / Safety rules to preserve

改动时请守住这几条，它们都是事故换来的：

- 改分辨率、改方向 → **必须走 15 秒确认回滚**；被新操作顶掉时要**回滚**，不能静默丢弃。
  - 回滚回到**第一次改之前**的样子：一块屏在确认之前只记一份原样（`UnconfirmedChange`），连改几次也不换。
  - 退出 app 时没确认的改动也要回滚（`revertUnconfirmedForQuit`）。
- 会让显示器脱离系统的操作（DDC 断电、切换输入源）→ **必须先确认**，并说明只能靠物理按键恢复。
- 「熄屏」→ 走软断开，永远可逆；被熄的屏**必须写进 `OffDisplayStore`**，否则它离开在线列表后就再也开不回来。
  - 只在**看到它回来之后**删记录（`turnBackOn` 观察在线列表），不信点亮调用的返回值。
  - 退出时点亮所有被熄的屏（`restoreDisplaysForQuit`，和 `restoreAllGamma()` 同一个理由）；没亮回来的记录保留，下次启动接着显示。
  - 熄之前必须还剩一块**亮着的**屏：镜像屏不算，背光被 DDC 关掉的不算（拒绝一次并说明，然后信任用户）。
  - 熄掉光标所在的屏 → 在剩下那块屏上弹 15 秒回退；Esc / ⌘. / 超时都点亮，**回车不等于保留**。
  - 剩下的屏里没有一块真的亮着的屏时，**自动点亮**熄着的屏（`LastScreenGuard`）。虚拟屏、AirPlay 屏、镜像屏、断了电的屏都不算亮着。看到它回来为止，间隔从 1 秒拉长到 30 秒。
- 软件调光下限 0.08，**硬件通道不设下限**（0 是面板最低背光，仍可读）。
- 退出时必须 `restoreAllGamma()` —— gamma 修改是进程外生效的。

---

## 音量键：为什么它不看光标 / Volume keys follow the audio, not the pointer

亮度是显示器的属性，音量是**输出设备**的属性。按「调光标所在那块屏」处理音量键，会在戴 AirPods、用 AirPlay、或声音走内建扬声器时，去调一台你根本听不到的显示器扬声器 —— HUD 动了，声音没变。

规则（`AudioEngine.displayOwningOutput` 是唯一判据）：

- 当前系统输出 **正是某台外接显示器自己的音频端点** → PWE Lumen Bar 接管音量/静音键。
- 其余一切（蓝牙、AirPlay、内建扬声器、USB 声卡、聚合设备）→ **原样交还 macOS**，让系统去调真正在发声的设备，保留原生 HUD 与反馈音。
- 亮度键不受影响，仍然跟光标走。

接管那一支不是锦上添花：DisplayPort 音频端点常常**不暴露任何音量控制**（Philips 27B1U3900 实测 `vmvc`/`VolumeScalar`/`Mute` 全部不存在），系统音量键按下毫无反应，而 DDC VCP `0x62` 可用。所以接管的正是系统做不到的那一档；按键被吃掉后系统不会再播反馈音，`playVolumeFeedback()` 自己补上（尊重 `com.apple.sound.beep.feedback`）。

PWE Lumen Bar 自己的 `⌃⌥←→` 保持按光标走 —— 那是它字面的含义，预设一台显示器的音量再切过去是真实需求 —— 但 OSD 第二行会写出声音实际在哪里，不假装你听得到。菜单卡片同理。

`AudioEngine.startWatchingDefaultOutput()` 监听默认输出变化，切到 AirPods 时刷新的是路由，**不重跑 DDC 探测**。

**实测**：把系统输出切到 Philips → `pwelumenctl audio` 报「接管」；切回内建扬声器 → 报「交还 macOS」。真实按键仍未验证（辅助功能授权受 ad-hoc 签名影响）。

---

## 系统版本：怎么在没有那台机器的情况下负责任 / Claiming version support you cannot test

包按 **macOS 14.0** 编译（`Package.swift` 的 `.macOS(.v14)`），bundle 声明 **26.0**。这不是矛盾，是分工：低地板让任何高于 14 的 API 在**编译期**就被挡住（代码里没有一个 `#available`，这条不变量是被编译器保证的），声明的地板是实际推理过的最老系统。

**2026-09-01 起，声明的那个地板不再只是推理**：M4 Max 那台跑的就是 macOS 26.6.2，16 项自检全绿。

会随系统变的全是私有接口，一律 `dlsym` 运行时解析。因此支持性不靠版本号断言，靠自检：

- `Platform.compatibilityReport()` —— 13 个私有符号 + 芯片 + 系统版本 + CGS 结构体布局。
- `pwelumenctl compat` 打印它；设置 › 系统显示同一份。
- CGS 模式表的布局**自校验**：结构体第 184 字节存着自己的长度，读回来不是 212 就说明 Apple 动过，`CGSModeTable` 直接退回公开 API 并把**实际读到的值**写进日志 —— 这是在一台你没有的机器上唯一有用的那个数字。

Intel：`IOAVService` 不存在，首次启动弹一次说明（`intelWarningShown`），之后不再打扰。

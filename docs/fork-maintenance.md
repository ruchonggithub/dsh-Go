# 本 fork 维护：同步上游、合并魔改分支、验证与发版

本仓库是 [ruchonggithub/dsh-Go](https://github.com/ruchonggithub/dsh-Go)（`origin`），
上游是 [ccch1mneyyy/dsh-go](https://github.com/ccch1mneyyy/dsh-go)（`upstream`）。
魔改分支是 **`local`**（默认分支），保留不删；`upstream` 只镜像上游 `main`，不承载 fork 改动，也不往上游推。
当前基线：上游 `9a2c6fe1f`（2.3.3），fork `2.3.3-6`。

本文写给换一台电脑后的维护者/AI：按这里的顺序可以重复做
「拉上游 → 合并到 fork 分支 → 解冲突 → 验证 → 升版本 → 长期签名打包 → 发布」。
发版约定、签名和证书细则另见 [release.md](release.md) 的「本 fork 的发版约定」
「本 fork 的长期签名」「自建 DSH Remote 服务器的 HTTPS 证书」三节；仓库规则见 `AGENTS.md`。

## 1. 拉取上游并合并

```bash
cd <repo>
git status --short                 # 必须干净
git switch local
git tag "backup-before-upstream-$(date +%Y%m%d)"   # 记录合并前状态

git remote add upstream https://github.com/ccch1mneyyy/dsh-Go.git 2>/dev/null || true
git fetch upstream main
# 直连 GitHub 经常很慢/挂；可用镜像：
# git fetch --no-tags "https://gh-proxy.com/https://github.com/ccch1mneyyy/dsh-Go" \
#   "+refs/heads/main:refs/remotes/upstream/main"

git log --oneline HEAD..upstream/main
git diff --stat HEAD...upstream/main
git merge upstream/main --no-edit
```

冲突时用 `git status` 看清单，逐个文件读双方内容后手工合并，**不要整文件取 theirs/ours 或 `-X theirs`**：
通常以上游的新结构为底，再把本 fork 的行为嵌回去。解决后显式
`git add <path>`，再 `git commit`（保留合并提交）。放弃本次合并用 `git merge --abort`。

上一次 2.0.0 合并的 10 个冲突文件（供预判，不代表每次都会冲）：

```
app/lib/app.dart
app/lib/state/app_info.dart
app/lib/ui/remote/host_switcher.dart
app/lib/ui/settings/quick_panel_items_sheet.dart
app/lib/ui/settings/settings_screen.dart
app/lib/ui/shell/home_shell.dart
app/lib/ui/shell/root_gate.dart
app/lib/ui/web/dsh_web_launcher.dart
app/lib/ui/web/web_home.dart
app/pubspec.yaml
```

合并后查看 fork 相对上游还剩哪些差异，并对照下一节逐项确认：

```bash
git diff --name-only upstream/main HEAD | head -120
git log --oneline --first-parent upstream/main..HEAD
```

## 2. 必须保留的魔改（合并时逐项检查）

完整真源是 `git diff upstream/main HEAD`；下面按主题列出上次 2.0.0 合并后确认过的落点。
上游改了同名的文件时，优先保留这些行为，哪怕代码形态需要重写。

### 2.1 DSH Remote 多账号 / 多服务器

- 一个服务器可存多个账号、凭据按账号隔离、切换账号会重新连接对应主机；
  `app/lib/state/hosts_state.dart`（`relayScopedBackendProvider`、`accountKey`、`relaySelectionProvider` 等）、
  `app/lib/state/relay_server_entry.dart`。
- 远程主机页：`app/lib/ui/remote/remote_screen.dart`（登录卡片要有「添加服务器」入口，即便没选服务器；
  有账号时要有「重新登录 / 自建服务器邮箱登录」等入口）、`relay_login_sheet.dart`、`host_switcher.dart`。
- `packages/dsh_remote/lib/src/account/remote_account.dart`、`server_api.dart` 里的 fork 改动
  （账号作用域、HTTP 支持等）也要保留。
- 相关测试：`app/test/remote/relay_account_switch_test.dart`、`relay_saved_accounts_ui_test.dart`、
  `relay_servers_test.dart`、`remote_account_switch_ui_test.dart`、`relay_backend_test.dart` 等。

### 2.2 local DSH 开关（本机引擎默认关闭）

`app/lib/state/settings_state.dart`（`localDshEnabled` 默认 false）、
`settings_screen.dart`（`settings-local-dsh` 开关、`hasHost` 分支）、
`settings/index/settings_pages.dart`、`settings/search/settings_search_page.dart`、
`state/quick_panel_state.dart`（`visibleQuickPanelProvider`）、
`runtime/runtime_state.dart`、`state/connection_state.dart`、`ui/remote/host_switcher.dart`、
`ui/web/dsh_web_launcher.dart`、`ui/shell/home_shell.dart`、`ui/onboarding/local_install.dart`、
`ui/safe_mode/safe_mode_notice_listener.dart`、`ui/settings/diagnostics_page.dart` 等。
关闭它时隐藏本机入口/本机相关设置，已存的选择不改写。

### 2.3 更新通道、链接与版本

- `app/lib/state/app_info.dart`：`repository = 'ruchonggithub/dsh-Go'`、
  `upstreamRepository = 'ccch1mneyyy/dsh-go'`、`forkAuthor` 等 fork 字段。
- `app/lib/update/update_config.dart`：`updateRepo = AppInfo.repository`；
  fork 默认关闭官方下载源/Beta/加速镜像（通过 `projectUpdateHostsEnabled`）。
- `app/lib/links/removed_links.dart`：`forumEnabled = false`、`workshopEnabled = false`、
  `projectUpdateHostsEnabled = false`、`hostedRelayServerEnabled = false`、`usageStatsEnabled = true`。
- 不内置默认托管服务器：`hostedRelayServerEnabled` 为 false 时 `hosts_state.dart` /
  `relay_server_entry.dart` 不给默认服务器。
- `app/lib/state/community_state.dart` 的 feed 源用上游仓库地址，别改回 `updateRepo`。
- 更新测试与 fixture：`app/test/update/*`、`tooling/release_assets.py`、`runtime/build-runtime.sh`。

### 2.4 fork 关于页与署名

`app/lib/state/app_info.dart`（`forkAuthor`、`repository` 等）、
`app/lib/ui/settings/about_page.dart`、`app/lib/ui/settings/index/spots.dart`
（`forkRepository`、`forkAuthor`、`localDsh` 等 fork spot）、
l10n 的 `hubAboutForkRepository` / `hubAboutForkAuthor` / `hubAboutForkDescription` /
`hubAboutAcknowledgements` 等条目。

### 2.5 自签服务端证书信任（HTTPS）

- `app/lib/remote/relay/relay_server_trust.dart`：内嵌 `app.home.ruchong.icu` 的自签证书 PEM，
  按精确 DER 固定；只接受这一张证书。
- `app/lib/remote/relay/dsh_remote_backend.dart` 创建 `remote.RemoteAccount` 时必须把
  `httpClient: trustedRelayHttpClient` 和 `socketConnector: connectTrustedRelaySocket` 传进去
  （以及多账号的 `accountKey`）。否则 dart:io 的 HTTPS/WebSocket 会不认自签证书。
- `app/android/app/src/main/res/raw/dsh_local_ca.crt`、`res/xml/network_security_config.xml`
  （`app.home.ruchong.icu`、`home.ruchong.icu`）。
- 测试：`app/test/remote/relay_server_trust_test.dart`。
- 证书 SHA-256：`16CB23C6856694C4A2C894286E64BCF249EB1A28CFF58702E1693CDFEDA48CA8`；
  服务器换证书时要同步换 PEM 与 raw 文件再重编。

### 2.6 构建环境

- `app/android/gradle/wrapper/gradle-wrapper.properties` 在当前这台机器指向本地
  `D:\work\workspace\ruchong\ai\dsh\dsh-go-build\cache\gradle-9.3.1-all.zip`（上游腾讯镜像在本机截断）。**换机后要改成新机器有效的
  Gradle 9.3.1 地址**，否则构建会卡在 wrapper 下载。
- 长期签名与 build 脚本的文档见 `docs/release.md`；密钥库本身在 git 外（见第 5 节）。

### 2.7 不要恢复「生产力模式」

该开关已经按用户要求移除（2026-12）：只用官方精简模式（设置 › 界面 › 精简模式）。
不要重新引入 `app/lib/state/entertainment_state.dart`、`entertainmentEnabledProvider`、
`slimModePrefsProvider`、`settings-productivity`、`searchKwProductivity` 等。
`app/lib/state/slim_mode_state.dart` 保持上游版本；`slimModeProvider` 是唯一的 slim 状态。

### 2.8 更新安装路线：其他本机安装器

- `app/lib/update/privileged_installer.dart`：`UpdateInstallRoute.otherInstaller` 是前端安装路线，不是特权 backend；`isPrivileged` 只包含 shizuku / adb / root，`parse` 也不接受它。
- `app/lib/state/update_state.dart`：`install()` 对这条路线仍先校验 SHA-256、包名、签名和版本，再调用 `UpdateInstaller.openWithOtherInstaller`；不要求 DSH Go 自己的「安装未知应用」权限，不读写特权自更新 journal，失败保留 APK，返回后停在就绪态。
- `app/android/.../update/UpdatePlugin.kt`：用 FileProvider content URI + `Intent.ACTION_VIEW`（`application/vnd.android.package-archive`）+ `FLAG_GRANT_READ_URI_PERMISSION`，经 `Intent.createChooser` 让用户选本机安装器或文件管理器；不指定第三方应用。
- `app/lib/ui/update/update_sheet.dart`：安装路线新增「其他本机安装器」，主按钮「用其他安装器安装」；打开失败提示「没能打开其他安装器」，可重试、切换系统安装器或导出。

### 2.9 子智能体模型查看与切换

- `packages/dsh_client/lib/src/agents_api.dart`：`selectSubagentModel` 走 `subagents/selectModelByUser`，请求只带 `childSessionId`、`provider`、`model` 和可选的 `reasoningEffort`，并读取确认持久化的 `selected` 回执；一次性子代理在客户端直接拒绝，不发 RPC，也不回退到普通的 `session/selectModel`。
- `app/lib/state/chat_state.dart`：已登记子代理路由的子会话切换模型时使用上述接口，普通会话保持原路径；子代理切换不修改全局默认模型。`subagent/model-selection-unconfirmed` 的结果可能已经生效，界面保留尝试的选择并提示查看当前模型，不能伪装成已回滚；其他明确拒绝恢复旧值。
- `app/lib/state/agents_state.dart` + `app/lib/ui/agents/subagent_model_button.dart`：谱系节点读取会话投影 `nextModel` 并在行下显示模型/已确认的思考深度。可继续（continuable）子代理点击后复用现有模型选择器，确认回执后更新并刷新会话；一次性或外部子代理只读。
- `app/lib/ui/chat/chat_screen.dart`：可继续子智能体的手机会话底栏恢复模型胶囊，一次性子代理隐藏切换入口；宽屏顶栏的模型胶囊同样接入正确路由。
- 内置 DSH 0.3.0-rc.2 已有该端点，远程插件 0.6.11+ 也转发它；无需升级运行时或改原生桥。旧主机缺少端点时保持原错误，不猜测或改用其他模型接口。
- `packages/dsh_remote/lib/src/carrier/remote_endpoints.dart`：`subagents/selectModelByUser` 必须同时存在于 `harnessRemoteAllowlist`，否则 `RemoteTunnelCarrier._call` 会在发请求前返回本地 `METHOD_NOT_ALLOWED`（文案为 not available over ds-harness-remote）。发版前用 `relocated_endpoints_test.dart` 核对该写端点确实跨过远程通道并保留请求参数。

### 2.10 根会话的团队成员开关

- `app/lib/ui/agents/team_mode_switch.dart` + `app/lib/ui/chat/model_sheet.dart`：根会话的模型与推理弹层提供「使用团队成员」开关；仅根会话且 `agentTeam` 投影存在时显示（`enabled=false` 也显示），子会话隐藏。冷会话不依赖 `session/list` 的投影提示，由 `teamProvider` 按需读取 `session/projections` 并跟随 `session/control` 回显保存值，不做乐观翻转。
- `app/lib/state/agents_state.dart`：会话模式走 `agentTeams/setEnabled {agentId, enabled}`；关闭前按当前投影的 `modelSelection.lastUsed` 判断是否有过模型请求，有则先确认；无法读取请求历史时不切换。会话成功后通过 `settings/describe` 的 revision 调用 `settings/mutate` 保存 `agent-team` 的 `defaultEnabled`，只影响新会话。当前会话已切换但默认值保存失败时保留会话状态并单独提示，不回滚。
- `app/lib/ui/chat/chat_screen.dart` + `app/lib/ui/session/conversation_overview.dart`：模型弹层传入打开时所属会话 id，切换和确认针对该根会话；其他非会话模型选择入口不显示团队开关。远程插件 0.6.13 已放行 `agentTeams/setEnabled` 与 `settings/mutate`，无需改远程白名单或内置运行时。

### 2.11 会话长按菜单：复制 Session ID 与分叉

- `app/lib/ui/shell/sessions_drawer.dart`：会话长按菜单在「重命名」下新增「分叉会话」，随后是「复制 Session ID」。复制直接写入当前行的 `sessionId` 并提示已复制，不发 RPC；分叉沿用桌面版的行菜单语义：不改变当前选择，成功刷新列表并提示「已创建分叉会话」，失败保留原状态并在 Snackbar 显示原因及原始错误。
- `packages/dsh_client/lib/src/messages_api.dart`：`forkLatest` 调用 `session/fork` 且省略 `atSeq`，由 Host 取最近已完成轮次（运行中的新轮次和排队输入不会带入），并自动挂到源会话所属工作区；请求沿用 Host 默认迁移策略，以兼容旧主机。子会话标题按源会话的 durable title 递增 `(n)`，从当前会话列表收集已占用标题并跳过冲突；没有可继承标题时保留自动命名。标题更新失败不否定已创建的子会话。
- 回归：`app/test/drawer/drawer_flows_test.dart` 覆盖复制 ID、分叉不切换当前会话与拒绝保持；`packages/dsh_client/test/messages_api_test.dart` 覆盖省略 `atSeq`、标题编号避让和自动命名。`session/fork` 与 `session/rename` 均已在远程允许列表。

### 2.12 全量与增量一起发布

- 新版本必须同时发布全量 APK、匹配的 `.dshdelta` 增量补丁、`update.json` 和 `SHA256SUMS`；不要再用 `--delta-from 0`。发版时运行 `python tooling/release_assets.py --notes <说明> --delta-from 3`，本机没有 `gh` CLI 时可重复传 `--delta-apk dist/dsh-go-<旧版本>-arm64.apk`（脚本仍按 60% 上限筛选，并把补丁写进 `SHA256SUMS` 与 `update.json` 的 `patches.arm64`）。
- GitHub Release 必须上传 `SHA256SUMS` 中列出的全部文件；`update.json` 的 `patches.arm64` 每项要有 `from`（旧 APK 的 SHA-256）、`fromVersion`、`name`、`size`、`sha256`。发布后核对 `releases/latest/download/update.json`、对应补丁附件与公开镜像都能取到。旧客户端不认识 `patches` 会照常下全量包；补丁应用或校验失败时也会自动回退全量包。
- `2.3.3-5` 及之前的 fork 发布曾用 `--delta-from 0`，导致清单没有补丁；`v2.3.3-6` 已补发从 `2.3.3-3/4/5` 升上来的增量补丁。以后按本节执行。

## 3. 合并后的验证

```bash
cd app
flutter analyze --no-fatal-infos
```

如果报 `Building with plugins requires symlink support`，这是本机 Flutter 在插件列表刚变化
（升级依赖/改 pubspec 版本后第一次运行）时的已知现象：**再跑一次**即可，不用开 Windows 开发者模式。

跑相关测试（按改动面增减）：

```bash
flutter test \
  test/modes/slim_mode_test.dart test/modes/mode_switch_test.dart \
  test/remote/relay_server_trust_test.dart test/remote/relay_account_switch_test.dart \
  test/remote/relay_servers_test.dart test/remote/remote_account_switch_ui_test.dart \
  test/remote/relay_credit_test.dart \
  test/settings/about_page_test.dart test/settings/index/index_sync_test.dart \
  test/settings/search/settings_search_test.dart
```

已知既有失败（与本次改动无关，换机后也可能因环境不同）：
`local_dsh_switch_test.dart` 2 项、`settings_hub_geometry_test.dart` 1 项；
更大的 remote/settings 套件在合并上游前就有一批旧失败。要判断「是不是本次合并引入」，
用旧 commit 建临时 worktree 跑同一组测试对比（记得跑完 `git worktree remove --force`）：

```bash
git worktree add ../_base_check backup-before-upstream-2
cd ../_base_check/app && flutter pub get && flutter test <同样的文件>
```

文档/生成物：

```bash
# l10n：改 parts（*_zh.arb / *_en.arb）后跑生成器，不要手改 app/lib/l10n/gen
python3 app/tool/l10n_merge.py --check
python3 app/tool/l10n_merge.py
python3 tooling/check_docs_hygiene.py
```

本机没有系统 Python 时用打包的 `python.exe`
（`C:\Users\<用户>\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`）。
若改了 `docs/guide/`，另按 AGENTS 跑 `app/tool/guide_sync.py`。提交只暂存明确路径，
不要 `git add .`/`-A`；本仓库 Windows 工作区是 CRLF，脚本改文件时注意保留原行尾。

## 4. 升版本与打包

版本规则：`<上游版本>-<fork 内序号>`，例如 `2.0.0-4`。上游升版本后序号重置为 `-1`。
两处都要改，保持 `+1` 占位一致：

```text
app/pubspec.yaml                  version: 2.0.0-5+1
app/lib/state/app_info.dart       defaultValue: '2.0.0-5+1'
```

构建需要（换机时按实际位置改路径）：

- Flutter 3.47.7、JDK 17、Android SDK 36+、build-tools 36.0.0+ 与 NDK 28.2.13676358；本机根在 `D:\work\env\sdk`。
- 预先建好的 runtime bundle：`runtime/out/arm64-v8a/assets/runtime/manifest.json`
  （`runtime/out` 不在 git；没有就先按 `runtime/build-runtime.sh` 的说明构建）。
- 长期发布密钥：`<workspace>/dsh-go-build/signing/fork-release.jks` 与 `credentials.txt`
  （不在 git，必须从旧机器安全复制；指纹 `EB:64:4F:41:…:D4:4C:F0`，alias `dsh`）。
- `app/android/key.properties`（被 git 忽略），内容：

  ```properties
  storeFile=<绝对路径>/signing/fork-release.jks
  storePassword=<见 credentials.txt>
  keyAlias=dsh
  keyPassword=<见 credentials.txt>
  ```

- Windows 构建脚本：`<workspace>/dsh-go-build/build-apk-windows.ps1`（**不在 git 材料里**，
  从旧机器整个 `dsh-go-build` 目录带过来，或照它做等价的环境变量 + `flutter build` 调用）。
  它做三件事：缺 `key.properties`/keystore 直接报错；调用
  `flutter build apk --release --flavor arm64 --target-platform android-arm64 --build-name <ver>
  --build-number <yyyymmddhhmm> --dart-define=DSH_APP_VERSION=<ver>+<build>`
  （`build-number` 用 UTC+8 的 `年份-2026` 那套公式）；构建后用 `apksigner` 比对证书指纹。
- 构建：`powershell -ExecutionPolicy Bypass -File <workspace>\dsh-go-build\build-apk-windows.ps1 -SkipPubGet`
  （首次没有 pub 缓存就去掉 `-SkipPubGet`；若报 symlink support，再跑一次）。
- 产物：`app/build/app/outputs/flutter-apk/app-arm64-release.apk`。

验证（预期 versionName `2.0.0-5`、arm64、证书指纹为长期密钥）：

```bash
aapt2 dump badging <apk> | findstr /C:"package:" /C:"native-code"
apksigner verify --print-certs <apk>
```

同时核对包里的 `raw/dsh_local_ca` 是那张自签证书（SHA-256 `109ce0e9…a1793a7`）。
把 APK 复制到 `dsh-go-build/dist/DSHGo-<版本>-arm64.apk`，更新 `SHA256SUMS` 与
`README-交付说明.txt`（含签名/证书指纹、变更内容、测试结果）。

## 5. 推送与发布

代码与文档只有 push 之后，另一台电脑才拉得到：

```bash
git push origin local
# 发版时：打 tag（v+版本名），把它和更新产物一起发到 GitHub Release
git tag v2.0.0-5 <commit>
git push origin v2.0.0-5
```

按 `docs/release.md` 的「本 fork 的发版约定」：GitHub Release 用 `v<版本名>` 标签，设 Latest，
上传按约定的 `dsh-go-<版本>-arm64.apk`、`update.json`、`SHA256SUMS`（三者缺一不可；
`update.json` 由 `tooling/release_assets.py` 生成，不要手写）。只在分支上 push 不会让 App 收到更新。

换机前先确认目标版本已经 push、已发 GitHub Release（`releases/latest` 指向它），否则另一台电脑 clone 到的还是旧代码。

## 6. 换机后 git 里拿不到、必须另外带的东西

| 东西 | 位置（旧机器） | 说明 |
|---|---|---|
| 长期签名密钥库 + 口令 | `dsh-go-build/signing/fork-release.jks`、`credentials.txt` | **绝不入 git**；用加密/离线方式转交。丢了就只能卸载重装，不能覆盖升级 |
| Windows 构建脚本 | `dsh-go-build/build-apk-windows.ps1` | 不在 git；里面的绝对路径要按新机器改 |
| 本机 `key.properties` | `dsh-go/app/android/key.properties` | git 忽略；按第 4 节重建 |
| runtime bundle | `dsh-go/runtime/out/arm64-v8a/…` | git 忽略；没有就用 `runtime/build-runtime.sh` 重建 |
| SDK / Flutter / JDK / Gradle 缓存 | 旧机器 `F:\work\env\sdk`、`dsh-go-build/cache` | 按新机器路径重装，并改 wrapper 的 `distributionUrl` |
| 交付物 | `dsh-go-build/dist/` | 可由源码重编；或整夹复制 |

只 clone GitHub 仓库 + 一个 AI 还不够：它还需要上面这些**非 git 文件**（尤其是长期签名密钥），
以及一份能用的 Flutter/JDK/Android SDK 环境。拿到之后，按本文 1→4 节即可完整重复本轮做的事。

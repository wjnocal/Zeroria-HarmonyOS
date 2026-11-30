# NovelReader HarmonyOS 项目交接

这份文档为接手项目的 Antigravity 提供代码库入口、当前状态和协作约定。开始改动前请先阅读本文和根目录 `README.md`。

## 仓库与版本

- HarmonyOS 仓库：<https://github.com/wjnocal/NovelReader-HarmonyOS>
- Android 参考项目：<https://github.com/wjnocal/NovelReader>
- 默认分支：`main`
- 最近正式发布：`v1.2.5`，Release 名称为 `NovelReader HarmonyOS v1.2.5`
- 应用版本：`1.2.5`，`versionCode 1020500`
- Bundle Name：`com.wjnocal.novelreader`
- 当前主线代码与 `v1.2.5` 标签相同。新修复可以继续在 `main` 本地开发；发布新版本前必须先把版本号、Release 名称和完整更新文案交给用户审核，获得明确同意后才能发布。

## 项目概览

原生 HarmonyOS 手机/平板阅读器，使用 ArkTS、ArkUI 和 Stage 模型。最低兼容 API 23，工程目标 API 26；API 26 设备使用华为官方 `uiMaterial.ImmersiveMaterial` 与悬浮式 `Tabs.barFloatingStyle`。新版沉浸光感要求设备运行 HarmonyOS 7.0 或更高版本，并且系统支持该材质；旧版本保留 HDS/普通控件兼容路径。

主要能力：

- TXT/EPUB 本地导入、章节解析、滚动阅读和分页阅读。
- 书架、阅读统计、阅读主题、目录、书签、笔记和文字标记。
- 多书源在线搜索、同名结果聚合、来源选择、TXT/EPUB 下载和后台下载。
- 内置浏览器、网页内容提取和跨页/跨章在线阅读。
- WebDAV 同步、备份和恢复。
- 系统深色模式、手机/平板/横屏布局及刘海安全区适配。

## 重要代码入口

- `entry/src/main/ets/pages/Index.ets`：书架、主页、本地阅读器和阅读控件；最近的导航、目录定位及阅读设置面板改动也在此处。
- `entry/src/main/ets/components/ReaderControlMaterial.ets`：官方沉浸光感对象的能力探测、构造与旧系统保护。
- `entry/src/main/ets/pages/OnlineSearch.ets`、`Browser.ets`、`OnlineReader.ets`：在线搜索、内置浏览器和网页阅读。
- `entry/src/main/ets/data/OnlineBookService.ets`、`OnlineDownloadManager.ets`、`OnlineChapterCache.ets`：书源搜索、并发下载、续传与章节缓存。
- `entry/src/main/ets/data/OnlineRuleAdapter.ets`、`OnlinePageExtractor.ets`、`SimpleHtml.ets`：书源规则、网页分页和正文解析。
- `entry/src/main/ets/data/LibraryStore.ets`、`WebDavSyncService.ets`、`BackupService.ets`：本地书库、WebDAV 和备份。
- `entry/src/main/ets/parser/`：TXT、EPUB 解析与导入。
- `entry/src/main/resources/rawfile/online_sources.json`：内置书源规则。
- `README.md`：完整功能说明、开发和验证方式。
- `docs/android-sync-2026-10-11.md`：Android 3.300 同步背景、搜书和下载实现记录。
- `docs/release-v1.2.5.md`：当前正式版 Release 文案。

## 本地开发环境

- DevEco Studio：`26.0.0.851`
- HarmonyOS SDK：`26.0.0` / API 26
- 最低兼容版本：`6.1.0 (API 23)`
- 本机 SDK 根目录：`F:\devecostudio-windows-26.0.0.851\DevEco Studio\sdk`
- 本机 Hvigor：`F:\devecostudio-windows-26.0.0.851\DevEco Studio\tools\hvigor\bin\hvigorw.bat`
- 构建所需 `DEVECO_SDK_HOME` 指向上述 SDK 根目录。

`build-profile.json5` 含本机签名配置。它已被 Git 的 `skip-worktree` 标记隐藏，以防止提交个人签名资料；用户升级本机 SDK 时，此文件的目标 API 可能高于 Git 跟踪版本。不要强制加入或提交签名字段。公开目标 API 应通过安全的单文件补丁更新。

构建示例：

```powershell
$env:DEVECO_SDK_HOME = 'F:\devecostudio-windows-26.0.0.851\DevEco Studio\sdk'
& 'F:\devecostudio-windows-26.0.0.851\DevEco Studio\tools\hvigor\bin\hvigorw.bat' assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
```

常用检查脚本：

```text
scripts/test-color-mode.cjs
scripts/test-bottom-navigation.cjs
scripts/test-reader-navigation.cjs
scripts/test-reader-top-controls.cjs
scripts/test-online-download.cjs
```

下载集成测试会启动本机 HTTP 模拟书源，执行环境需允许本地回环连接，并能加载 TypeScript。Hvigor 的 `test` 和 `assembleHap` 最好串行运行，因为它们可能共用源映射产物。

## 最近功能修复与行为约定

当前本地工作区里有尚未提交的 `Index.ets` 与 `scripts/test-reader-navigation.cjs` 改动，请保留并先理解，不要重置或覆盖。这组改动解决：

1. 阅读底栏是动作栏，四个原生材质按钮各自绑定目录、书签、标记提示和设置动作；不要用 `Tabs.onTabBarClick` / 选中索引代替按钮自身动作。
2. 目录与设置互斥，旧的关闭动画不能覆盖刚打开的面板。
3. 打开目录用当前 `chapterIndex` 初始化章节列表，不从第一章开始；再次从书签/笔记切回目录也会回到当前章节。
4. 点击阅读设置面板之外的区域会保存并关闭设置。遮罩在关闭动画完成之前继续拦截输入；不得让这次点击穿透到正文触发翻页或菜单。
5. 设置、目录或笔记面板显示时，正文触摸应被拦截；打开设置会清理已追踪的翻页手势。

修改上述交互时请保留本地未提交改动，并在对应的 `scripts/test-reader-navigation.cjs` 增加或更新回归测试。最近一次已完成签名构建和本地脚本检查；若代码再次变化，需重新验证并让用户真机覆盖安装确认。当前没有承诺这些本地改动已经合并进 `main` 或上传到 GitHub。

## 协作与发布规则

- 用户明确要求：发布前先审核。每次准备发布，先整理并展示版本号、Release 名称、更新文案和设备要求，等用户明确同意后才能发布 Release。
- 用户此前说过发布前同步 README；按具体任务更新 README 和 Release 文案。
- 没有明确授权时，不推送代码、不开新 Release、不替用户发布安装包。
- 优先参考同仓库历史提交与 Android 项目现有实现，不要无必要地替换华为官方沉浸光感为自定义模糊或渐变。
- 修改之前先检查 `git status`；工作区已有改动属于用户/当前任务，务必保留。
- 不要打印或提交本机证书、密码、令牌、完整签名配置或用户数据。

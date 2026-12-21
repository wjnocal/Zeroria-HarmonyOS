<p align="center">
  <img src="AppScope/resources/base/media/background.png" alt="Zeroria 应用图标" width="88">
</p>
<h1 align="center">Zeroria · HarmonyOS</h1>
<p align="center">在鸿蒙手机和平板上读 TXT 和 EPUB，换一台设备也能接着读。</p>
<p align="center">
  <a href="https://github.com/wjnocal/Zeroria-HarmonyOS/releases">历史版本</a> · <a href="#快速开始">快速开始</a> · <a href="#编译与安装">编译与安装</a> · <a href="#跨端同步与备份">同步与备份</a> · <a href="README.en.md">English</a>
</p>

Zeroria 是用 ArkTS 和 ArkUI 编写的原生鸿蒙阅读器。导入书籍就能离线阅读，不必注册账号。想找下一本书时，可以在「广场」浏览起点和番茄的公开榜单，再带着书名到「发现」选书源。

<p align="center">
  <img src="docs/preview/plaza.jpeg" width="30%" alt="广场的人气新书与月票总榜">
  <img src="docs/preview/boards.jpeg" width="30%" alt="起点全部榜单和新书排行">
  <img src="docs/preview/details.jpeg" width="30%" alt="作品详情、在线搜书和原站入口">
</p>

## 快速开始

- **读第一本书**　点「书架」右上角的 ＋，选择「本机导入」，从文件中选取 TXT 或 EPUB。长按书籍可以分类、置顶或改名。
- **调整排版**　轻点正文中央，点「设置」，选择平滑翻页、仿真翻页或滚动阅读。滚动时可直接跨章。字号、行距、页边距和纸张配色都能单独调整。
- **留住喜欢的句子**　长按正文拖动选区，添加标记或笔记。点「目录」可切换章节、书签和笔记；目录很长时，可拖动右侧滚动条快速定位。
- **回顾阅读**　「足迹」展示今天的阅读时间、连续阅读天数和最近读过的书。「我的」里可以设置每日目标和界面颜色。

在支持并启用沉浸光感的 HarmonyOS 7 设备上，底部导航和阅读菜单使用系统悬浮材质。旧系统及不支持该效果的设备会使用兼容样式。

## 广场与在线搜书

| 入口 | 可以做什么 |
| --- | --- |
| 起点中文网 | 切换男频、女频，浏览人气新书和月票总榜。打开「全部榜单」查看更多排名，按原榜支持的分类和周期筛选。 |
| 番茄小说 | 浏览男女频精选，按分类切换阅读榜和新书榜。展示官网公开首屏，点「原榜」查看更多。 |
| 发现 | 在「在线搜书」输入书名、作者或支持的作品链接。同名结果合并展示，点进去再比较作者和书源。也可以在「网页浏览」打开网站，进入章节后切换到在线阅读。 |

**从榜单到书架**　作品详情里的「在线搜这本书」只会按书名重新搜索。浏览番茄榜单不需要配置服务。番茄作品链接可预览公开目录；若要从该书源获取正文，需要在「我的 → 番茄小说」设置自己有权使用的[兼容服务](docs/fanqie-service.md)。应用不内置该服务。

**边下边读**　选好书源，预览目录并选择 TXT 或 EPUB。首章就绪后即可开读，后续章节在后台按目录顺序追加。到「发现 → 在线搜书 → 下载管理」查看进度。中断后，选择同一本书、相同书源和格式，目录未变时可续传。已完成下载的书可在发现新章节时选择「以后自动更新本书」。

## 跨端同步与备份

1. 首次同步前，在每台设备上分别备份。鸿蒙端入口为「我的 → 备份数据」。
2. 在「我的 → WebDAV 同步」填写 HTTPS 服务地址、用户名和应用专用密码。各端使用同一账号和目录。
3. 点「测试连接」，成功后点「保存」和「立即双向同步」。换设备前先同步，另一台设备同步完成后再接着读。

与 [Android 版](https://github.com/wjnocal/Zeroria-Android) 和 [iOS 版](https://github.com/wjnocal/Zeroria-iOS) 共用 `NovelReaderSync/manifest.json`。书籍、进度、书签、笔记和阅读统计通过 WebDAV 同步。改名后不需要移动或重命名云端目录。

> [!IMPORTANT]
> 双向同步会传播删除操作。鸿蒙 JSON 备份含已保存的章节和个人阅读记录。「我的 → 恢复数据」会更新同名同作者书籍的章节和进度，恢复前请完成或取消下载，并另存当前备份。跨端迁移请使用 WebDAV，不要交换各端的 JSON 备份。

## 编译与安装

当前源码为 [1.3.0](docs/release-v1.3.0.md)，适用于 **HarmonyOS 6.1（API 23）及以上** 的手机和平板。已发布版本请以[发布页](https://github.com/wjnocal/Zeroria-HarmonyOS/releases)为准。

1. 使用 DevEco Studio 26 打开项目根目录，安装 **HarmonyOS SDK API 26**，等待依赖同步完成。
2. 在「项目结构 → 项目 → 签名配置」为 `default` 配置自己的签名。实机调试时，请确保设备在调试描述文件的授权范围内。
3. 选择 `entry` 模块和目标设备运行。若已将 DevEco 的 `hvigorw` 加入 PATH，也可从仓库根目录依次执行单元测试和 Release 构建：

```sh
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug test
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap
```

构建产物位于 `entry/build/default/outputs/default/`。包名沿用 `com.wjnocal.novelreader`。未签名的 HAP 需要先签名，调试签名包只适用于获授权的设备。若已有旧版，请先备份并核对签名，不要为解决签名冲突直接卸载。

## 测试

[单元测试](entry/src/test)覆盖分章、EPUB 目录、阅读主题和下载状态。以下脚本检查导航、深浅色、榜单解析和模拟书源下载。请准备 Node.js，并将 `TYPESCRIPT_PATH` 指向本机的 TypeScript 模块目录（例如 DevEco Studio 下的 `tools/hvigor/hvigor/node_modules/typescript`）。

```sh
node scripts/test-bottom-navigation.cjs
node scripts/test-reader-navigation.cjs
node scripts/test-reader-top-controls.cjs
node scripts/test-color-mode.cjs
node scripts/test-fanqie-plaza.cjs
node scripts/test-online-download.cjs
```

下载测试会启动本机回环服务。番茄榜单默认使用离线数据，设置 `NR_FANQIE_LIVE=1` 可额外测试公开页面。沉浸光感和后台任务需在真机上验证。

## 数据与素材

WebDAV 配置保存在应用沙箱中。同步会将书籍与阅读数据上传到你指定的服务器。搜书、查看榜单、匹配封面、网页浏览和下载会请求第三方站点；部分[书源](entry/src/main/resources/rawfile/online_sources.json)使用 HTTP。请勿公开签名文件、账号、服务地址、令牌或备份。

Zeroria 是个人练习项目，并非起点或番茄的官方客户端。书源规则参考了 [freeok/so-novel](https://github.com/freeok/so-novel)。第三方页面可能改变或暂时不可用，请仅访问和下载你有权使用的内容。

莉娅图标和书架山水插画使用 OpenAI 图像生成工具制作。详见[素材清单](docs/Artwork.md)。

<p align="center">
  <img src="AppScope/resources/base/media/background.png" width="88" alt="Zeroria app icon">
</p>
<h1 align="center">Zeroria · HarmonyOS</h1>
<p align="center">Read TXT and EPUB on a HarmonyOS phone or tablet. Pick up where you left off on another device.</p>
<p align="center">
  <a href="README.md">简体中文</a> · <a href="https://github.com/wjnocal/Zeroria-HarmonyOS/releases">Releases</a> · <a href="#build-and-run">Build and run</a> · <a href="#sync-and-backups">Sync and backups</a>
</p>

Zeroria is a native HarmonyOS reader built with ArkTS and ArkUI, with a Chinese interface. Import a book and read offline without creating an account. Browse public charts on Qidian and Fanqie, then send a title to Discover to compare sources.

<p align="center">
  <img src="docs/preview/plaza.jpeg" width="30%" alt="Qidian picks and monthly votes">
  <img src="docs/preview/boards.jpeg" width="30%" alt="All charts and new book rankings">
  <img src="docs/preview/details.jpeg" width="30%" alt="Book details with search and original site links">
</p>

## First steps

- **Open a book.** Tap ＋ on the bookshelf, choose 本机导入 and select TXT or EPUB files. Long-press a book to categorize, pin or rename it.
- **Adjust the page.** Tap the center of the page, then 设置. Choose sliding pages, a page curl or continuous scrolling across chapters. Adjust text size, line spacing, margins and paper color.
- **Keep notes.** Long-press and select text to highlight it or add a note. Open 目录 to switch between chapters, bookmarks and notes. Drag the scrollbar to navigate a long chapter list.
- **Review your reading.** 足迹 shows reading time, streaks and recent books. Set a daily goal or change the interface color under 我的.

On supported HarmonyOS 7 devices, the bottom navigation and reading controls use the system’s immersive material when enabled. Other devices use a compatible style.

## Charts and online search

| Where | What to try |
| --- | --- |
| Qidian | Browse popular new books and monthly votes in either channel. Open 全部榜单 to see more charts and filter by category or period where available. |
| Fanqie | Explore featured titles and switch between the reading and new book charts by category. Open 原榜 to see rankings beyond the public preview. |
| Discover (发现) | In 在线搜书, enter a title, author or supported book URL. Tap a grouped title to compare sources. In 网页浏览, open a chapter and switch to the reading view. |

**From charts to search.** 在线搜这本书 starts a new search by title. Fanqie charts and public chapter lists work without any setup. To retrieve chapter text from the Fanqie source, configure a [compatible service](docs/fanqie-service.md) you are authorized to use under 我的 → 番茄小说. No such service is bundled.

**Read while downloading.** Select a source, preview the chapter list and choose TXT or EPUB. Start reading when the first chapter is ready. Later chapters download in the background and appear in order. Check progress under 发现 → 在线搜书 → 下载管理. To resume, choose the same book, source and format while the chapter list is unchanged. When new chapters are found, you can enable automatic updates for that book.

## Sync and backups

1. Back up each device before the first sync. On HarmonyOS, choose 我的 → 备份数据.
2. Under 我的 → WebDAV 同步, enter the HTTPS endpoint, username and app password. Use the same account and directory on all devices.
3. Test the connection (测试连接), save (保存) and start a two-way sync (立即双向同步). Sync the first device before switching, then sync the second before reading.

HarmonyOS shares `NovelReaderSync/manifest.json` with [Android](https://github.com/wjnocal/Zeroria-Android) and [iOS](https://github.com/wjnocal/Zeroria-iOS). Books, reading positions, bookmarks, notes and reading statistics sync over WebDAV. Leave the server directory name unchanged.

> [!IMPORTANT]
> Deletions propagate across devices. HarmonyOS JSON backups contain saved chapters and personal reading data. Restore (我的 → 恢复数据) updates chapters and reading positions for matching titles and authors. Finish or cancel downloads and make a fresh backup first. Use WebDAV, not local JSON backups, to move between platforms.

## Build and run

The [1.3.0 source tree](docs/release-v1.3.0.md) targets phones and tablets running **HarmonyOS 6.1 (API 23)** or later. See [Releases](https://github.com/wjnocal/Zeroria-HarmonyOS/releases) for published versions.

1. Open the repository root in DevEco Studio 26, install HarmonyOS SDK API 26 and let dependencies sync.
2. Configure your own signing profile for `default` under Project Structure → Project → Signing Configs. Your debug profile must authorize the test device.
3. Run the `entry` module. With DevEco’s `hvigorw` on your PATH, you can also run unit tests and build a release HAP in sequence:

```sh
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug test
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap
```

Builds appear in `entry/build/default/outputs/default/`. The bundle name remains `com.wjnocal.novelreader`. Sign unsigned HAPs before installation. Debug profiles are device-specific. Back up your library and check signing compatibility before upgrading.

## Tests

[Unit tests](entry/src/test) cover chapter detection, EPUB navigation, themes and downloads. The scripts below check navigation, light and dark modes, chart parsing and simulated downloads. Install Node.js and point `TYPESCRIPT_PATH` at the TypeScript module directory, for example `tools/hvigor/hvigor/node_modules/typescript` inside DevEco Studio.

```sh
node scripts/test-bottom-navigation.cjs
node scripts/test-reader-navigation.cjs
node scripts/test-reader-top-controls.cjs
node scripts/test-color-mode.cjs
node scripts/test-fanqie-plaza.cjs
node scripts/test-online-download.cjs
```

Download tests start a loopback server. Chart tests use fixtures unless you set `NR_FANQIE_LIVE=1`. Verify immersive materials and background tasks on a physical device.

## Data and artwork

WebDAV settings stay in the app sandbox. Sync sends books and reading data to your server. Search, charts, cover matching, browsing and downloads contact third-party sites. Some [sources](entry/src/main/resources/rawfile/online_sources.json) use HTTP. Keep signing files, account details, server addresses, tokens and backups private.

Zeroria is a personal learning project, not an official Qidian or Fanqie client. Source rules draw on [freeok/so-novel](https://github.com/freeok/so-novel). Third-party pages may change or become unavailable. Only access and download content you have permission to use.

The Ria icon and landscape illustration were created with OpenAI image generation tools. See the [artwork list](docs/Artwork.md).

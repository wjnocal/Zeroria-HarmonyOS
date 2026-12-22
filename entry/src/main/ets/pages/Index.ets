// SPDX-License-Identifier: AGPL-3.0-only
// Source attribution and brand notices under section 7(c), (e) are in NOTICE.
import { FanqieSettings } from '../components/FanqieSettings';
import { PlatformAccountsSheet } from '../components/PlatformAccounts';
import { ComicReader } from '../components/ComicReader';
import { OnboardingOverlay } from '../components/OnboardingOverlay';
import { OpenSourcePanel } from '../components/OpenSourcePanel';
import { FanqieWeb } from '../data/FanqieWeb';
import { OnboardingManager, OnboardingStepInfo } from '../data/OnboardingManager';
import { ScrollChapterLogic } from '../data/ScrollChapterLogic';
import { CacheSummary, OnlineChapterCache } from '../data/OnlineChapterCache';
import { fileIo as fs, hash, picker } from '@kit.CoreFileKit';
import { preferences } from '@kit.ArkData';
import { OnlineSearch } from './OnlineSearch'
import { Plaza, Jacket, coverKey, CoverResolver } from '../components/Plaza'
import { common } from '@kit.AbilityKit';
import { promptAction, SymbolGlyphModifier } from '@kit.ArkUI';
import { HdsTabs, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { BusinessError, deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import { ErrorText } from '../data/ErrorText';
import { AppTheme } from '../data/AppTheme';
import { ReaderControlMaterial } from '../components/ReaderControlMaterial';
import { LibraryStore } from '../data/LibraryStore';
import {
  BookRecord,
  BookmarkRecord,
  ChapterRecord,
  DailyReadingRecord,
  ImportResult,
  LibrarySnapshot,
  NoteRecord,
  OnlineBookResult,
  SyncTombstoneRecord,
  WebDavConfig,
  ReaderSettings
} from '../model/Models';
import { BookImporter } from '../parser/BookImporter';
import { BackupService } from '../data/BackupService';
import { OnlineBookService } from '../data/OnlineBookService';
import { OnlineDownloadManager } from '../data/OnlineDownloadManager';
import { OnlineDownloadState } from '../data/OnlineDownloadState';
import { WebDavSyncService } from '../data/WebDavSyncService';

class ReaderTextSegment {
  text: string;
  marked: boolean;
  color: string;

  constructor(text: string, marked: boolean = false, color: string = '#DDAA43') {
    this.text = text;
    this.marked = marked;
    this.color = color;
  }
}

class ReaderTextRange {
  start: number;
  end: number;
  color: string;

  constructor(start: number, end: number, color: string = '#DDAA43') {
    this.start = start;
    this.end = end;
    this.color = color;
  }
}

@Entry
@Component
struct Index {
  @StorageLink('systemDarkMode') private systemDarkMode: boolean = false;
  @StorageLink('readerTopInsetPx') @Watch('onReaderTopInsetChanged') private readerTopInsetPx: number = 0;
  @State private page: string = 'shelf';
  @State private snapshot: LibrarySnapshot = new LibrarySnapshot();
  @State private books: Array<BookRecord> = new Array<BookRecord>();
  @State private chapters: Array<ChapterRecord> = new Array<ChapterRecord>();
  @State private currentBookId: string = '';
  @State private chapterIndex: number = 0;
  @State private showCatalog: boolean = false;
  @State private showSettings: boolean = false;
  @State private noteEditorVisible: boolean = false;
  @State private noteParagraphIndex: number = -1;
  @State private editingNoteId: string = '';
  @State private noteDraft: string = '';
  @State private importing: boolean = false;
  @State private plazaLevel: number = 0
  @State private curl:boolean=false
  @State private colorIndex: number = 0
  @State private coverRevision: number = 0
  private palette: ResourceColor[] = [$r('sys.color.brand'),'#64748B','#2972C6','#7952BA','#C04F75','#B85C37']
  private names: string[] = ['系统','墨灰','海蓝','靛紫','玫瑰','陶土']
  private tabs: string[] = ['shelf','discover','plaza','stats','home']
  private db?: preferences.Preferences
  private latest(): BookRecord {
    return this.books.slice().sort((a:BookRecord,b:BookRecord)=>b.updatedAt-a.updatedAt)[0] ?? new BookRecord()
  }
  private cover(book:BookRecord):string {
    if(book.coverPath && book.coverPath.startsWith(this.context().filesDir+'/')) return 'file://'+book.coverPath
    return this.db?.getSync(coverKey(book.title,book.author),'') as string ?? ''
  }
  private accent():ResourceColor { return this.palette[this.colorIndex] }
  @State private mainTab: string = 'shelf';
  @State private navigationMaterialType: hdsMaterial.MaterialType = hdsMaterial.MaterialType.ADAPTIVE;
  @State private searchVisible: boolean = false;
  @State private searchQuery: string = '';
  @State private moreMenuVisible: boolean = false;
  @State private moreMenuProgress: number = 0;
  @State private gridMode: boolean = true;
  @State private sortMode: number = 0;
  @State private readerProgress: number = 0;
  @State private catalogProgress: number = 0;
  @State private catalogScrimProgress: number = 0;
  @State private settingsProgress: number = 0;
  @State private noteProgress: number = 0;
  @State private readerControlsVisible: boolean = false;
  @State private readerControlsProgress: number = 0;
  @State private readerNavigationIndex: number = 0;
  @State private readerTextSize: number = 19;
  @State private readerLineHeight: number = 1.65;
  @State private readerThemeMode: number = 0;
  @State private readerPageMargin: number = 22;
  @State private readerReadMode: number = 1;
  @StorageLink('appInForeground') @Watch('onAppForegroundChanged') private appInForeground: boolean = true;
  @StorageLink('onlineDownloadStatus') @Watch('onOnlineDownloadStatusChanged')
  private backgroundDownloadStatus: string = 'idle';
  @StorageLink('onlineLibraryRevision') @Watch('onDownloadedChaptersChanged')
  private onlineLibraryRevision: number = 0;
  @StorageLink('openLocalBookId') @Watch('onOpenLocalBookRequested') private requestedBookId: string = '';
  @StorageLink('fanqieWebEnabled') private fanqieWebEnabled: boolean = false;
  @State private cacheSummary: CacheSummary = new CacheSummary();
  @State private browserCacheBytes: number = 0;
  @State private onboardingVisible: boolean = false;
  @State private onboardingStep: OnboardingStepInfo = OnboardingManager.STEPS[0];
  @State private onboardingDeferredReader: boolean = false;
  @State private readerPages: Array<string> = new Array<string>();
  @State private readerCurrentPageText: string = '';
  @State private readerPageParagraphStarts: Array<number> = new Array<number>();
  @State private readerPageTextStarts: Array<number> = new Array<number>();
  @State private readerPageIndex: number = 0;
  @State private readerViewportWidth: number = 360;
  @State private readerViewportHeight: number = 720;
  @State private pageDragActive: boolean = false;
  @State private pageDragAnimating: boolean = false;
  @State private pageDragDx: number = 0;
  @State private pageDragDirection: number = 0;
  @State private pageDragTargetIndex: number = -1;
  @State private pageDragTargetChapter: number = -1;
  @State private pageDragTargetText: string = '';
  @State private utilityPage: string = '';
  @State private utilityProgress: number = 0;
  @State private categoryFilter: string = '全部';
  @State private selectedBookId: string = '';
  @State private bookTitleDraft: string = '';
  @State private bookCategoryDraft: string = '';
  @State private backgroundOpacity: number = 0.32;
  @State private drawerTab: string = 'catalog';
  @State private onlineKeyword: string = '';
  @State private onlineResults: Array<OnlineBookResult> = new Array<OnlineBookResult>();
  @State private onlineBusy: boolean = false;
  @State private onlineStatus: string = '';
  @State private onlineDownloadingUrl: string = '';
  @State private webDavUrl: string = '';
  @State private webDavUsername: string = '';
  @State private webDavPassword: string = '';
  @State private webDavBusy: boolean = false;
  @State private webDavStatus: string = '';
  @State private webDavProgress: number = 0;
  @State private profileNameDraft: string = '';
  @State private readerSelectionStart: number = -1;
  @State private readerSelectionEnd: number = -1;
  @State private readerSelectionParagraphIndex: number = -1;
  @State private readerSelectionMenuVisible: boolean = false;
  @State private readerSelectionColorVisible: boolean = false;
  private catalogAnimationToken: number = 0;
  private mainTabsController: HdsTabsController = new HdsTabsController();
  private navigationGlass: ReaderControlMaterial = new ReaderControlMaterial(true);
  private pageDragAnimationToken: number = 0;
  private pageTouchTracking: boolean = false;
  private pageTouchMoved: boolean = false;
  private pageTouchStartX: number = 0;
  private pageTouchStartY: number = 0;
  private pageTouchCurrentX: number = 0;
  private pageTouchStartedAt: number = 0;
  private readerSessionStartedAt: number = 0;
  private nextBoundary: number = 0;
  private catalogScroller: Scroller = new Scroller();
  private advancing: boolean = false;
  private pendingScrollToBottom: boolean = false;
  private scrollRetreatCooldownUntil: number = 0;
  private lastScrollY: number = 0;
  private scrollPullTracking: boolean = false;
  private scrollPullStartY: number = 0;
  private scrollPullStartOffset: number = 0;
  private readerScroller: Scroller = new Scroller();
  private pagedTextControllers: Map<string, TextController> = new Map<string, TextController>();
  private paragraphTextControllers: Map<number, TextController> = new Map<number, TextController>();
  private activeSelectionController: TextController | undefined = undefined;
  private noteSelectionStart: number = -1;
  private noteSelectionEnd: number = -1;
  private noteSelectedText: string = '';

  private updateTimer:number = -1
  private checking:boolean=false
  @State private offer:BookRecord=new BookRecord()
  @State private countNew:number=0
  @State private updatingOffer:boolean=false
  @State private always:boolean=false
  private async checkBooks():Promise<void>{
    if(this.checking || !this.appInForeground || this.page!=='shelf' || this.updatingOffer || OnlineDownloadManager.shared().isRunning())return
    this.checking=true
    try {
      const service=new OnlineBookService(this.context())
      for(const book of this.books){
        if(!book.origin || !book.downloadComplete || Date.now()-(this.db?.getSync('checked.'+book.id,0) as number)<3600000)continue
        if(!this.appInForeground || this.page!=='shelf') break
        try{
          const n=await service.checkUpdate(book)
          if(!this.appInForeground || this.page!=='shelf' || !this.books.some((b:BookRecord)=>b.id===book.id))break
          this.db?.putSync('checked.'+book.id,Date.now())
          this.db?.flush()
          if(n>0){
            this.offer=book
            this.countNew=n
            this.always=this.db?.getSync('auto.'+book.id,false) as boolean
            if(this.always)this.acceptOffer()
            else this.updatingOffer=true
            break
          }
        }catch(_){}
      }
    }finally{this.checking=false}
  }
  private acceptOffer():void{
    if(!this.offer.origin)return
    if(OnlineDownloadManager.shared().start(this.context(),this.offer.origin,this.offer.fileType)){
      this.db?.putSync('auto.'+this.offer.id,this.always)
      this.db?.flush()
      this.updatingOffer=false
      promptAction.showToast({message:'已开始追加新章节'})
    }else promptAction.showToast({message:'请等待当前下载完成'})
  }
  aboutToDisappear():void {clearInterval(this.updateTimer)}
  @Builder
  private updateSheet(){
    Column({space:18}){
      Text('《'+this.offer.title+'》更新了').fontSize(23).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      Text((this.offer.origin?.sourceName??'')+' · 新增 '+this.countNew+' 章').fontColor($r('app.color.ui_text_secondary'))
      Row(){
        Text('以后自动更新本书').fontColor($r('app.color.ui_text_primary'))
        Blank()
        Toggle({type:ToggleType.Switch,isOn:this.always}).selectedColor(this.accent()).onChange((v:boolean)=>this.always=v)
      }.width('100%')
      Row(){
        Button('稍后再说').backgroundColor($r('app.color.ui_surface_button')).fontColor(this.accent()).onClick(()=>this.updatingOffer=false)
        Blank()
        Button('立即更新').backgroundColor(this.accent()).onClick(()=>this.acceptOffer())
      }.width('100%')
    }.padding(24).width('100%')
  }
  aboutToAppear(): void {
    this.updateTimer=setInterval(()=>this.checkBooks(),60000)
    this.db = preferences.getPreferencesSync(this.context(),{name:'plaza'})
    this.curl=this.db.getSync('curl',false) as boolean
    this.fanqieWebEnabled = FanqieWeb.enabled(this.context());
    const pendingGuide = OnboardingManager.current(this.context());
    if (pendingGuide !== undefined) {
      this.onboardingStep = pendingGuide;
      this.onboardingDeferredReader = false;
      this.onboardingVisible = true;
      setTimeout((): void => this.syncOnboardingContext(pendingGuide), 120);
    }
    this.colorIndex = this.db.getSync('theme',0) as number
    AppStorage.setOrCreate<number>('readerTint',this.colorIndex)
    this.updateNavigationMaterial();
    this.reloadLibrary();
    this.onOpenLocalBookRequested();
  }

  onPageShow(): void {
    this.updateNavigationMaterial();
    this.onDownloadedChaptersChanged();
    this.onOpenLocalBookRequested();
    this.checkBooks()
  }

  private onOpenLocalBookRequested(): void {
    const id = AppStorage.get<string>('openLocalBookId') ?? '';
    if (id.length > 0) {
      AppStorage.setOrCreate<string>('openLocalBookId', '');
      if (this.page === 'reader' && id === this.currentBookId) return;
      if (this.page === 'reader') this.persistProgress();
      this.reloadLibrary();
      const book = this.snapshot.books.find((item: BookRecord): boolean => item.id === id);
      if (book !== undefined) this.openBook(book);
    }
  }

  private onDownloadedChaptersChanged(): void {
    const latest = LibraryStore.load(this.context());
    if (this.page === 'reader') {
      const stored = latest.books.find((book: BookRecord): boolean => book.id === this.currentBookId);
      const current = this.currentBook();
      if (stored !== undefined && current !== undefined) {
        OnlineDownloadState.applyMetadata(current, stored);
        if (stored.availableChapters > this.chapters.length) {
          const available = LibraryStore.loadChapters(stored);
          if (available.length > this.chapters.length) this.chapters = available;
        }
      }
      return;
    }
    this.reloadLibrary();
  }

  private pendingChapters(): boolean {
    const book = this.currentBook();
    return book !== undefined && OnlineDownloadState.incomplete(book) && this.chapters.length < book.totalChapters;
  }

  private showPendingChapter(): void {
    if (!this.pendingChapters()) return;
    promptAction.showToast({ message: OnlineDownloadManager.shared().isDownloading(this.currentBookId) ?
      '下一章还在下载，请稍候再翻页' : '后续章节尚未下载，请到在线搜书选择原书源和格式继续下载' });
    this.onDownloadedChaptersChanged();
  }

  private onOnlineDownloadStatusChanged(): void {
    if (this.backgroundDownloadStatus === 'completed') {
      this.onDownloadedChaptersChanged();
    }
  }

  private onAppForegroundChanged(): void {
    if (this.page !== 'reader') {
      return;
    }
    if (this.appInForeground) {
      this.readerSessionStartedAt = Date.now();
      return;
    }
    if (this.readerReadMode === 1) {
      this.updateScrollOffset();
    }
    this.persistProgress();
    this.readerSessionStartedAt = 0;
  }

  onBackPress(): boolean {
    if (this.onboardingVisible) {
      this.skipOnboarding();
      return true;
    }
    if (this.readerSelectionStart >= 0) {
      this.closeReaderSelection();
      return true;
    }
    if (this.noteEditorVisible) {
      this.closeNoteEditor();
      return true;
    }
    if (this.showSettings) {
      this.closeSettings();
      return true;
    }
    if (this.showCatalog) {
      this.closeCatalog();
      return true;
    }
    if (this.utilityPage.length > 0) {
      this.closeUtility();
      return true;
    }
    if (this.moreMenuVisible) {
      this.toggleMoreMenu();
      return true;
    }
    if (this.pageDragActive || this.pageDragAnimating) {
      this.resetPageDrag();
      return true;
    }
    if (this.page === 'reader') {
      this.closeReader();
      return true;
    }
    if (this.searchVisible) {
      this.searchVisible = false;
      this.searchQuery = '';
      return true;
    }
    if (this.mainTab === 'plaza' && this.plazaLevel>0) { this.plazaLevel--; return true }
    if (this.mainTab !== 'shelf') {
      this.switchMainTab('shelf');
      return true;
    }
    return false;
  }

  private context(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  private reloadLibrary(): void {
    this.snapshot = LibraryStore.load(this.context());
    this.books = this.sortedBooks(this.snapshot.books);
    this.syncReaderSettingsState();
    this.backgroundOpacity = this.snapshot.bookshelfBackgroundOpacity;
    this.gridMode = this.snapshot.bookshelfGridMode;
    this.sortMode = this.snapshot.bookshelfSortMode;
    this.profileNameDraft = this.snapshot.userName;
  }

  private syncReaderSettingsState(): void {
    this.readerTextSize = this.snapshot.settings.textSize;
    this.readerLineHeight = this.snapshot.settings.lineHeight;
    this.readerThemeMode = this.snapshot.settings.themeMode;
    this.readerPageMargin = this.snapshot.settings.pageMargin;
    this.readerReadMode = this.snapshot.settings.readMode === 0 ? 0 : 1;
  }

  private sortedBooks(source: Array<BookRecord>): Array<BookRecord> {
    const copy = source.slice();
    copy.sort((left: BookRecord, right: BookRecord) => {
      if (left.pinnedAt !== right.pinnedAt) {
        return right.pinnedAt - left.pinnedAt;
      }
      if (this.sortMode === 1) {
        return left.title.localeCompare(right.title);
      }
      if (this.sortMode === 2) {
        return this.chapterProgress(right) - this.chapterProgress(left);
      }
      return right.updatedAt - left.updatedAt;
    });
    return copy;
  }

  private bookRenderKey(book: BookRecord): string {
    return `${book.id}:${book.updatedAt}:${this.coverRevision}`;
  }

  private visibleBooks(): Array<BookRecord> {
    const keyword = this.searchQuery.trim().toLowerCase();
    let filtered = keyword.length === 0 ? this.snapshot.books : this.snapshot.books.filter((book: BookRecord) =>
      book.title.toLowerCase().indexOf(keyword) >= 0 || book.author.toLowerCase().indexOf(keyword) >= 0 ||
        book.category.toLowerCase().indexOf(keyword) >= 0 || book.description.toLowerCase().indexOf(keyword) >= 0);
    if (this.categoryFilter === '正在阅读') {
      filtered = filtered.filter((book: BookRecord) => book.finishedAt === 0);
    } else if (this.categoryFilter === '已读完') {
      filtered = filtered.filter((book: BookRecord) => book.finishedAt > 0);
    } else if (this.categoryFilter !== '全部') {
      filtered = filtered.filter((book: BookRecord) => book.category === this.categoryFilter);
    }
    return this.sortedBooks(filtered);
  }

  private openUtility(page: string): void {
    this.moreMenuVisible = false;
    this.moreMenuProgress = 0;
    this.utilityPage = page;
    if (page === 'webdav') {
      this.loadWebDavConfig();
    }
    this.utilityProgress = 0;
    animateTo({ duration: 260, curve: Curve.Friction }, () => this.utilityProgress = 1);
  }

  private closeUtility(): void {
    if (this.utilityPage === 'background') {
      this.snapshot.bookshelfBackgroundOpacity = this.backgroundOpacity;
      LibraryStore.save(this.context(), this.snapshot);
    }
    animateTo({ duration: 170, curve: Curve.EaseIn }, () => this.utilityProgress = 0);
    setTimeout((): void => {
      this.utilityPage = '';
    }, 175);
  }

  private openBookActions(book: BookRecord): void {
    this.selectedBookId = book.id;
    this.bookTitleDraft = book.title;
    this.bookCategoryDraft = book.category;
    this.openUtility('book');
  }

  private selectedBook(): BookRecord | undefined {
    return this.snapshot.books.find((book: BookRecord) => book.id === this.selectedBookId);
  }

  private selectedBookPinned(): boolean {
    const book = this.selectedBook();
    return book !== undefined && book.pinnedAt > 0;
  }

  private selectedBookFinished(): boolean {
    const book = this.selectedBook();
    return book !== undefined && book.finishedAt > 0;
  }

  private toggleSelectedBookPin(): void {
    const book = this.selectedBook();
    if (book !== undefined) {
      this.togglePin(book);
    }
    this.closeUtility();
  }

  private toggleSelectedBookFinished(): void {
    const book = this.selectedBook();
    if (book !== undefined) {
      this.toggleFinished(book);
    }
    this.closeUtility();
  }

  private async searchOnline(): Promise<void> {
    const keyword = this.onlineKeyword.trim();
    if (keyword.length === 0) {
      promptAction.showToast({ message: '请输入书名或作者' });
      return;
    }
    this.onlineBusy = true;
    this.onlineResults = new Array<OnlineBookResult>();
    this.onlineStatus = '正在连接在线书源';
    try {
      const service = new OnlineBookService(this.context());
      this.onlineResults = await service.search(keyword, (message: string): void => {
        this.onlineStatus = message;
      }, undefined, (results: Array<OnlineBookResult>): void => {
        this.onlineResults = results;
      });
    } catch (error) {
      this.onlineStatus = `搜索失败：${ErrorText.from(error as BusinessError)}`;
    } finally {
      this.onlineBusy = false;
    }
  }

  private async downloadOnline(result: OnlineBookResult): Promise<void> {
    if (this.onlineDownloadingUrl.length > 0) {
      return;
    }
    this.onlineDownloadingUrl = result.url;
    this.onlineStatus = `准备下载《${result.bookName}》`;
    try {
      const service = new OnlineBookService(this.context());
      const book = await service.downloadToLibrary(result, 'txt', (message: string): void => {
        this.onlineStatus = message;
      });
      this.reloadLibrary();
      this.onlineStatus = `《${book.title}》已下载到书架`;
      promptAction.showToast({ message: '下载完成，书架已更新' });
    } catch (error) {
      this.onlineStatus = `下载失败：${ErrorText.from(error as BusinessError)}`;
    } finally {
      this.onlineDownloadingUrl = '';
    }
  }

  private loadWebDavConfig(): void {
    const config = new WebDavSyncService(this.context()).loadConfig();
    this.webDavUrl = config.url;
    this.webDavUsername = config.username;
    this.webDavPassword = config.password;
    this.webDavStatus = config.lastStatus;
    this.webDavProgress = config.lastSyncAt > 0 && config.lastStatus === '同步完成' ? 100 : 0;
  }

  private webDavConfig(): WebDavConfig {
    const config = new WebDavConfig();
    config.url = this.webDavUrl.trim();
    config.username = this.webDavUsername.trim();
    config.password = this.webDavPassword;
    config.enabled = config.url.length > 0;
    const saved = new WebDavSyncService(this.context()).loadConfig();
    config.lastSyncAt = saved.lastSyncAt;
    config.lastStatus = saved.lastStatus;
    return config;
  }

  private saveWebDav(): void {
    try {
      const service = new WebDavSyncService(this.context());
      service.saveConfig(this.webDavConfig());
      this.webDavStatus = '配置已保存';
      promptAction.showToast({ message: 'WebDAV 配置已保存' });
    } catch (error) {
      this.webDavStatus = `保存失败：${ErrorText.from(error as BusinessError)}`;
    }
  }

  private async testWebDav(): Promise<void> {
    if (this.webDavBusy) {
      return;
    }
    this.webDavBusy = true;
    this.webDavStatus = '正在测试连接';
    try {
      const service = new WebDavSyncService(this.context());
      const config = this.webDavConfig();
      await service.test(config);
      config.lastStatus = '连接成功';
      service.saveConfig(config);
      this.webDavStatus = '连接成功';
    } catch (error) {
      this.webDavStatus = `连接失败：${ErrorText.from(error as BusinessError)}`;
      try {
        const config = this.webDavConfig();
        config.lastStatus = this.webDavStatus;
        new WebDavSyncService(this.context()).saveConfig(config);
      } catch (saveError) {
        // Keep the actionable connection error visible even if persisting the status fails.
      }
    } finally {
      this.webDavBusy = false;
    }
  }

  private async syncWebDav(): Promise<void> {
    if (this.webDavBusy) {
      return;
    }
    this.webDavBusy = true;
    this.webDavProgress = 0;
    try {
      const service = new WebDavSyncService(this.context());
      const config = this.webDavConfig();
      service.saveConfig(config);
      this.snapshot = await service.sync(config, (message: string, percent: number): void => {
        this.webDavStatus = message;
        this.webDavProgress = percent;
      });
      this.reloadLibrary();
      promptAction.showToast({ message: 'WebDAV 同步完成' });
    } catch (error) {
      this.webDavStatus = `同步失败：${ErrorText.from(error as BusinessError)}`;
      try {
        const config = this.webDavConfig();
        config.lastStatus = this.webDavStatus;
        new WebDavSyncService(this.context()).saveConfig(config);
      } catch (saveError) {
        // Keep the actionable sync error visible even if persisting the status fails.
      }
    } finally {
      this.webDavBusy = false;
    }
  }

  private saveProfile(): void {
    const name = this.profileNameDraft.trim();
    if (name.length === 0 || name.length > 12) {
      promptAction.showToast({ message: '昵称长度应为 1 到 12 个字符' });
      return;
    }
    this.snapshot.userName = name;
    this.snapshot.profileUpdatedAt = Date.now();
    LibraryStore.save(this.context(), this.snapshot);
    this.closeUtility();
  }

  private confirmClearReadingStats(): void {
    AlertDialog.show({
      title: '清除阅读统计',
      message: '将清除累计阅读时长和连续阅读记录，书籍进度不会改变。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '清除',
        fontColor: $r('app.color.ui_text_error'),
        action: () => {
          this.snapshot.dailyReading.forEach((daily: DailyReadingRecord): void => {
            this.recordSyncDeletion('reading', daily.syncId);
          });
          this.snapshot.dailyReading = new Array<DailyReadingRecord>();
          LibraryStore.save(this.context(), this.snapshot);
          this.snapshot = LibraryStore.load(this.context());
        }
      }
    });
  }

  private switchMainTab(tab: string): void {
    if (tab === this.mainTab) {
      return;
    }
    this.mainTab = tab;
    this.mainTabsController.changeIndex(this.tabs.indexOf(tab));
  }

  private navigationBarStyle(icon: Resource, label: string): BottomTabBarStyle {
    const textColor: ResourceColor = $r('sys.color.font_primary');
    return BottomTabBarStyle.of({
      normal: new SymbolGlyphModifier(icon).fontColor([textColor]),
      selected: new SymbolGlyphModifier(icon).fontColor([this.accent()])
    }, label)
      .layoutMode(LayoutMode.VERTICAL)
      .labelStyle({ font: { size: 11 }, selectedColor: this.accent(), unselectedColor: textColor });
  }

  private updateNavigationMaterial(): void {
    try {
      const supported = hdsMaterial.getSystemMaterialTypes();
      this.navigationMaterialType = supported.includes(hdsMaterial.MaterialType.IMMERSIVE) ?
        hdsMaterial.MaterialType.IMMERSIVE : hdsMaterial.MaterialType.ADAPTIVE;
    } catch (error) {
      this.navigationMaterialType = hdsMaterial.MaterialType.ADAPTIVE;
      console.warn(`Cannot query navigation material capability: ${String(error)}`);
    }
  }

  @Builder
  private readerAction(index: number, icon: Resource, label: string, marked: boolean = false) {
    Column({space:3}) {
      SymbolGlyph(icon).fontSize(22).fontColor([marked ? this.accent() : $r('sys.color.font_primary')])
      Text(label).fontSize(12).maxLines(1).fontColor(marked ? this.accent() : $r('sys.color.font_primary'))
    }.width('100%').height(52).justifyContent(FlexAlign.Center)
      .accessibilityGroup(true).accessibilityText(label)
      .onClick(()=>this.handleReaderNavigation(index))
  }

  private handleReaderNavigation(index: number): void {
    if (!this.readerControlsVisible || index < 0 || index > 3) {
      return;
    }
    this.readerNavigationIndex = index;
    if (index === 0) {
      this.drawerTab='catalog'
      this.openCatalog();
    } else if (index === 1) {
      this.toggleBookmark();
    } else if (index === 2) {
      promptAction.openToast({ message: '长按正文并拖动选择文字，可添加标记或笔记。' })
        .catch((error: BusinessError) => console.warn(`Cannot show reader selection hint: ${error.message}`));
    } else if (index === 3) {
      this.openSettings();
    }
  }

  private toggleMoreMenu(): void {
    if (this.moreMenuVisible) {
      animateTo({ duration: 150, curve: Curve.EaseIn }, () => this.moreMenuProgress = 0);
      setTimeout((): void => {
        this.moreMenuVisible = false;
      }, 155);
    } else {
      this.moreMenuVisible = true;
      this.moreMenuProgress = 0;
      animateTo({ duration: 240, curve: Curve.Friction }, () => this.moreMenuProgress = 1);
    }
  }

  private cycleSortMode(): void {
    this.sortMode = (this.sortMode + 1) % 3;
    this.snapshot.bookshelfSortMode = this.sortMode;
    LibraryStore.save(this.context(), this.snapshot);
    this.books = this.visibleBooks();
    promptAction.showToast({ message: this.sortMode === 0 ? '按最近阅读排序' :
      (this.sortMode === 1 ? '按书名排序' : '按阅读进度排序') });
    this.toggleMoreMenu();
  }

  @State private discoveryRequest:string = ''
  private openOnlineSearch(keyword:string=''): void {
    this.moreMenuVisible=false
    this.moreMenuProgress=0
    this.discoveryRequest=keyword
    this.switchMainTab('discover')
  }

  private openBrowser(): void {
    this.moreMenuVisible = false;
    this.moreMenuProgress = 0;
    this.getUIContext().getRouter().pushUrl({ url: 'pages/Browser' });
  }

  private openFanqieLogin(): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/Browser',
      params: { initialUrl: FanqieWeb.HOME, fanqieLogin: true }
    });
  }

  private refreshCacheSummary(): void {
    const cache = new OnlineChapterCache(this.context());
    this.cacheSummary = cache.stats();
    this.browserCacheBytes = this.measureTemporaryCacheBytes();
  }

  private measureTemporaryCacheBytes(): number {
    let total = 0;
    const root = this.context().cacheDir;
    try {
      const names = fs.listFileSync(root);
      for (let i = 0; i < names.length; i++) {
        if (names[i] === 'online_chapters') {
          continue;
        }
        total += this.directorySize(`${root}/${names[i]}`);
      }
    } catch (_) {
      // Cache directory unavailable.
    }
    return total;
  }

  private directorySize(target: string): number {
    try {
      const stat = fs.statSync(target);
      if (!stat.isDirectory()) {
        return stat.size;
      }
      let sum = 0;
      const children = fs.listFileSync(target);
      for (let i = 0; i < children.length; i++) {
        sum += this.directorySize(`${target}/${children[i]}`);
      }
      return sum;
    } catch (_) {
      return 0;
    }
  }

  private clearOnlineChapterCache(): void {
    if (OnlineDownloadManager.shared().isRunning()) {
      promptAction.showToast({ message: '当前有下载任务进行中，请等待完成或取消后再清理' });
      return;
    }
    const cache = new OnlineChapterCache(this.context());
    const cleared = cache.clear();
    this.refreshCacheSummary();
    promptAction.showToast({
      message: cleared.entries > 0 ?
        `已清理 ${cleared.entries} 个在线章节缓存（${this.formatBytes(cleared.bytes)}）` :
        '在线章节缓存已是空的'
    });
  }

  private clearTemporaryCache(): void {
    const root = this.context().cacheDir;
    let freed = 0;
    try {
      const names = fs.listFileSync(root);
      for (let i = 0; i < names.length; i++) {
        if (names[i] === 'online_chapters') {
          continue;
        }
        const path = `${root}/${names[i]}`;
        freed += this.directorySize(path);
        LibraryStore.deleteRecursively(path);
      }
    } catch (_) {
      // Ignore locked system files.
    }
    this.refreshCacheSummary();
    promptAction.showToast({
      message: freed > 0 ? `已清理临时缓存（${this.formatBytes(freed)}）` : '没有可清理的临时缓存'
    });
  }

  private formatBytes(bytes: number): string {
    if (bytes < 1024) {
      return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  private isComicBook(): boolean {
    const book = this.currentBook();
    return book !== undefined && book.fileType === 'epub-comic';
  }

  private comicThumbUri(chapter: ChapterRecord): string {
    if (!chapter.content.startsWith('image:')) {
      return '';
    }
    const raw = chapter.content.substring(6);
    return raw.startsWith('file://') ? raw : `file://${raw}`;
  }

  private onComicPageChanged(index: number): void {
    this.chapterIndex = index;
    this.readerPageIndex = 0;
    this.persistProgress();
  }

  private hasAvatar(): boolean {
    return this.snapshot.avatarPath.length > 0 && fs.accessSync(this.snapshot.avatarPath);
  }

  private async pickAvatar(): Promise<void> {
    try {
      const options = new picker.DocumentSelectOptions();
      options.fileSuffixFilters = ['图片|.png,.jpg,.jpeg,.webp'];
      options.maxSelectNumber = 1;
      const viewPicker = new picker.DocumentViewPicker(this.context());
      const uris = await viewPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      const uri = uris[0];
      const avatarDir = `${this.context().filesDir}/avatars`;
      LibraryStore.ensureDirectory(avatarDir);
      const extMatch = /\.(png|jpe?g|webp)(?:[?#]|$)/i.exec(uri);
      const ext = extMatch === null ? 'img' : extMatch[1].toLowerCase();
      const targetPath = `${avatarDir}/avatar_${Date.now()}.${ext}`;
      const source = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      try {
        const dest = fs.openSync(targetPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try {
          fs.copyFileSync(source.fd, dest.fd);
        } finally {
          fs.closeSync(dest);
        }
      } finally {
        fs.closeSync(source);
      }
      const stat = fs.statSync(targetPath);
      if (stat.size <= 0 || stat.size > 16 * 1024 * 1024) {
        LibraryStore.deleteRecursively(targetPath);
        promptAction.showToast({ message: '头像图片无效或超过 16 MB' });
        return;
      }
      const previous = this.snapshot.avatarPath;
      const digest = await hash.hash(targetPath, 'sha256');
      this.snapshot.avatarPath = targetPath;
      this.snapshot.avatarHash = digest;
      this.snapshot.avatarUpdatedAt = Date.now();
      LibraryStore.save(this.context(), this.snapshot);
      if (previous.length > 0 && previous !== targetPath) {
        LibraryStore.deleteRecursively(previous);
      }
      promptAction.showToast({ message: '头像已更新' });
    } catch (error) {
      promptAction.showToast({ message: `选择头像失败：${ErrorText.from(error as BusinessError)}` });
    }
  }

  private hasReadableTextBook(): boolean {
    return this.snapshot.books.some((book: BookRecord): boolean => book.fileType !== 'epub-comic');
  }

  private syncOnboardingContext(step: OnboardingStepInfo): void {
    if (step.tab === 'shelf' || step.tab === 'discover' || step.tab === 'plaza' || step.tab === 'home') {
      if (this.page !== 'shelf') {
        this.page = 'shelf';
      }
      if (this.utilityPage.length > 0) {
        this.closeUtility();
      }
      this.switchMainTab(step.tab);
    } else if (step.tab === 'reader' && this.page === 'reader' && !this.readerControlsVisible) {
      this.toggleReaderControls();
    }
  }

  private advanceOnboarding(): void {
    const transition = OnboardingManager.nextTransition(
      this.onboardingStep.id,
      this.hasReadableTextBook(),
      this.onboardingDeferredReader
    );
    OnboardingManager.save(this.context(), transition.nextStepId, transition.deferred);
    if (transition.completed || transition.deferred || transition.nextStepId.length === 0) {
      this.onboardingVisible = false;
      this.onboardingDeferredReader = false;
      if (transition.deferred) {
        promptAction.showToast({ message: '首次打开文字书时将继续阅读引导' });
      }
      return;
    }
    const next = OnboardingManager.findStep(transition.nextStepId);
    if (next === undefined) {
      this.onboardingVisible = false;
      return;
    }
    this.onboardingStep = next;
    this.syncOnboardingContext(next);
  }

  private retreatOnboarding(): void {
    const prev = OnboardingManager.prevStep(this.onboardingStep.id);
    if (prev === undefined) {
      return;
    }
    OnboardingManager.save(this.context(), prev.id, false);
    this.onboardingStep = prev;
    this.syncOnboardingContext(prev);
  }

  private skipOnboarding(): void {
    OnboardingManager.skip(this.context());
    this.onboardingVisible = false;
    this.onboardingDeferredReader = false;
  }

  private replayOnboarding(): void {
    this.closeUtility();
    const first = OnboardingManager.replay(this.context());
    this.onboardingStep = first;
    this.onboardingDeferredReader = false;
    this.onboardingVisible = true;
    this.syncOnboardingContext(first);
  }

  private clearAvatar(): void {
    const previous = this.snapshot.avatarPath;
    this.snapshot.avatarPath = '';
    this.snapshot.avatarHash = '';
    this.snapshot.avatarUpdatedAt = Date.now();
    LibraryStore.save(this.context(), this.snapshot);
    if (previous.length > 0) {
      LibraryStore.deleteRecursively(previous);
    }
    promptAction.showToast({ message: '已恢复默认头像' });
  }

  private toggleGridMode(): void {
    this.gridMode = !this.gridMode;
    this.snapshot.bookshelfGridMode = this.gridMode;
    LibraryStore.save(this.context(), this.snapshot);
    this.toggleMoreMenu();
  }

  private openCatalog(): void {
    const animationToken = ++this.catalogAnimationToken;
    this.showCatalog = true;
    this.catalogProgress = 0;
    this.catalogScrimProgress = 0;
    animateTo({ duration: 260, curve: Curve.Friction }, () => this.catalogProgress = 1);
    setTimeout(() => {
      if (animationToken !== this.catalogAnimationToken || !this.showCatalog) {
        return;
      }
      animateTo({ duration: 180, curve: Curve.EaseOut }, () => this.catalogScrimProgress = 1);
    }, 190);
  }

  private currentBookmarks(): Array<BookmarkRecord> {
    return this.snapshot.bookmarks.filter((item: BookmarkRecord) => item.bookId === this.currentBookId);
  }

  private currentNotes(): Array<NoteRecord> {
    return this.snapshot.notes.filter((item: NoteRecord) => item.bookId === this.currentBookId &&
      item.noteText.trim().length > 0);
  }

  private openBookmark(bookmark: BookmarkRecord): void {
    this.chapterIndex = Math.max(0, Math.min(bookmark.chapterIndex, this.chapters.length - 1));
    this.readerPageIndex = Math.max(0, bookmark.pageIndex);
    this.rebuildReaderPages(this.readerPageIndex);
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentChapterIndex = this.chapterIndex;
      book.currentPageIndex = this.readerPageIndex;
      book.scrollOffset = bookmark.scrollOffset;
    }
    this.closeCatalog();
    if (this.readerReadMode === 1) {
      setTimeout((): void => {
        this.readerScroller.scrollTo({ xOffset: 0, yOffset: bookmark.scrollOffset });
      }, 280);
    }
    this.persistProgress();
  }

  private openDrawerNote(note: NoteRecord): void {
    this.chapterIndex = Math.max(0, Math.min(note.chapterIndex, this.chapters.length - 1));
    const paragraphs = this.paragraphs();
    const paragraphIndex = Math.max(0, Math.min(note.paragraphIndex, paragraphs.length - 1));
    this.rebuildReaderPages(0);
    const absoluteOffset = note.textStartOffset >= 0 ? note.textStartOffset :
      this.paragraphAbsoluteStart(paragraphIndex);
    this.readerPageIndex = this.pageIndexForAbsoluteOffset(absoluteOffset);
    this.rebuildReaderPages(this.readerPageIndex);
    const scrollOffset = this.estimatedParagraphScrollOffset(paragraphIndex);
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentChapterIndex = this.chapterIndex;
      book.currentPageIndex = this.readerPageIndex;
      book.scrollOffset = scrollOffset;
    }
    this.closeCatalog();
    setTimeout((): void => {
      if (this.readerReadMode === 1) {
        this.readerScroller.scrollTo({ xOffset: 0, yOffset: scrollOffset });
      }
      this.openNoteEditor(paragraphIndex, note);
    }, 280);
    this.persistProgress();
  }

  private closeCatalog(): void {
    this.catalogAnimationToken++;
    animateTo({ duration: 120, curve: Curve.EaseIn }, () => this.catalogScrimProgress = 0);
    setTimeout(() => {
      animateTo({ duration: 190, curve: Curve.EaseIn }, () => this.catalogProgress = 0);
    }, 70);
    setTimeout((): void => {
      this.showCatalog = false;
    }, 265);
  }

  private openSettings(): void {
    this.showSettings = true;
    this.settingsProgress = 0;
    animateTo({ duration: 300, curve: Curve.Friction }, () => this.settingsProgress = 1);
  }

  private closeSettings(): void {
    this.saveSettings();
    animateTo({ duration: 190, curve: Curve.EaseIn }, () => this.settingsProgress = 0);
    setTimeout((): void => {
      this.showSettings = false;
    }, 195);
  }

  private setReaderReadMode(mode: number): void {
    const normalizedMode = mode === 0 ? 0 : 1;
    if (this.readerReadMode === normalizedMode) {
      return;
    }
    this.closeReaderSelection();
    this.resetPageDrag();
    this.readerReadMode = normalizedMode;
    const book = this.currentBook();
    if (normalizedMode === 0) {
      const targetPage = book === undefined ? 0 : book.currentPageIndex;
      this.rebuildReaderPages(targetPage);
      return;
    }
    const targetOffset = book === undefined ? 0 : book.scrollOffset;
    setTimeout((): void => {
      if (this.readerReadMode === 1) {
        this.readerScroller.scrollTo({ xOffset: 0, yOffset: targetOffset });
      }
    }, 40);
  }

  private toggleReaderControls(): void {
    if (this.showCatalog || this.showSettings || this.noteEditorVisible) {
      return;
    }
    this.readerControlsVisible = !this.readerControlsVisible;
    animateTo({ duration: this.readerControlsVisible ? 220 : 160,
      curve: this.readerControlsVisible ? Curve.EaseOut : Curve.EaseIn }, () => {
      this.readerControlsProgress = this.readerControlsVisible ? 1 : 0;
    });
  }

  private async importBooks(): Promise<void> {
    if (this.importing) {
      return;
    }
    this.importing = true;
    try {
      const result: ImportResult = await BookImporter.selectAndImport(this.context());
      this.reloadLibrary();
      if (result.books.length > 0) {
        promptAction.showToast({ message: `已导入 ${result.books.length} 本书` });
      }
      if (result.updatedCount > 0) {
        promptAction.showToast({ message: `已更新 ${result.updatedCount} 本重复书籍` });
      }
      if (result.errors.length > 0) {
        promptAction.showToast({ message: result.errors[0] });
      }
    } catch (error) {
      const message = ErrorText.from(error as BusinessError);
      if (message.indexOf('cancel') < 0 && message.indexOf('Cancel') < 0) {
        promptAction.showToast({ message: `导入失败：${message}` });
      }
    } finally {
      this.importing = false;
    }
  }

  private openBook(book: BookRecord): void {
    const loaded = LibraryStore.loadChapters(book);
    if (loaded.length === 0) {
      promptAction.showToast({ message: '没有可读取的章节' });
      return;
    }
    this.pagedTextControllers.clear();
    this.paragraphTextControllers.clear();
    this.nextBoundary = 0
    this.currentBookId = book.id;
    this.chapters = loaded;
    this.chapterIndex = Math.max(0, Math.min(book.currentChapterIndex, loaded.length - 1));
    this.readerPageIndex = book.currentPageIndex === undefined ? 0 : book.currentPageIndex;
    this.rebuildReaderPages(this.readerPageIndex);
    this.page = 'reader';
    this.readerProgress = 0;
    this.showCatalog = false;
    this.showSettings = false;
    this.readerControlsVisible = false;
    this.readerControlsProgress = 0;
    this.closeReaderSelection();
    this.readerSessionStartedAt = Date.now();
    setTimeout(() => {
      animateTo({ duration: 320, curve: Curve.EaseOut }, () => this.readerProgress = 1);
    }, 20);
    const offset = book.scrollOffset;
    setTimeout(() => {
      this.readerScroller.scrollTo({ xOffset: 0, yOffset: offset });
    }, 80);
    OnboardingManager.markReaderOpened(this.context());
    if (book.fileType !== 'epub-comic') {
      const deferredStep = OnboardingManager.deferredReader(this.context());
      if (deferredStep !== undefined) {
        this.onboardingStep = deferredStep;
        this.onboardingDeferredReader = true;
        this.onboardingVisible = true;
        setTimeout((): void => {
          if (this.page === 'reader' && !this.readerControlsVisible) {
            this.toggleReaderControls();
          }
        }, 260);
      }
    }
  }

  private currentBook(): BookRecord | undefined {
    return this.snapshot.books.find((book: BookRecord) => book.id === this.currentBookId);
  }

  private currentBookTitle(): string {
    const book = this.currentBook();
    return book === undefined ? '' : book.title;
  }

  private currentChapter(): ChapterRecord {
    if (this.chapterIndex >= 0 && this.chapterIndex < this.chapters.length) {
      return this.chapters[this.chapterIndex];
    }
    return new ChapterRecord('', '');
  }

  private paragraphs(): Array<string> {
    return this.paragraphsForChapter(this.chapterIndex);
  }

  private paragraphsForChapter(index: number): Array<string> {
    if (index < 0 || index >= this.chapters.length) {
      return ['本章暂无正文'];
    }
    const content = this.chapters[index].content.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
    const raw = content.split(/\n+/g);
    const result = new Array<string>();
    raw.forEach((paragraph: string) => {
      const value = paragraph.trim();
      if (value.length > 0) {
        result.push(value);
      }
    });
    if (result.length === 0) {
      result.push('本章暂无正文');
    }
    return result;
  }

  private readerSafeTop(): number {
    // Reserve a full text line plus a fixed guard for centered/pill-shaped camera cutouts.
    // Menus overlay the book; reserve only the camera area, not the control height.
    return Math.max(56, this.readerControlsTop() + 12,
      Math.round(this.readerTextSize * this.readerLineHeight + this.readerPageMargin + 12));
  }

  private onReaderTopInsetChanged(): void {
    if (this.page === 'reader' && this.chapters.length > 0) this.rebuildReaderPages();
  }

  private readerControlsTop(): number {
    return Math.max(32, this.getUIContext().px2vp(this.readerTopInsetPx) + 8);
  }

  private readerTitleWidth(): number {
    // Keep the capsule centered on the screen, with space for the back button on either side.
    return Math.max(48, Math.min(280, this.readerViewportWidth - 160));
  }

  private isReaderLandscape(): boolean {
    return this.readerViewportWidth > this.readerViewportHeight;
  }

  private readerHorizontalPadding(): number {
    const centeredPadding = Math.max(0, (this.readerViewportWidth - 760) / 2);
    return Math.max(this.readerPageMargin, centeredPadding);
  }

  private readerSettingsPanelHeight(): number {
    const viewportHeight = Math.max(1, this.readerViewportHeight);
    if (this.isReaderLandscape()) {
      return Math.min(360, Math.max(240, viewportHeight - 24));
    }
    return Math.min(390, Math.max(300, viewportHeight * 0.38));
  }

  private readerSettingsPanelTop(): number {
    return Math.max(0, this.readerViewportHeight - this.readerSettingsPanelHeight());
  }

  private estimatedCharactersPerLine(): number {
    const usableWidth = Math.max(180, this.readerViewportWidth - this.readerHorizontalPadding() * 2);
    return Math.max(8, Math.floor(usableWidth / (this.readerTextSize * 1.08)));
  }

  private estimatedPageCapacity(): number {
    const charactersPerLine = this.estimatedCharactersPerLine();
    const usableHeight = Math.max(240, this.readerViewportHeight - this.readerSafeTop() - 66);
    // Keep two full lines unused: one for custom-font metrics and one to lift the last line clear of the bottom edge.
    const lines = Math.max(6, Math.floor(usableHeight / (this.readerTextSize * this.readerLineHeight)) - 2);
    return Math.max(80, charactersPerLine * lines);
  }

  private createPages(chapterIndex: number, captureStarts: boolean): Array<string> {
    const result = new Array<string>();
    const starts = new Array<number>();
    const textStarts = new Array<number>();
    if (chapterIndex < 0 || chapterIndex >= this.chapters.length) {
      result.push('本章暂无正文');
      starts.push(0);
      textStarts.push(0);
      if (captureStarts) {
        this.readerPageParagraphStarts = starts;
        this.readerPageTextStarts = textStarts;
      }
      return result;
    }
    const title=this.chapters[chapterIndex].title
    const full=this.displayTextForChapter(chapterIndex)
    const width=Math.max(80,this.readerViewportWidth-2*this.readerHorizontalPadding())
    const height=Math.max(100,this.readerViewportHeight-this.readerSafeTop()-66)
    const ui=this.getUIContext()
    const measure=(value:string,heading:boolean):number=>{
      try{
        const size=ui.getMeasureUtils().measureTextSize({
          textContent:value,constraintWidth:width+'vp',fontSize:(this.readerTextSize+(heading?5:0))+'fp',
          fontWeight:heading?FontWeight.Bold:FontWeight.Normal,
          lineHeight:(heading?(this.readerTextSize+5)*1.5:this.readerTextSize*this.readerLineHeight)+'vp'
        })
        return ui.px2vp(Number(size.height))
      }catch(_){return Math.ceil(value.length/this.estimatedCharactersPerLine())*this.readerTextSize*this.readerLineHeight}
    }
    let cursor=title.length
    let paragraph=0
    const estimate=this.estimatedPageCapacity()
    do {
      const first=result.length===0
      while(cursor<full.length && full.charAt(cursor)==='\n')cursor++
      if(cursor>=full.length && !first)break
      const room=Math.max(this.readerTextSize*this.readerLineHeight,height-(first?measure(title,true)+28:0))
      let low=cursor
      let high=Math.min(full.length,cursor+estimate*3)
      while(low<high){
        const test=Math.ceil((low+high)/2)
        if(measure(full.slice(cursor,test).trimEnd(),false)<=room)low=test
        else high=test-1
      }
      let end=Math.min(full.length,Math.max(cursor+1,low))
      if(end<full.length && full.charCodeAt(end)>=0xDC00 && full.charCodeAt(end)<=0xDFFF)end+=end-cursor===1?1:-1
      const body=full.slice(cursor,end).trimEnd()
      result.push(first?title+'\n\n'+body:body)
      starts.push(paragraph)
      textStarts.push(first?0:cursor)
      const consumed=full.slice(cursor,end)
      paragraph+=(consumed.match(/\n\n/g)??[]).length
      if(full.charAt(end)==='\n' && !consumed.endsWith('\n\n'))paragraph++
      cursor=end
    }while(cursor<full.length)
    if (captureStarts) {
      this.readerPageParagraphStarts = starts;
      this.readerPageTextStarts = textStarts;
    }
    return result;
  }

  private rebuildReaderPages(targetIndex: number = -1): void {
    const pages = this.createPages(this.chapterIndex, true);
    this.readerPages = pages;
    const requested = targetIndex >= 0 ? targetIndex : this.readerPageIndex;
    this.readerPageIndex = Math.max(0, Math.min(requested, pages.length - 1));
    this.readerCurrentPageText = pages[this.readerPageIndex];
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentPageIndex = this.readerPageIndex;
    }
  }

  private currentPagedText(): string {
    return this.readerPageIndex >= 0 && this.readerPageIndex < this.readerPages.length ?
      this.readerPages[this.readerPageIndex] : '';
  }

  private pagedNoteParagraphIndex(): number {
    return this.readerPageIndex >= 0 && this.readerPageIndex < this.readerPageParagraphStarts.length ?
      this.readerPageParagraphStarts[this.readerPageIndex] : 0;
  }

  private paragraphTextController(index: number): TextController {
    const existing = this.paragraphTextControllers.get(index);
    if (existing !== undefined) {
      return existing;
    }
    const controller = new TextController();
    this.paragraphTextControllers.set(index, controller);
    return controller;
  }

  private currentPagedTextController(): TextController {
    const key = `${this.chapterIndex}_${this.readerPageIndex}`;
    const existing = this.pagedTextControllers.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const controller = new TextController();
    this.pagedTextControllers.set(key, controller);
    return controller;
  }

  private displayTextForChapter(index: number): string {
    if (index < 0 || index >= this.chapters.length) {
      return '本章暂无正文';
    }
    let displayText = this.chapters[index].title;
    this.paragraphsForChapter(index).forEach((paragraph: string): void => {
      displayText += `\n\n　　${paragraph}`;
    });
    return displayText;
  }

  private paragraphAbsoluteStart(paragraphIndex: number, requestedChapterIndex: number = -1): number {
    const chapterIndex = requestedChapterIndex < 0 ? this.chapterIndex : requestedChapterIndex;
    const paragraphs = this.paragraphsForChapter(chapterIndex);
    if (paragraphIndex < 0 || paragraphIndex >= paragraphs.length) {
      return 0;
    }
    const displayText = this.displayTextForChapter(chapterIndex);
    let cursor = chapterIndex >= 0 && chapterIndex < this.chapters.length ? this.chapters[chapterIndex].title.length : 0;
    for (let index = 0; index <= paragraphIndex; index++) {
      const displayedParagraph = `　　${paragraphs[index]}`;
      const found = displayText.indexOf(displayedParagraph, cursor);
      if (index === paragraphIndex) {
        return found >= 0 ? found : cursor;
      }
      if (found >= 0) {
        cursor = found + displayedParagraph.length;
      }
    }
    return cursor;
  }

  private paragraphForAbsoluteOffset(offset: number): number {
    const paragraphs = this.paragraphs();
    for (let index = 0; index < paragraphs.length; index++) {
      const start = this.paragraphAbsoluteStart(index);
      const end = start + 2 + paragraphs[index].length;
      if (offset >= start && offset <= end) {
        return index;
      }
    }
    return this.pagedNoteParagraphIndex();
  }

  private currentPageAbsoluteStart(): number {
    return this.readerPageIndex >= 0 && this.readerPageIndex < this.readerPageTextStarts.length ?
      this.readerPageTextStarts[this.readerPageIndex] : 0;
  }

  private pageIndexForAbsoluteOffset(offset: number): number {
    for (let index = this.readerPageTextStarts.length - 1; index >= 0; index--) {
      if (offset >= this.readerPageTextStarts[index]) {
        return index;
      }
    }
    return 0;
  }

  private estimatedParagraphScrollOffset(paragraphIndex: number): number {
    const paragraphs = this.paragraphs();
    const safeIndex = Math.max(0, Math.min(paragraphIndex, paragraphs.length - 1));
    const charactersPerLine = this.estimatedCharactersPerLine();
    const lineHeight = this.readerTextSize * this.readerLineHeight;
    let offset = this.readerSafeTop() + (this.readerTextSize + 5) * this.readerLineHeight + 32;
    for (let index = 0; index < safeIndex; index++) {
      offset += Math.max(1, Math.ceil((paragraphs[index].length + 2) / charactersPerLine)) * lineHeight + 15;
    }
    return Math.max(0, offset);
  }

  private updateReaderSelection(text: string, absoluteStart: number, controller: TextController,
    selectionStart: number, selectionEnd: number): void {
    if (selectionStart < 0 || selectionEnd <= selectionStart || selectionStart >= text.length) {
      return;
    }
    const safeEnd = Math.min(text.length, selectionEnd);
    this.readerSelectionStart = absoluteStart + selectionStart;
    this.readerSelectionEnd = absoluteStart + safeEnd;
    this.readerSelectionParagraphIndex = this.paragraphForAbsoluteOffset(this.readerSelectionStart);
    this.activeSelectionController = controller;
  }

  private noteTextRange(note: NoteRecord): ReaderTextRange | undefined {
    if (note.textStartOffset >= 0 && note.textEndOffset > note.textStartOffset) {
      return new ReaderTextRange(note.textStartOffset, note.textEndOffset, note.color);
    }
    if (note.paragraphIndex < 0 || note.paragraphIndex >= this.paragraphsForChapter(note.chapterIndex).length ||
      note.selectedText.length === 0) {
      return undefined;
    }
    const paragraph = `　　${this.paragraphsForChapter(note.chapterIndex)[note.paragraphIndex]}`;
    const localStart = paragraph.indexOf(note.selectedText);
    if (localStart < 0) {
      return undefined;
    }
    const start = this.paragraphAbsoluteStart(note.paragraphIndex, note.chapterIndex) + localStart;
    return new ReaderTextRange(start, start + note.selectedText.length, note.color);
  }

  private markRanges(chapterIndex: number): Array<ReaderTextRange> {
    const ranges = new Array<ReaderTextRange>();
    this.snapshot.notes.forEach((note: NoteRecord): void => {
      if (note.bookId !== this.currentBookId || note.chapterIndex !== chapterIndex || note.noteText.trim().length > 0) {
        return;
      }
      const range = this.noteTextRange(note);
      if (range !== undefined) {
        ranges.push(range);
      }
    });
    return ranges;
  }

  private readerTextSegments(text: string, absoluteStart: number, chapterIndex: number): Array<ReaderTextSegment> {
    const result = new Array<ReaderTextSegment>();
    if (text.length === 0) {
      return result;
    }
    const absoluteEnd = absoluteStart + text.length;
    const ranges = this.markRanges(chapterIndex).filter((range: ReaderTextRange): boolean =>
      range.end > absoluteStart && range.start < absoluteEnd);
    if (ranges.length === 0) {
      result.push(new ReaderTextSegment(text));
      return result;
    }
    const boundaries = new Array<number>();
    boundaries.push(0);
    boundaries.push(text.length);
    ranges.forEach((range: ReaderTextRange): void => {
      boundaries.push(Math.max(0, range.start - absoluteStart));
      boundaries.push(Math.min(text.length, range.end - absoluteStart));
    });
    boundaries.sort((left: number, right: number): number => left - right);
    let previous = -1;
    const uniqueBoundaries = new Array<number>();
    boundaries.forEach((value: number): void => {
      if (value !== previous) {
        uniqueBoundaries.push(value);
        previous = value;
      }
    });
    let segmentIndex = 0;
    while (segmentIndex < uniqueBoundaries.length - 1) {
      const localStart = uniqueBoundaries[segmentIndex];
      const localEnd = uniqueBoundaries[segmentIndex + 1];
      if (localEnd <= localStart) {
        segmentIndex++;
        continue;
      }
      const absoluteMid = absoluteStart + localStart;
      const active = ranges.find((range: ReaderTextRange): boolean =>
        absoluteMid >= range.start && absoluteMid < range.end);
      result.push(new ReaderTextSegment(text.substring(localStart, localEnd), active !== undefined,
        active === undefined ? '#DDAA43' : active.color));
      segmentIndex++;
    }
    return result;
  }

  private readerSelectionHasMark(): boolean {
    if (this.readerSelectionStart < 0 || this.readerSelectionEnd <= this.readerSelectionStart) {
      return false;
    }
    return this.markRanges(this.chapterIndex).some((range: ReaderTextRange): boolean =>
      range.end > this.readerSelectionStart && range.start < this.readerSelectionEnd);
  }

  private selectedReaderText(): string {
    const displayText = this.displayTextForChapter(this.chapterIndex);
    const start = Math.max(0, Math.min(displayText.length, this.readerSelectionStart));
    const end = Math.max(start, Math.min(displayText.length, this.readerSelectionEnd));
    return displayText.substring(start, end);
  }

  private showReaderSelectionMenu(): void {
    this.readerSelectionMenuVisible = true;
    this.readerSelectionColorVisible = false;
    if (this.readerControlsVisible) {
      this.readerControlsVisible = false;
      animateTo({ duration: 150, curve: Curve.EaseIn }, (): void => {
        this.readerControlsProgress = 0;
      });
    }
  }

  private hideReaderSelectionMenu(): void {
    this.readerSelectionMenuVisible = false;
    this.readerSelectionColorVisible = false;
  }

  private closeReaderSelection(): void {
    if (this.activeSelectionController !== undefined) {
      this.activeSelectionController.closeSelectionMenu();
    }
    this.readerSelectionStart = -1;
    this.readerSelectionEnd = -1;
    this.readerSelectionParagraphIndex = -1;
    this.readerSelectionMenuVisible = false;
    this.readerSelectionColorVisible = false;
    this.activeSelectionController = undefined;
  }

  private saveReaderMark(color: string): void {
    const selectedText = this.selectedReaderText().trim();
    if (this.readerSelectionStart < 0 || this.readerSelectionEnd <= this.readerSelectionStart ||
      selectedText.length === 0) {
      return;
    }
    const note = new NoteRecord();
    note.id = `${Date.now()}_mark`;
    note.bookId = this.currentBookId;
    note.chapterIndex = this.chapterIndex;
    note.paragraphIndex = this.readerSelectionParagraphIndex;
    note.selectedText = selectedText;
    note.noteText = '';
    note.color = color;
    note.textStartOffset = this.readerSelectionStart;
    note.textEndOffset = this.readerSelectionEnd;
    note.createdAt = Date.now();
    note.updatedAt = note.createdAt;
    this.snapshot.notes.push(note);
    LibraryStore.save(this.context(), this.snapshot);
    this.snapshot = LibraryStore.load(this.context());
    this.closeReaderSelection();
    promptAction.showToast({ message: '已添加标记' });
  }

  private deleteReaderMarks(): void {
    const removed = this.snapshot.notes.filter((note: NoteRecord): boolean => {
      if (note.bookId !== this.currentBookId || note.chapterIndex !== this.chapterIndex ||
        note.noteText.trim().length > 0) return false;
      const range = this.noteTextRange(note);
      return range !== undefined && range.end > this.readerSelectionStart && range.start < this.readerSelectionEnd;
    });
    removed.forEach((note: NoteRecord): void => this.recordSyncDeletion('note', note.syncId));
    this.snapshot.notes = this.snapshot.notes.filter((note: NoteRecord): boolean => {
      if (note.bookId !== this.currentBookId || note.chapterIndex !== this.chapterIndex ||
        note.noteText.trim().length > 0) {
        return true;
      }
      const range = this.noteTextRange(note);
      return range === undefined || range.end <= this.readerSelectionStart || range.start >= this.readerSelectionEnd;
    });
    LibraryStore.save(this.context(), this.snapshot);
    this.snapshot = LibraryStore.load(this.context());
    this.closeReaderSelection();
    promptAction.showToast({ message: '已删除标记' });
  }

  private async copyReaderSelection(): Promise<void> {
    const text = this.selectedReaderText();
    if (text.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: '已复制选中文本' });
    } catch (error) {
      promptAction.showToast({ message: `复制失败：${ErrorText.from(error as BusinessError)}` });
    }
    this.closeReaderSelection();
  }

  private commentReaderSelection(): void {
    const paragraphIndex = this.readerSelectionParagraphIndex;
    const selectionStart = this.readerSelectionStart;
    const selectionEnd = this.readerSelectionEnd;
    const selectedText = this.selectedReaderText().trim();
    this.closeReaderSelection();
    const paragraphs = this.paragraphs();
    if (paragraphIndex >= 0 && paragraphIndex < paragraphs.length) {
      this.openNoteEditor(paragraphIndex, undefined, selectionStart, selectionEnd,
        selectedText.length > 0 ? selectedText : paragraphs[paragraphIndex]);
    }
  }

  private preparePageTarget(direction: number): boolean {
    let targetChapter = this.chapterIndex;
    let targetIndex = this.readerPageIndex + (direction < 0 ? 1 : -1);
    let targetPages = this.readerPages;
    if (targetIndex >= targetPages.length && direction < 0) {
      targetChapter++;
      if (targetChapter >= this.chapters.length) {
        this.showPendingChapter();
        return false;
      }
      targetPages = this.createPages(targetChapter, false);
      targetIndex = 0;
    } else if (targetIndex < 0 && direction > 0) {
      targetChapter--;
      if (targetChapter < 0) {
        return false;
      }
      targetPages = this.createPages(targetChapter, false);
      targetIndex = targetPages.length - 1;
    }
    if (targetIndex < 0 || targetIndex >= targetPages.length) {
      return false;
    }
    this.pageDragActive = true;
    this.pageDragDirection = direction;
    this.pageDragTargetChapter = targetChapter;
    this.pageDragTargetIndex = targetIndex;
    this.pageDragTargetText = targetPages[targetIndex];
    if (this.readerControlsVisible) {
      this.readerControlsVisible = false;
      animateTo({ duration: 150, curve: Curve.EaseIn }, () => this.readerControlsProgress = 0);
    }
    return true;
  }

  private turnPageByTap(direction: number): void {
    if (this.pageDragActive || this.pageDragAnimating || !this.preparePageTarget(direction)) {
      return;
    }
    const width = Math.max(1, this.readerViewportWidth);
    this.pageDragDx = 0;
    this.pageDragAnimating = true;
    const animationToken = ++this.pageDragAnimationToken;
    animateTo({ duration: 280, curve: Curve.EaseOut }, () => {
      this.pageDragDx = direction < 0 ? -width : width;
    });
    setTimeout((): void => {
      if (animationToken === this.pageDragAnimationToken) {
        this.commitPageDrag();
      }
    }, 285);
  }

  private handlePagedTap(localX: number): void {
    if (this.pageDragActive || this.pageDragAnimating) {
      return;
    }
    const width = Math.max(1, this.readerViewportWidth);
    if (localX < width / 3) {
      this.turnPageByTap(1);
    } else if (localX > width * 2 / 3) {
      this.turnPageByTap(-1);
    } else {
      this.toggleReaderControls();
    }
  }

  private updatePageDrag(dx: number): void {
    if (this.pageDragAnimating || this.readerReadMode !== 0) {
      return;
    }
    if (!this.pageDragActive) {
      if (Math.abs(dx) < 20) {
        return;
      }
      if (!this.preparePageTarget(dx < 0 ? -1 : 1)) {
        return;
      }
    }
    const width = Math.max(1, this.readerViewportWidth);
    this.pageDragDx = this.pageDragDirection < 0 ? Math.max(-width, Math.min(0, dx)) :
      Math.min(width, Math.max(0, dx));
  }

  private pageTouchX(event: TouchEvent): number {
    if (event.touches.length > 0) {
      return event.touches[0].x;
    }
    if (event.changedTouches.length > 0) {
      return event.changedTouches[0].x;
    }
    return this.pageTouchCurrentX;
  }

  private pageTouchY(event: TouchEvent): number {
    if (event.touches.length > 0) {
      return event.touches[0].y;
    }
    if (event.changedTouches.length > 0) {
      return event.changedTouches[0].y;
    }
    return this.pageTouchStartY;
  }

  private handlePagedTouch(event: TouchEvent): void {
    const x = this.pageTouchX(event);
    const y = this.pageTouchY(event);
    if (event.type === TouchType.Down) {
      if (this.pageDragAnimating) {
        return;
      }
      this.pageTouchTracking = true;
      this.pageTouchMoved = false;
      this.pageTouchStartX = x;
      this.pageTouchStartY = y;
      this.pageTouchCurrentX = x;
      this.pageTouchStartedAt = Date.now();
      return;
    }
    if (!this.pageTouchTracking) {
      return;
    }
    this.pageTouchCurrentX = x;
    if (event.type === TouchType.Move) {
      const dx = x - this.pageTouchStartX;
      const dy = y - this.pageTouchStartY;
      if (!this.pageTouchMoved) {
        if (Math.abs(dx) < 20) {
          return;
        }
        if (Math.abs(dx) <= Math.abs(dy)) {
          this.pageTouchTracking = false;
          return;
        }
        this.pageTouchMoved = true;
      }
      this.updatePageDrag(dx);
      return;
    }
    if (event.type === TouchType.Up) {
      const heldFor = Date.now() - this.pageTouchStartedAt;
      const moved = this.pageTouchMoved;
      this.pageTouchTracking = false;
      this.pageTouchMoved = false;
      if (this.pageDragActive) {
        this.finishPageDrag(true);
        return;
      }
      if (!moved && heldFor < 450) {
        this.handlePagedTap(x);
      }
      return;
    }
    if (event.type === TouchType.Cancel) {
      this.pageTouchTracking = false;
      this.pageTouchMoved = false;
      this.finishPageDrag(false);
    }
  }

  private finishPageDrag(canComplete: boolean): void {
    if (!this.pageDragActive || this.pageDragAnimating) {
      return;
    }
    const width = Math.max(1, this.readerViewportWidth);
    const complete = canComplete && Math.abs(this.pageDragDx) >= width / 10;
    this.pageDragAnimating = true;
    const animationToken = ++this.pageDragAnimationToken;
    if (complete) {
      animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
        this.pageDragDx = this.pageDragDirection < 0 ? -width : width;
      });
      setTimeout((): void => {
        if (animationToken === this.pageDragAnimationToken) {
          this.commitPageDrag();
        }
      }, 185);
    } else {
      animateTo({ duration: 160, curve: Curve.EaseOut }, () => this.pageDragDx = 0);
      setTimeout((): void => {
        if (animationToken === this.pageDragAnimationToken) {
          this.resetPageDrag();
        }
      }, 165);
    }
  }

  private commitPageDrag(): void {
    const targetChapter = this.pageDragTargetChapter;
    const targetIndex = this.pageDragTargetIndex;
    this.chapterIndex = targetChapter;
    this.readerPageIndex = targetIndex;
    this.rebuildReaderPages(targetIndex);
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentChapterIndex = this.chapterIndex;
      book.currentPageIndex = this.readerPageIndex;
      book.scrollOffset = 0;
      book.updatedAt = Date.now();
    }
    this.persistProgress();
    this.resetPageDrag();
  }

  private resetPageDrag(): void {
    this.pageDragAnimationToken++;
    this.pageDragActive = false;
    this.pageDragAnimating = false;
    this.pageDragDx = 0;
    this.pageDragDirection = 0;
    this.pageDragTargetIndex = -1;
    this.pageDragTargetChapter = -1;
    this.pageDragTargetText = '';
  }

  private pageDragTargetX(): number {
    const width = Math.max(1, this.readerViewportWidth);
    const gutter=18*(1-this.pageDragProgress())
    return this.pageDragDirection < 0 ? width + gutter + this.pageDragDx : -width - gutter + this.pageDragDx;
  }

  private pageDragProgress(): number {
    return Math.min(1, Math.abs(this.pageDragDx) / Math.max(1, this.readerViewportWidth));
  }

  private pageLayerText(target: boolean): string {
    return target ? this.pageDragTargetText : this.readerCurrentPageText;
  }

  private pageLayerChapter(target: boolean): number {
    return target ? this.pageDragTargetChapter : this.chapterIndex;
  }

  private pageLayerIndex(target: boolean): number {
    return target ? this.pageDragTargetIndex : this.readerPageIndex;
  }

  private pageLayerTranslation(target: boolean): number {
    if(this.curl && this.pageDragActive) return 0
    return target ? this.pageDragTargetX() : this.pageDragDx;
  }

  private pageLayerOpacity(target: boolean): number {
    if(this.curl) return 1
    return target ? 0.72 + this.pageDragProgress() * 0.28 : 1 - this.pageDragProgress() * 0.22;
  }

  private persistProgress(): void {
    const book = this.currentBook();
    if (book === undefined) {
      return;
    }
    book.currentChapterIndex = this.chapterIndex;
    book.currentPageIndex = this.readerPageIndex;
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    this.recordReadingElapsed();
    LibraryStore.save(this.context(), this.snapshot);
  }

  private recordReadingElapsed(): void {
    if (this.readerSessionStartedAt <= 0) {
      return;
    }
    const now = Date.now();
    const elapsed = now - this.readerSessionStartedAt;
    this.readerSessionStartedAt = now;
    if (elapsed < 1000 || elapsed > 6 * 60 * 60 * 1000) {
      return;
    }
    const key = this.localDateKey(now);
    const record = this.snapshot.dailyReading.find((item: DailyReadingRecord) => item.date === key);
    if (record === undefined) {
      this.snapshot.dailyReading.push(new DailyReadingRecord(key, elapsed));
    } else {
      record.readingMillis += elapsed;
    }
  }

  private localDateKey(time: number): string {
    const date = new Date(time);
    const month = `${date.getMonth() + 1}`.padStart(2, '0');
    const day = `${date.getDate()}`.padStart(2, '0');
    return `${date.getFullYear()}-${month}-${day}`;
  }

  private todayReadingMillis(): number {
    const key = this.localDateKey(Date.now());
    let total = 0;
    this.snapshot.dailyReading.forEach((item: DailyReadingRecord): void => {
      if (item.date === key) total += item.readingMillis;
    });
    return total;
  }

  private totalReadingMillis(): number {
    let total = 0;
    this.snapshot.dailyReading.forEach((item: DailyReadingRecord) => total += item.readingMillis);
    return total;
  }

  private readingStreak(): number {
    let streak = 0;
    const cursor = new Date();
    for (let offset = 0; offset < 365; offset++) {
      const key = this.localDateKey(cursor.getTime());
      const active = this.snapshot.dailyReading.some((item: DailyReadingRecord) => item.date === key &&
        item.readingMillis > 0);
      if (!active) {
        if (offset === 0) {
          cursor.setDate(cursor.getDate() - 1);
          continue;
        }
        break;
      }
      streak++;
      cursor.setDate(cursor.getDate() - 1);
    }
    return streak;
  }

  private formatMinutes(millis: number): string {
    return `${Math.floor(millis / 60000)}分钟`;
  }

  private recentReadingDays(): Array<DailyReadingRecord> {
    const result = new Array<DailyReadingRecord>();
    const cursor = new Date();
    cursor.setDate(cursor.getDate() - 6);
    for (let index = 0; index < 7; index++) {
      const key = this.localDateKey(cursor.getTime());
      let readingMillis = 0;
      this.snapshot.dailyReading.forEach((item: DailyReadingRecord): void => {
        if (item.date === key) readingMillis += item.readingMillis;
      });
      result.push(new DailyReadingRecord(key.substring(5), readingMillis));
      cursor.setDate(cursor.getDate() + 1);
    }
    return result;
  }

  private customCategories(): Array<string> {
    const categories = new Array<string>();
    this.snapshot.books.forEach((book: BookRecord) => {
      const category = book.category.trim().length === 0 ? '未分类' : book.category.trim();
      if (categories.indexOf(category) < 0) {
        categories.push(category);
      }
    });
    categories.sort();
    return categories;
  }

  private saveSelectedBookDetails(): void {
    const book = this.selectedBook();
    const title = this.bookTitleDraft.trim();
    const category = this.bookCategoryDraft.trim().length === 0 ? '未分类' : this.bookCategoryDraft.trim();
    if (book === undefined || title.length === 0) {
      return;
    }
    if (title.length > 80 || category.length > 20) {
      promptAction.showToast({ message: '书名最多 80 字，分类最多 20 字' });
      return;
    }
    if (category === '全部' || category === '正在阅读' || category === '已读完') {
      promptAction.showToast({ message: '该分类名为系统筛选项，请更换名称' });
      return;
    }
    book.title = title;
    book.category = category;
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    LibraryStore.save(this.context(), this.snapshot);
    this.reloadLibrary();
    this.closeUtility();
  }

  private toggleFinished(book: BookRecord): void {
    book.finishedAt = book.finishedAt > 0 ? 0 : Date.now();
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    LibraryStore.save(this.context(), this.snapshot);
    this.reloadLibrary();
  }

  private async exportBackup(): Promise<void> {
    try {
      await BackupService.exportBackup(this.context(), this.snapshot);
      promptAction.showToast({ message: '备份完成' });
    } catch (error) {
      const message = ErrorText.from(error as BusinessError);
      if (message.indexOf('cancel') < 0 && message.indexOf('Cancel') < 0) {
        promptAction.showToast({ message: `备份失败：${message}` });
      }
    }
  }

  private async restoreBackup(): Promise<void> {
    try {
      const count = await BackupService.importBackup(this.context());
      this.reloadLibrary();
      promptAction.showToast({ message: `已恢复 ${count} 本书` });
    } catch (error) {
      const message = ErrorText.from(error as BusinessError);
      if (message.indexOf('cancel') < 0 && message.indexOf('Cancel') < 0) {
        promptAction.showToast({ message: `恢复失败：${message}` });
      }
    }
  }

  private updateScrollOffset(): void {
    const book = this.currentBook();
    if (book !== undefined) {
      const current = this.readerScroller.currentOffset();
      book.scrollOffset = Math.max(0, current.yOffset);
    }
  }

  private closeReader(): void {
    this.persistProgress();
    animateTo({ duration: 180, curve: Curve.EaseIn }, () => this.readerProgress = 0);
    setTimeout(() => {
      this.page = 'shelf';
      this.currentBookId = '';
      this.chapters = [];
      this.reloadLibrary();
    }, 185);
  }

  private advanceScroll(deltaY: number = 1): void {
    if (this.advancing || this.pendingScrollToBottom || Date.now() < this.scrollRetreatCooldownUntil ||
      this.page !== 'reader' || this.readerReadMode !== 1 || this.showCatalog || this.showSettings ||
      this.noteEditorVisible || this.readerSelectionStart >= 0) {
      return;
    }
    const offset = this.readerScroller.currentOffset()?.yOffset ?? 0;
    if (!ScrollChapterLogic.shouldAdvance(offset, this.nextBoundary, deltaY, this.chapterIndex, this.chapters.length)) {
      return;
    }
    const remaining = offset - this.nextBoundary;
    this.advancing = true;
    this.nextBoundary = 0;
    this.changeChapter(this.chapterIndex + 1);
    const id = this.currentBookId;
    const chapter = this.chapterIndex;
    setTimeout((): void => {
      if (this.page === 'reader' && this.readerReadMode === 1 && this.currentBookId === id && this.chapterIndex === chapter) {
        this.readerScroller.scrollTo({ xOffset: 0, yOffset: remaining });
        this.lastScrollY = remaining;
        this.updateScrollOffset();
        this.persistProgress();
      }
      this.advancing = false;
    }, 25);
  }

  private retreatScroll(): void {
    if (this.advancing || this.pendingScrollToBottom || Date.now() < this.scrollRetreatCooldownUntil ||
      this.page !== 'reader' || this.readerReadMode !== 1 || this.showCatalog || this.showSettings ||
      this.noteEditorVisible || this.readerSelectionStart >= 0 || this.chapterIndex <= 0) {
      return;
    }
    this.advancing = true;
    this.pendingScrollToBottom = true;
    this.scrollPullTracking = false;
    this.scrollRetreatCooldownUntil = Date.now() + 450;
    this.nextBoundary = 0;
    this.changeChapter(this.chapterIndex - 1);
    const id = this.currentBookId;
    const targetChapter = this.chapterIndex;
    setTimeout((): void => {
      if (this.pendingScrollToBottom && this.page === 'reader' && this.readerReadMode === 1 &&
        this.currentBookId === id && this.chapterIndex === targetChapter) {
        this.finishRetreatScroll();
      } else if (this.pendingScrollToBottom) {
        this.pendingScrollToBottom = false;
        this.advancing = false;
      }
    }, 220);
  }

  private finishRetreatScroll(): void {
    if (!this.pendingScrollToBottom) {
      return;
    }
    this.pendingScrollToBottom = false;
    const targetY = ScrollChapterLogic.retreatTargetOffset(this.nextBoundary, this.readerViewportHeight);
    this.readerScroller.scrollTo({ xOffset: 0, yOffset: targetY });
    this.lastScrollY = targetY;
    this.updateScrollOffset();
    this.persistProgress();
    setTimeout((): void => {
      this.advancing = false;
    }, 120);
  }

  private handleScrollTouch(event: TouchEvent): void {
    if (this.page !== 'reader' || this.readerReadMode !== 1 || this.chapterIndex <= 0 ||
      this.showCatalog || this.showSettings || this.noteEditorVisible || this.readerSelectionStart >= 0) {
      this.scrollPullTracking = false;
      return;
    }
    if (event.touches.length === 0) {
      return;
    }
    const y = event.touches[0].y;
    if (event.type === TouchType.Down) {
      const currentY = this.readerScroller.currentOffset()?.yOffset ?? 0;
      this.scrollPullStartOffset = currentY;
      this.scrollPullStartY = y;
      this.scrollPullTracking = currentY <= 2;
    } else if (event.type === TouchType.Move && this.scrollPullTracking) {
      const pullDistance = y - this.scrollPullStartY;
      if (ScrollChapterLogic.shouldRetreatByPull(this.scrollPullStartOffset, pullDistance, this.chapterIndex)) {
        this.scrollPullTracking = false;
        this.retreatScroll();
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.scrollPullTracking = false;
    }
  }

  private changeChapter(index: number): void {
    if(index===this.chapterIndex && this.showCatalog){this.closeCatalog();return}
    if (index >= this.chapters.length) this.showPendingChapter();
    if (index < 0 || index >= this.chapters.length || index === this.chapterIndex) {
      return;
    }
    const book = this.currentBook();
    if (book !== undefined) {
      book.currentChapterIndex = index;
      book.scrollOffset = 0;
      book.updatedAt = Date.now();
      book.syncUpdatedAt = book.updatedAt;
    }
    this.nextBoundary=0
    this.chapterIndex = index;
    this.closeReaderSelection();
    this.readerPageIndex = 0;
    this.rebuildReaderPages(0);
    if (this.showCatalog) {
      this.closeCatalog();
    }
    this.readerScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.persistProgress();
  }

  private removeBook(book: BookRecord): void {
    AlertDialog.show({
      title: '移除书籍',
      message: `确定从书架移除《${book.title}》吗？本地阅读进度和笔记也会删除。`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.ui_text_error'),
        action: () => {
          this.recordSyncDeletion('book', book.syncId);
          this.snapshot.books = this.snapshot.books.filter((item: BookRecord) => item.id !== book.id);
          this.snapshot.bookmarks = this.snapshot.bookmarks.filter((item: BookmarkRecord) => item.bookId !== book.id);
          this.snapshot.notes = this.snapshot.notes.filter((item: NoteRecord) => item.bookId !== book.id);
          LibraryStore.deleteBookFiles(this.context(), book.id);
          LibraryStore.save(this.context(), this.snapshot);
          this.books = this.sortedBooks(this.snapshot.books);
        }
      }
    });
  }

  private togglePin(book: BookRecord): void {
    book.pinnedAt = book.pinnedAt > 0 ? 0 : Date.now();
    book.updatedAt = Date.now();
    book.syncUpdatedAt = book.updatedAt;
    LibraryStore.save(this.context(), this.snapshot);
    this.books = this.sortedBooks(this.snapshot.books);
  }

  private chapterProgress(book: BookRecord): number {
    if (book.totalChapters <= 0) {
      return 0;
    }
    if (book.finishedAt > 0) {
      return 100;
    }
    return Math.min(99, Math.floor(book.currentChapterIndex * 100 / book.totalChapters));
  }

  private notesAt(paragraphIndex: number): Array<NoteRecord> {
    return this.snapshot.notes.filter((note: NoteRecord) => note.bookId === this.currentBookId &&
      note.chapterIndex === this.chapterIndex && note.paragraphIndex === paragraphIndex && note.noteText.trim().length > 0);
  }

  private openNoteEditor(paragraphIndex: number, existing: NoteRecord | undefined = undefined,
    selectionStart: number = -1, selectionEnd: number = -1, selectedText: string = ''): void {
    this.noteParagraphIndex = paragraphIndex;
    this.editingNoteId = existing === undefined ? '' : existing.id;
    this.noteDraft = existing === undefined ? '' : existing.noteText;
    this.noteSelectionStart = existing === undefined ? selectionStart : existing.textStartOffset;
    this.noteSelectionEnd = existing === undefined ? selectionEnd : existing.textEndOffset;
    this.noteSelectedText = existing === undefined ? selectedText : existing.selectedText;
    this.noteEditorVisible = true;
    this.noteProgress = 0;
    animateTo({ duration: 280, curve: Curve.Friction }, () => this.noteProgress = 1);
  }

  private closeNoteEditor(): void {
    animateTo({ duration: 180, curve: Curve.EaseIn }, () => this.noteProgress = 0);
    setTimeout((): void => {
      this.noteEditorVisible = false;
    }, 185);
  }

  private saveNote(): void {
    const content = this.noteDraft.trim();
    if (content.length === 0 || this.noteParagraphIndex < 0) {
      return;
    }
    const existing = this.snapshot.notes.find((note: NoteRecord) => note.id === this.editingNoteId);
    if (existing !== undefined) {
      existing.noteText = content;
      existing.paragraphIndex = this.noteParagraphIndex;
      existing.updatedAt = Date.now();
    } else {
      const paragraphs = this.paragraphs();
      const note = new NoteRecord();
      note.id = `${Date.now()}_${this.noteParagraphIndex}`;
      note.bookId = this.currentBookId;
      note.chapterIndex = this.chapterIndex;
      note.paragraphIndex = this.noteParagraphIndex;
      note.selectedText = this.noteSelectedText.length > 0 ? this.noteSelectedText : paragraphs[this.noteParagraphIndex];
      note.noteText = content;
      note.textStartOffset = this.noteSelectionStart;
      note.textEndOffset = this.noteSelectionEnd;
      note.createdAt = Date.now();
      note.updatedAt = note.createdAt;
      this.snapshot.notes.push(note);
    }
    LibraryStore.save(this.context(), this.snapshot);
    this.snapshot = LibraryStore.load(this.context());
    this.closeNoteEditor();
    this.noteDraft = '';
  }

  private deleteEditingNote(): void {
    if (this.editingNoteId.length === 0) {
      this.closeNoteEditor();
      return;
    }
    const removed = this.snapshot.notes.find((note: NoteRecord): boolean => note.id === this.editingNoteId);
    if (removed !== undefined) {
      this.recordSyncDeletion('note', removed.syncId);
    }
    this.snapshot.notes = this.snapshot.notes.filter((note: NoteRecord) => note.id !== this.editingNoteId);
    LibraryStore.save(this.context(), this.snapshot);
    this.snapshot = LibraryStore.load(this.context());
    this.closeNoteEditor();
  }

  private isCurrentBookmarked(): boolean {
    const book = this.currentBook();
    return this.snapshot.bookmarks.some((bookmark: BookmarkRecord): boolean => {
      if (bookmark.bookId !== this.currentBookId || bookmark.chapterIndex !== this.chapterIndex) return false;
      return this.readerReadMode === 0 ? bookmark.pageIndex === this.readerPageIndex :
        book !== undefined && Math.abs(bookmark.scrollOffset - book.scrollOffset) < 80;
    });
  }

  private toggleBookmark(): void {
    const book = this.currentBook();
    const existing = this.snapshot.bookmarks.find((bookmark: BookmarkRecord): boolean => {
      if (bookmark.bookId !== this.currentBookId || bookmark.chapterIndex !== this.chapterIndex) return false;
      return this.readerReadMode === 0 ? bookmark.pageIndex === this.readerPageIndex :
        book !== undefined && Math.abs(bookmark.scrollOffset - book.scrollOffset) < 80;
    });
    if (existing !== undefined) {
      this.recordSyncDeletion('bookmark', existing.syncId);
      this.snapshot.bookmarks = this.snapshot.bookmarks.filter((bookmark: BookmarkRecord) => bookmark.id !== existing.id);
    } else {
      const bookmark = new BookmarkRecord();
      bookmark.id = `${Date.now()}_${this.chapterIndex}`;
      bookmark.bookId = this.currentBookId;
      bookmark.chapterIndex = this.chapterIndex;
      bookmark.pageIndex = this.readerPageIndex;
      bookmark.chapterTitle = this.currentChapter().title;
      const summarySource = this.readerReadMode === 0 ? this.currentPagedText() : this.currentChapter().content;
      bookmark.summary = summarySource.substring(0, Math.min(80, summarySource.length)).trim();
      bookmark.createdAt = Date.now();
      bookmark.updatedAt = bookmark.createdAt;
      bookmark.scrollOffset = book === undefined ? 0 : book.scrollOffset;
      this.snapshot.bookmarks.push(bookmark);
    }
    LibraryStore.save(this.context(), this.snapshot);
    this.snapshot = LibraryStore.load(this.context());
  }

  private saveSettings(): void {
    this.snapshot.settings.textSize = this.readerTextSize;
    this.snapshot.settings.lineHeight = this.readerLineHeight;
    this.snapshot.settings.themeMode = this.readerThemeMode;
    this.snapshot.settings.pageMargin = this.readerPageMargin;
    this.snapshot.settings.readMode = this.readerReadMode;
    this.snapshot.settingsUpdatedAt = Date.now();
    LibraryStore.save(this.context(), this.snapshot);
    this.snapshot = LibraryStore.load(this.context());
  }

  private recordSyncDeletion(type: string, syncId: string): void {
    if (syncId === undefined || syncId.length === 0) {
      return;
    }
    const existing = this.snapshot.syncTombstones.find((item: SyncTombstoneRecord): boolean =>
      item.type === type && item.syncId === syncId);
    if (existing !== undefined) {
      existing.deletedAt = Date.now();
      return;
    }
    const tombstone = new SyncTombstoneRecord();
    tombstone.type = type;
    tombstone.syncId = syncId;
    tombstone.deletedAt = Date.now();
    this.snapshot.syncTombstones.push(tombstone);
  }

  private settings(): ReaderSettings {
    return this.snapshot.settings;
  }

  private readerBackground(): string {
    return AppTheme.readerBackground(this.readerThemeMode, this.systemDarkMode);
  }

  private readerTextColor(): string {
    return AppTheme.readerTextColor(this.readerThemeMode, this.systemDarkMode);
  }

  @Builder
  private BookshelfContent() {
    Column() {
      Row() {
        Text('我的书架').fontSize(31).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        Text(this.searchVisible ? '×' : '⌕')
          .fontSize(30)
          .fontColor($r('app.color.ui_text_primary'))
          .textAlign(TextAlign.Center)
          .width(48)
          .onClick(() => {
            animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
              this.searchVisible = !this.searchVisible;
              if (!this.searchVisible) {
                this.searchQuery = '';
              }
            });
          })
        Text('＋')
          .fontSize(30)
          .fontColor($r('app.color.ui_text_primary'))
          .textAlign(TextAlign.Center)
          .width(48)
          .onClick(() => this.toggleMoreMenu())
      }
      .height(64)
      .width('100%')

      if (this.searchVisible) {
        TextInput({ text: this.searchQuery, placeholder: '搜索书名、作者、分类或简介' })
          .height(44)
          .fontSize(16)
          .fontColor($r('app.color.ui_text_primary'))
          .placeholderColor($r('app.color.ui_text_muted'))
          .caretColor(this.accent())
          .backgroundColor($r('app.color.ui_shelf_input'))
          .borderRadius(22)
          .padding({ left: 18, right: 18 })
          .margin({ bottom: 12 })
          .onChange((value: string) => this.searchQuery = value)
      }

      if (!this.searchVisible && this.books.length > 0) {
        Stack({alignContent:Alignment.Start}){
          Image($r('app.media.river')).width('100%').height(148).objectFit(ImageFit.Cover)
          Column({space:7}){
            Text('上次读到').fontSize(12).fontColor('#575142')
            Text(this.latest().title).fontSize(22).fontWeight(FontWeight.Bold).fontColor('#20251F').maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
            Text('第 '+(this.latest().currentChapterIndex+1)+' 章  ·  '+this.chapterProgress(this.latest())+'%').fontColor('#474638').fontSize(13)
            Text('继续阅读  ›').fontSize(14).fontColor(Color.White).padding({left:16,right:16,top:8,bottom:8}).borderRadius(20).backgroundColor(this.accent())
          }.width('76%').alignItems(HorizontalAlign.Start).padding({left:18})
        }.width('100%').height(148).borderRadius(24).clip(true).onClick(()=>this.openBook(this.latest()))
      }
      Scroll(){
        Row({space:20}){
          ForEach(['全部','正在阅读','已读完'].concat(this.customCategories().filter((n:string)=>!['全部','正在阅读','已读完'].includes(n))),(n:string)=>{
            Column({space:6}){
              Text(n==='正在阅读'?'在读':n).fontSize(16).fontWeight(this.categoryFilter===n?FontWeight.Bold:FontWeight.Regular)
                .fontColor(this.categoryFilter===n?$r('app.color.ui_text_primary'):$r('app.color.ui_text_muted'))
              Row().width(19).height(3).borderRadius(2).backgroundColor(this.categoryFilter===n?this.accent():Color.Transparent)
            }.onClick(()=>this.categoryFilter=n)
          })
        }
      }.width('100%').height(60).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start)
      if (this.visibleBooks().length === 0) {
        Column() {
          Text(this.searchQuery.length > 0 ? '没有匹配的书籍' :
            (this.categoryFilter !== '全部' ? '当前筛选下没有书籍' : '书架还是空的'))
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_body'))
          Button(this.searchQuery.length > 0 ? '清除搜索' :
            (this.categoryFilter !== '全部' ? '查看全部书籍' : '本机导入'))
            .fontColor($r('app.color.ui_text_primary'))
            .backgroundColor($r('app.color.ui_shelf_card'))
            .margin({ top: 18 })
            .onClick(() => {
              if (this.searchQuery.length > 0) {
                this.searchQuery = '';
              } else if (this.categoryFilter !== '全部') {
                this.categoryFilter = '全部';
              } else {
                this.importBooks();
              }
            })
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .layoutWeight(1)
      } else if (this.gridMode) {
        Grid() {
          ForEach(this.visibleBooks(), (book: BookRecord) => {
            GridItem() {
              Column() {
                Stack({ alignContent: Alignment.TopEnd }) {
                  Column() {
                    Text(book.title.substring(0, Math.min(12, book.title.length)))
                      .fontSize(17)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.ui_text_primary'))
                      .textAlign(TextAlign.Center)
                      .maxLines(3)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${book.author} · ${book.fileType.toUpperCase()}`)
                      .fontSize(12)
                      .fontColor($r('app.color.ui_text_body'))
                      .maxLines(1)
                      .margin({ top: 14 })
                  }
                  .justifyContent(FlexAlign.Center)
                  .width('100%')
                  .height(142)
                  .backgroundColor($r('app.color.ui_surface_button'))
                  if(this.cover(book)){
                    Column(){Jacket({bid:this.cover(book),title:book.title})}.width('100%').height(142)
                  }
                  if (book.pinnedAt > 0) {
                    Text('◆')
                      .fontSize(20)
                      .fontColor($r('app.color.ui_brand'))
                      .margin({ top: 4, right: 6 })
                  }
                }
                Text(book.title)
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.ui_text_primary'))
                  .maxLines(2)
                  .width('100%')
                  .margin({ top: 10 })
                Text(`阅读进度 ${this.chapterProgress(book)}% · ${book.totalChapters}章`)
                  .fontSize(12)
                  .fontColor($r('app.color.ui_text_body'))
                  .maxLines(1)
                  .width('100%')
                  .margin({ top: 4 })
              }
              .width('100%')
              .onClick(() => this.openBook(book))
              .gesture(LongPressGesture().onAction(() => {
                this.openBookActions(book);
              }))
            }
          }, (book: BookRecord) => this.bookRenderKey(book))
          GridItem() {
            Column().height(100)
          }
          .columnStart(0)
          .columnEnd(1)
          .height(100)
        }
        .columnsTemplate('1fr 1fr 1fr')
        .columnsGap(15)
        .rowsGap(20)
        .padding({ left: 2, right: 2, top: 8, bottom: 16 })
        .layoutWeight(1)
      } else {
        List({ space: 12 }) {
          ForEach(this.visibleBooks(), (book: BookRecord) => {
            ListItem() {
              Column() {
                Row() {
                  if(this.cover(book)){
                    Column(){Jacket({bid:this.cover(book),title:book.title})}.width(36).height(51).margin({right:12})
                  }
                  Text(book.title)
                    .fontSize(17)
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.ui_text_primary'))
                    .maxLines(2)
                    .layoutWeight(1)
                  Text(book.pinnedAt > 0 ? '◆' : '')
                    .fontColor($r('app.color.ui_brand'))
                }
                Text(`${book.author} · ${book.fileType.toUpperCase()} · ${book.totalChapters}章`)
                  .fontSize(14)
                  .fontColor($r('app.color.ui_text_body'))
                  .width('100%')
                  .margin({ top: 6 })
                Text(`阅读进度 ${this.chapterProgress(book)}%`)
                  .fontSize(12)
                  .fontColor($r('app.color.ui_text_body'))
                  .width('100%')
                  .margin({ top: 10 })
              }
              .padding(16)
              .width('100%')
              .backgroundColor($r('app.color.ui_shelf_card'))
              .borderRadius(8)
              .border({ width: 1, color: $r('app.color.ui_border') })
              .onClick(() => this.openBook(book))
              .gesture(LongPressGesture().onAction(() => {
                this.openBookActions(book);
              }))
            }
          }, (book: BookRecord) => this.bookRenderKey(book))
        }
        .layoutWeight(1)
        .contentEndOffset(100)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20 })
    .safeAreaPadding({ top: 8 })
  }

  @Builder
  private Discover(){
    OnlineSearch({request:$discoveryRequest})
  }
  @Builder
  private Footprints(){
    Scroll(){
      Column({space:16}){
        Text('足迹').fontSize(31).fontWeight(FontWeight.Bold).width('100%').fontColor($r('app.color.ui_text_primary'))
        Column({space:16}){
          Text('今天读了   '+this.formatMinutes(this.todayReadingMillis())).fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.accent()).width('100%')
          Progress({value:Math.min(this.todayReadingMillis()/60000,this.snapshot.readingGoalMinutes),total:this.snapshot.readingGoalMinutes}).color(this.accent()).width('100%')
          Row(){
            this.HomeStat(this.formatMinutes(this.totalReadingMillis()),'累计阅读')
            this.HomeStat(this.readingStreak()+'天','连续阅读')
          }.width('100%')
        }.padding(20).borderRadius(24).backgroundColor($r('app.color.ui_surface'))
        this.HomeAction('阅读统计','近七天的阅读时长',()=>this.openUtility('stats'))
        this.HomeAction('每日目标',this.snapshot.readingGoalMinutes+' 分钟',()=>this.openUtility('goal'))
        Text('最近阅读').fontSize(21).fontWeight(FontWeight.Bold).width('100%').fontColor($r('app.color.ui_text_primary'))
        ForEach(this.books.slice().sort((a:BookRecord,b:BookRecord)=>b.updatedAt-a.updatedAt).slice(0,12),(b:BookRecord)=>{
          this.HomeAction(b.title,b.author+' · '+this.chapterProgress(b)+'%',()=>this.openBook(b))
        },(b:BookRecord)=>this.bookRenderKey(b))
      }.width('100%').padding({left:20,right:20,top:22,bottom:115})
    }.height('100%').align(Alignment.Top).safeAreaPadding({top:8})
  }
  @Builder
  private MainNavigationContents() {
    TabContent() {
      this.BookshelfContent()
    }
    .tabBar(this.navigationBarStyle($r('sys.symbol.bookshelf'), '书架'))

    TabContent() {
      this.Discover()
    }.tabBar(this.navigationBarStyle($r('sys.symbol.magnifyingglass'),'发现'))
    TabContent() {
      Plaza({level:$plazaLevel,accent:this.accent(),onSearch:(title:string)=>this.openOnlineSearch(title)})
    }.tabBar(this.navigationBarStyle($r('sys.symbol.square_grid_2x2'),'广场'))
    TabContent() {
      this.Footprints()
    }.tabBar(this.navigationBarStyle($r('sys.symbol.clock'),'足迹'))
    TabContent() {
      Column() {
        this.HomePage()
      }
      .width('100%')
      .height('100%')
      .padding({ left: 20, right: 20 })
      .safeAreaPadding({ top: 8 })
    }
    .tabBar(this.navigationBarStyle($r('sys.symbol.person'), '我的'))
  }

  @Builder
  private MainNavigation() {
    if (deviceInfo.sdkApiVersion >= 26) {
      Tabs({
        barPosition: BarPosition.End,
        index: this.tabs.indexOf(this.mainTab),
        controller: this.mainTabsController
      }) {
        this.MainNavigationContents()
      }
      .width('100%')
      .height('100%')
      .safeAreaPadding({ bottom: 8 })
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barPosition(BarPosition.End)
      .barFloatingStyle({
        barWidth: { smallBarWidth: 344, mediumBarWidth: 360, largeBarWidth: 440 },
        barSideMargin: 20,
        barBottomMargin: 12,
        systemMaterial: this.navigationGlass.getMaterial()
      })
      .animationDuration(240)
      .onChange((index: number) => {
        this.mainTab = this.tabs[index];
        if(index===0) this.coverRevision++
      })
    } else {
      // Keep the previous official HDS integration exclusively for API 23–25 devices.
      HdsTabs({
        barPosition: BarPosition.End,
        index: this.tabs.indexOf(this.mainTab),
        controller: this.mainTabsController
      }) {
        this.MainNavigationContents()
      }
      .width('100%')
      .height('100%')
      .safeAreaPadding({ bottom: 8 })
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barPosition(BarPosition.End)
      .barFloatingStyle({
        barWidth: { smallWidth: 344, mediumWidth: 360, largeWidth: 440 },
        barSideMargin: 20,
        barBottomMargin: 12,
        systemMaterialEffect: {
          materialType: this.navigationMaterialType,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        },
        thermoCtrl: true
      })
      .animationDuration(240)
      .onChange((index: number) => {
        this.mainTab = this.tabs[index];
        if(index===0) this.coverRevision++
      })
    }
  }

  @Builder
  private ShelfPage() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Image($r('app.media.bookshelf_bg'))
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .opacity(this.systemDarkMode ? 0 : this.backgroundOpacity * 0.16)

      CoverResolver({books:this.books,revision:$coverRevision})
      Column(){ this.MainNavigation() }.width('100%').height('100%').bindSheet($$this.updatingOffer,this.updateSheet(),{height:310})

      if (this.moreMenuVisible) {
        Column() {
          Text(this.importing ? '导入中…' : '本机导入')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => {
              this.toggleMoreMenu();
              this.importBooks();
            })
          Text(this.gridMode ? '切换列表视图' : '切换网格视图')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => {
              this.toggleGridMode();
            })
          Text('导入记录')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => this.openUtility('imports'))
          Text('书架排序')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => this.cycleSortMode())
          Text('分类筛选')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => this.openUtility('category'))
          Text('阅读统计')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => this.openUtility('stats'))
          Text('阅读目标')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => this.openUtility('goal'))
          Text('书架背景')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => this.openUtility('background'))
          Text('备份数据')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => {
              this.toggleMoreMenu();
              this.exportBackup();
            })
          Text('恢复数据')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => {
              this.toggleMoreMenu();
              this.restoreBackup();
            })
          Text('在线搜书')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => {
              this.openOnlineSearch();
            })
          Text('内置浏览器')
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .height(52)
            .padding({ left: 18 })
            .onClick(() => this.openBrowser())
        }
        .width(220)
        .padding({ top: 10, bottom: 10 })
        .backgroundColor($r('app.color.ui_surface_overlay'))
        .borderRadius(14)
        .shadow({ radius: 18, color: '#44000000', offsetY: 6 })
        .margin({ top: 76, right: 20 })
        .opacity(this.moreMenuProgress)
        .scale({ x: 0.88 + this.moreMenuProgress * 0.12, y: 0.88 + this.moreMenuProgress * 0.12 })
        .translate({ y: (1 - this.moreMenuProgress) * -12 })
      }

      if (this.utilityPage.length > 0) {
        this.UtilityPanel()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.ui_background'))
  }

  @Builder
  private HomePage() {
    Scroll() {
      Column() {
        Row() {
          Text('我的')
            .fontSize(30)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary'))
            .layoutWeight(1)
          if (this.hasAvatar()) {
            Image(`file://${this.snapshot.avatarPath}`)
              .width(56)
              .height(56)
              .borderRadius(28)
              .objectFit(ImageFit.Cover)
              .clip(true)
              .onClick(() => this.openUtility('profile'))
          } else {
            Text(this.snapshot.userName.length > 0 ? this.snapshot.userName.substring(0, 1) : '默')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ui_text_on_accent'))
              .textAlign(TextAlign.Center)
              .width(56)
              .height(56)
              .borderRadius(28)
              .backgroundColor(this.accent())
              .onClick(() => this.openUtility('profile'))
          }
        }
        .width('100%')
        Text(`今日目标 ${Math.floor(this.todayReadingMillis() / 60000)}/${this.snapshot.readingGoalMinutes}分钟 · ${Math.min(100,
          Math.floor(this.todayReadingMillis() / Math.max(1, this.snapshot.readingGoalMinutes * 60000) * 100))}%`)
          .fontSize(16)
          .fontColor($r('app.color.ui_text_primary'))
          .width('100%')
          .margin({ top: 8 })

        Row() {
          this.HomeStat(`${this.snapshot.books.length}本`, '全部书籍')
          this.HomeStat(`${this.snapshot.books.filter((book: BookRecord) => book.finishedAt === 0).length}本`, '正在阅读')
          this.HomeStat(`${this.snapshot.books.filter((book: BookRecord) => book.finishedAt > 0).length}本`, '已读完')
        }
        .width('100%')
        .padding(18)
        .backgroundColor($r('app.color.ui_shelf_card'))
        .borderRadius(18)
        .shadow({ radius: 8, color: '#26000000', offsetY: 3 })
        .margin({ top: 24 })

        Text('界面颜色').fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).width('100%').margin({top:24,bottom:14})
        Row(){
          ForEach(this.names,(name:string,i:number)=>{
            Column({space:6}){
              Text(this.colorIndex===i?'✓':'').fontColor(Color.White).fontSize(18).textAlign(TextAlign.Center)
                .backgroundColor(this.palette[i]).width(34).height(34).borderRadius(17)
              Text(name).fontSize(12).fontColor($r('app.color.ui_text_secondary'))
            }.layoutWeight(1).onClick(()=>{this.colorIndex=i;AppStorage.setOrCreate<number>('readerTint',i);this.db?.putSync('theme',i);this.db?.flush()})
          })
        }.width('100%')
        Text('常用功能')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_primary'))
          .width('100%')
          .margin({ top: 26, bottom: 6 })
        this.HomeAction(this.fanqieWebEnabled ? '账号管理' : '登录账号',
          this.fanqieWebEnabled ? '番茄小说已启用 SVIP 网页登录' : '登录番茄 SVIP 账号，全局同步阅读权限',
          () => this.openUtility('accounts'), 'guide_home_account')
        this.HomeAction('阅读统计', '查看近七天与累计阅读', () => this.openUtility('stats'))
        this.HomeAction('每日阅读目标', `当前 ${this.snapshot.readingGoalMinutes} 分钟`, () => this.openUtility('goal'))
        this.HomeAction('最近阅读', '继续上次阅读的小说', () => this.openUtility('history'))
        this.HomeAction('本机导入', '导入 TXT 或 EPUB', () => {
          this.importBooks();
        })
        this.HomeAction('在线搜书', '选书源搜索并以 TXT / EPUB 后台下载', () => this.openOnlineSearch(), 'guide_home_online')
        this.HomeAction('内置浏览器', '浏览小说站点并直接进入在线阅读', () => this.openBrowser())
        this.HomeAction('番茄小说（兼容服务）', '默认已支持原生公开章节；此处可配置自建正文服务', () => this.openUtility('fanqie'))
        this.HomeAction('WebDAV 同步', '与安卓端同步书籍、进度、书签和笔记', () => this.openUtility('webdav'), 'guide_home_sync')
        this.HomeAction('清除缓存', '清理在线章节缓存与网页临时缓存', () => {
          this.refreshCacheSummary();
          this.openUtility('cache');
        }, 'guide_home_cache')
        this.HomeAction('备份数据', '导出书籍、进度、书签与笔记', () => {
          this.exportBackup();
        })
        this.HomeAction('恢复数据', '从 Zeroria JSON 备份恢复', () => {
          this.restoreBackup();
        })
        this.HomeAction('开源说明', 'AGPL-3.0-only 许可、品牌素材规则与第三方声明', () => this.openUtility('licenses'))
      }
      .width('100%')
      .padding({ top: 28, bottom: 100 })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  private HomeStat(value: string, label: string) {
    Column() {
      Text(value).fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      Text(label).fontSize(13).fontColor($r('app.color.ui_text_body')).margin({ top: 4 })
    }
    .layoutWeight(1)
  }

  @Builder
  private HomeAction(title: string, subtitle: string, action: () => void, viewId: string = '') {
    Row() {
      Column() {
        Text(title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Text(subtitle).fontSize(13).fontColor($r('app.color.ui_text_secondary')).margin({ top: 3 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text('›').fontSize(28).fontColor($r('app.color.ui_text_muted'))
    }
    .width('100%')
    .height(64)
    .padding({ left: 18, right: 18 })
    .backgroundColor($r('app.color.ui_shelf_card'))
    .borderRadius(14)
    .margin({ top: 10 })
    .id(viewId)
    .onClick(action)
  }

  @Builder
  private UtilityPanel() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
      }
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .opacity(this.utilityProgress)
        .onClick(() => this.closeUtility())

      Column() {
        Row() {
          Text(this.utilityPage === 'stats' ? '阅读统计' : this.utilityPage === 'history' ? '最近阅读' :
            this.utilityPage === 'goal' ? '每日阅读目标' : this.utilityPage === 'category' ? '分类筛选' :
              this.utilityPage === 'imports' ? '导入记录' : this.utilityPage === 'background' ? '书架背景' :
                this.utilityPage === 'accounts' ? (this.fanqieWebEnabled ? '账号管理' : '登录账号') :
                  this.utilityPage === 'cache' ? '清除缓存' :
                    this.utilityPage === 'licenses' ? '开源说明' :
                      this.utilityPage === 'fanqie' ? '番茄小说（兼容服务）' : this.utilityPage === 'online' ? '在线搜书' : this.utilityPage === 'webdav' ? 'WebDAV 同步' :
                        this.utilityPage === 'profile' ? '个人与设置' : '书籍管理')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary'))
            .layoutWeight(1)
          Text('×')
            .fontSize(28)
            .fontColor($r('app.color.ui_text_secondary'))
            .width(44)
            .textAlign(TextAlign.Center)
            .onClick(() => this.closeUtility())
        }
        .width('100%')

        if (this.utilityPage === 'stats') {
          Row() {
            this.HomeStat(this.formatMinutes(this.todayReadingMillis()), '今日阅读')
            this.HomeStat(this.formatMinutes(this.totalReadingMillis()), '累计阅读')
            this.HomeStat(`${this.readingStreak()}天`, '连续阅读')
          }
          .width('100%')
          .margin({ top: 22 })
          Text('最近 7 天')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .margin({ top: 26, bottom: 10 })
          Row() {
            ForEach(this.recentReadingDays(), (day: DailyReadingRecord) => {
              Column() {
                Text(`${Math.floor(day.readingMillis / 60000)}`)
                  .fontSize(11)
                  .fontColor($r('app.color.ui_text_secondary'))
                Blank()
                  .width(18)
                  .height(Math.min(100, Math.max(4, Math.floor(day.readingMillis / 60000) * 3)))
                  .backgroundColor(this.accent())
                  .borderRadius({ topLeft: 6, topRight: 6 })
                  .margin({ top: 5 })
                Text(day.date)
                  .fontSize(11)
                  .fontColor($r('app.color.ui_text_secondary'))
                  .margin({ top: 6 })
              }
              .layoutWeight(1)
              .justifyContent(FlexAlign.End)
            }, (day: DailyReadingRecord) => day.date)
          }
          .height(150)
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
          .padding({ left: 4, right: 4 })
        } else if (this.utilityPage === 'history') {
          if (this.snapshot.books.length === 0) {
            Text('还没有阅读记录')
              .fontSize(16)
              .fontColor($r('app.color.ui_text_muted'))
              .margin({ top: 36, bottom: 36 })
          } else {
            List({ space: 4 }) {
              ForEach(this.sortedBooks(this.snapshot.books).slice(0, 10), (book: BookRecord) => {
                ListItem() {
                  Row() {
                    Column() {
                      Text(book.title)
                        .fontSize(16)
                        .fontWeight(FontWeight.Bold)
                        .fontColor($r('app.color.ui_text_primary'))
                        .maxLines(1)
                      Text(`进度 ${book.currentChapterIndex + 1}/${book.totalChapters} · ${this.chapterProgress(book)}%`)
                        .fontSize(13)
                        .fontColor($r('app.color.ui_text_secondary'))
                        .margin({ top: 5 })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    Text('›').fontSize(26).fontColor($r('app.color.ui_text_muted'))
                  }
                  .height(66)
                  .width('100%')
                  .padding({ left: 4, right: 4 })
                  .onClick(() => {
                    this.closeUtility();
                    setTimeout((): void => {
                      this.openBook(book);
                    }, 180);
                  })
                }
              }, (book: BookRecord) => this.bookRenderKey(book))
            }
            .height(480)
            .width('100%')
            .margin({ top: 14 })
          }
        } else if (this.utilityPage === 'goal') {
          Text(`${this.snapshot.readingGoalMinutes} 分钟`)
            .fontSize(36)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.accent())
            .margin({ top: 38 })
          Text('每天留一点时间给阅读')
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .margin({ top: 6, bottom: 24 })
          Slider({ value: this.snapshot.readingGoalMinutes, min: 5, max: 180, step: 5 })
            .selectedColor('#486555')
            .onChange((value: number) => {
              const changed = JSON.parse(JSON.stringify(this.snapshot)) as LibrarySnapshot;
              changed.readingGoalMinutes = Math.round(value);
              this.snapshot = LibraryStore.normalizeSnapshot(changed);
              LibraryStore.save(this.context(), this.snapshot);
            })
          Row() {
            ForEach([15, 30, 60, 90], (minutes: number) => {
              Text(`${minutes}分`)
                .fontSize(14)
                .fontColor(this.snapshot.readingGoalMinutes === minutes ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(40)
                .borderRadius(20)
                .backgroundColor(this.snapshot.readingGoalMinutes === minutes ? this.accent() : $r('app.color.ui_surface_button'))
                .margin({ right: minutes < 90 ? 8 : 0 })
                .onClick(() => {
                  this.snapshot.readingGoalMinutes = minutes;
                  LibraryStore.save(this.context(), this.snapshot);
                  this.snapshot = LibraryStore.load(this.context());
                })
            })
          }
          .width('100%')
          .margin({ top: 24, bottom: 28 })
        } else if (this.utilityPage === 'category') {
          List({ space: 4 }) {
            ForEach(['全部', '正在阅读', '已读完'].concat(this.customCategories()), (category: string) => {
              ListItem() {
                Row() {
                  Text(category)
                    .fontSize(16)
                    .fontColor($r('app.color.ui_text_primary'))
                    .layoutWeight(1)
                  Text(this.categoryFilter === category ? '✓' : '')
                    .fontSize(18)
                    .fontColor(this.accent())
                }
                .height(54)
                .width('100%')
                .padding({ left: 6, right: 6 })
                .onClick(() => {
                  this.categoryFilter = category;
                  this.closeUtility();
                })
              }
            }, (category: string) => category)
          }
          .height(420)
          .width('100%')
          .margin({ top: 12 })
        } else if (this.utilityPage === 'imports') {
          if (this.snapshot.books.length === 0) {
            Text('还没有导入记录')
              .fontSize(16)
              .fontColor($r('app.color.ui_text_muted'))
              .margin({ top: 36, bottom: 36 })
          } else {
            List({ space: 4 }) {
              ForEach(this.snapshot.books.slice().sort((left: BookRecord, right: BookRecord) =>
                right.createdAt - left.createdAt), (book: BookRecord) => {
                ListItem() {
                  Column() {
                    Text(book.title)
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.ui_text_primary'))
                      .width('100%')
                    Text(`${book.fileType.toUpperCase()} · ${book.totalChapters}章 · ${this.localDateKey(book.createdAt)}`)
                      .fontSize(13)
                      .fontColor($r('app.color.ui_text_muted'))
                      .width('100%')
                      .margin({ top: 5 })
                  }
                  .height(64)
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                }
              }, (book: BookRecord) => this.bookRenderKey(book))
            }
            .height(420)
            .width('100%')
            .margin({ top: 12 })
          }
        } else if (this.utilityPage === 'background') {
          Text(`背景透明度 ${Math.round(this.backgroundOpacity * 100)}%`)
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .width('100%')
            .margin({ top: 26, bottom: 12 })
          Slider({ value: this.backgroundOpacity, min: 0.15, max: 0.95, step: 0.05 })
            .selectedColor('#486555')
            .onChange((value: number) => this.backgroundOpacity = value)
          Row() {
            ForEach([0.3, 0.5, 0.7, 0.9], (alpha: number) => {
              Text(`${Math.round(alpha * 100)}%`)
                .fontSize(14)
                .fontColor(Math.abs(this.backgroundOpacity - alpha) < 0.01 ? '#FFFFFF' : '#465049')
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(40)
                .borderRadius(20)
                .backgroundColor(Math.abs(this.backgroundOpacity - alpha) < 0.01 ? '#486555' : '#EEF1ED')
                .margin({ right: alpha < 0.9 ? 8 : 0 })
                .onClick(() => this.backgroundOpacity = alpha)
            })
          }
          .width('100%')
          .margin({ top: 22, bottom: 24 })
        } else if (this.utilityPage === 'online') {
          Text('使用与安卓版本相同的在线书源规则，选择结果后会下载全部章节并直接加入书架。')
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .width('100%')
            .margin({ top: 20, bottom: 14 })
          TextInput({ text: this.onlineKeyword, placeholder: '书名或作者' })
            .height(50)
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .onChange((value: string) => this.onlineKeyword = value)
          Button(this.onlineBusy ? '搜索中…' : '开始搜索')
            .width('100%')
            .height(48)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(this.accent())
            .margin({ top: 14, bottom: 10 })
            .enabled(!this.onlineBusy && this.onlineDownloadingUrl.length === 0)
            .onClick((): void => {
              this.searchOnline();
            })
          if (this.onlineStatus.length > 0) {
            Text(this.onlineStatus)
              .fontSize(13)
              .fontColor(this.onlineStatus.startsWith('下载失败') || this.onlineStatus.startsWith('搜索失败') ? '#B74434' : '#5E6862')
              .width('100%')
              .margin({ top: 4, bottom: 8 })
          }
          if (this.onlineResults.length > 0) {
            List({ space: 8 }) {
              ForEach(this.onlineResults, (result: OnlineBookResult) => {
                ListItem() {
                  Column() {
                    Row() {
                      Column() {
                        Text(result.bookName)
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor($r('app.color.ui_text_primary'))
                          .maxLines(1)
                        Text(`${result.author.length > 0 ? result.author : '未知作者'} · ${result.sourceName}`)
                          .fontSize(12)
                          .fontColor($r('app.color.ui_text_secondary'))
                          .margin({ top: 4 })
                          .maxLines(1)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                      Button(this.onlineDownloadingUrl === result.url ? '下载中' : '下载')
                        .height(36)
                        .fontSize(13)
                        .fontColor($r('app.color.ui_text_on_accent'))
                        .backgroundColor(this.accent())
                        .enabled(this.onlineDownloadingUrl.length === 0 && !this.onlineBusy)
                        .onClick((): void => {
                          this.downloadOnline(result);
                        })
                    }
                    .width('100%')
                    if (result.latestChapter.length > 0) {
                      Text(`最新：${result.latestChapter}`)
                        .fontSize(12)
                        .fontColor($r('app.color.ui_text_muted'))
                        .maxLines(1)
                        .width('100%')
                        .margin({ top: 6 })
                    }
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor($r('app.color.ui_surface_subtle'))
                  .borderRadius(12)
                }
              }, (result: OnlineBookResult) => `${result.sourceId}_${result.url}`)
            }
            .height(390)
            .width('100%')
            .margin({ top: 6 })
          }
        } else if (this.utilityPage === 'accounts') {
          PlatformAccountsSheet({
            tint: this.accent(),
            onOpenFanqieLogin: (): void => this.openFanqieLogin(),
            onDisabled: (): void => {
              this.fanqieWebEnabled = FanqieWeb.enabled(this.context());
            },
            onClose: (): void => this.closeUtility()
          })
        } else if (this.utilityPage === 'cache') {
          Column({ space: 12 }) {
            Text('清理缓存不会删除书架上的书籍、阅读进度、书签、笔记或 WebDAV 配置。')
              .fontSize(14)
              .lineHeight(21)
              .fontColor($r('app.color.ui_text_secondary'))
              .width('100%')
            Column({ space: 6 }) {
              Text('在线章节缓存')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_primary'))
              Text(`当前 ${this.cacheSummary.entries} 个章节缓存 · ${this.formatBytes(this.cacheSummary.bytes)}`)
                .fontSize(13)
                .fontColor($r('app.color.ui_text_secondary'))
              Button('清除在线章节缓存')
                .width('100%')
                .height(42)
                .fontSize(14)
                .fontColor($r('app.color.ui_text_on_accent'))
                .backgroundColor(this.accent())
                .borderRadius(10)
                .margin({ top: 6 })
                .onClick((): void => this.clearOnlineChapterCache())
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(14)

            Column({ space: 6 }) {
              Text('其他临时缓存')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_primary'))
              Text(`网页与临时文件 · ${this.formatBytes(this.browserCacheBytes)}（不退出番茄登录）`)
                .fontSize(13)
                .fontColor($r('app.color.ui_text_secondary'))
              Button('清除临时缓存')
                .width('100%')
                .height(42)
                .fontSize(14)
                .fontColor($r('app.color.ui_text_primary'))
                .backgroundColor($r('app.color.ui_surface_button'))
                .borderRadius(10)
                .margin({ top: 6 })
                .onClick((): void => this.clearTemporaryCache())
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(14)
          }
          .width('100%')
          .padding({ top: 14, bottom: 16 })
        } else if (this.utilityPage === 'licenses') {
          OpenSourcePanel({
            tint: this.accent(),
            onOpenUrl: (url: string): void => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/Browser', params: { initialUrl: url } });
            },
            onClose: (): void => this.closeUtility()
          })
        } else if (this.utilityPage === 'fanqie') {
          FanqieSettings({ tint:this.accent() })
        } else if (this.utilityPage === 'webdav') {
          Text('同步目录和数据格式与安卓版本一致：NovelReaderSync/manifest.json（schema 1）、书籍对象包、阅读进度、书签和笔记可双向互通。')
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .width('100%')
            .margin({ top: 18, bottom: 12 })
          TextInput({ text: this.webDavUrl, placeholder: 'WebDAV 地址，例如 https://dav.example.com/user/' })
            .height(48)
            .fontSize(15)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .onChange((value: string): void => {
              this.webDavUrl = value;
            })
          TextInput({ text: this.webDavUsername, placeholder: '用户名' })
            .height(48)
            .fontSize(15)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .margin({ top: 10 })
            .onChange((value: string): void => {
              this.webDavUsername = value;
            })
          TextInput({ text: this.webDavPassword, placeholder: '应用密码' })
            .type(InputType.Password)
            .height(48)
            .fontSize(15)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .margin({ top: 10 })
            .onChange((value: string): void => {
              this.webDavPassword = value;
            })
          if (this.webDavStatus.length > 0) {
            Text(`${this.webDavStatus}${this.webDavBusy ? ` · ${this.webDavProgress}%` : ''}`)
              .fontSize(13)
              .fontColor(this.webDavStatus.indexOf('失败') >= 0 ? '#B74434' : '#5E6862')
              .width('100%')
              .margin({ top: 12 })
          }
          Row() {
            Button('保存')
              .layoutWeight(1)
              .height(44)
              .fontColor($r('app.color.ui_text_primary'))
              .backgroundColor($r('app.color.ui_surface_button'))
              .enabled(!this.webDavBusy)
              .onClick((): void => this.saveWebDav())
            Button('测试连接')
              .layoutWeight(1)
              .height(44)
              .fontColor($r('app.color.ui_text_primary'))
              .backgroundColor($r('app.color.ui_surface_button'))
              .margin({ left: 10 })
              .enabled(!this.webDavBusy)
              .onClick((): void => {
                this.testWebDav();
              })
          }
          .width('100%')
          .margin({ top: 14 })
          Button(this.webDavBusy ? '同步中…' : '立即双向同步')
            .width('100%')
            .height(48)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(this.accent())
            .margin({ top: 10, bottom: 8 })
            .enabled(!this.webDavBusy)
            .onClick((): void => {
              this.syncWebDav();
            })
        } else if (this.utilityPage === 'profile') {
          Row({ space: 14 }) {
            if (this.hasAvatar()) {
              Image(`file://${this.snapshot.avatarPath}`)
                .width(64)
                .height(64)
                .borderRadius(32)
                .objectFit(ImageFit.Cover)
                .clip(true)
            } else {
              Text(this.snapshot.userName.length > 0 ? this.snapshot.userName.substring(0, 1) : '默')
                .fontSize(24)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_on_accent'))
                .textAlign(TextAlign.Center)
                .width(64)
                .height(64)
                .borderRadius(32)
                .backgroundColor(this.accent())
            }
            Column({ space: 8 }) {
              Button('选择头像')
                .height(36)
                .fontSize(14)
                .fontColor($r('app.color.ui_text_on_accent'))
                .backgroundColor(this.accent())
                .borderRadius(10)
                .onClick((): void => {
                  this.pickAvatar();
                })
              if (this.hasAvatar()) {
                Text('恢复默认头像')
                  .fontSize(13)
                  .fontColor($r('app.color.ui_text_secondary'))
                  .onClick((): void => this.clearAvatar())
              }
            }
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .margin({ top: 18 })
          TextInput({ text: this.profileNameDraft, placeholder: '昵称' })
            .height(50)
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .margin({ top: 20 })
            .onChange((value: string) => this.profileNameDraft = value)
          Button('保存昵称')
            .width('100%')
            .height(46)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(this.accent())
            .margin({ top: 12 })
            .onClick(() => this.saveProfile())
          Button('重新查看新手教程')
            .width('100%')
            .height(46)
            .fontColor($r('app.color.ui_text_primary'))
            .backgroundColor($r('app.color.ui_surface_button'))
            .margin({ top: 12 })
            .onClick(() => this.replayOnboarding())
          Button('开源说明与许可')
            .width('100%')
            .height(46)
            .fontColor($r('app.color.ui_text_primary'))
            .backgroundColor($r('app.color.ui_surface_button'))
            .margin({ top: 12 })
            .onClick(() => this.openUtility('licenses'))
          Button('清除阅读统计')
            .width('100%')
            .height(46)
            .fontColor($r('app.color.ui_text_error'))
            .backgroundColor($r('app.color.ui_surface_error'))
            .margin({ top: 12 })
            .onClick(() => this.confirmClearReadingStats())
          Text('Zeroria HarmonyOS\n支持 TXT / EPUB 本地阅读、书签、笔记、统计和备份恢复。')
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .textAlign(TextAlign.Center)
            .width('100%')
            .margin({ top: 24, bottom: 12 })
        } else if (this.utilityPage === 'book') {
          TextInput({ text: this.bookTitleDraft, placeholder: '书名' })
            .maxLength(80)
            .height(48)
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .margin({ top: 18 })
            .onChange((value: string) => this.bookTitleDraft = value)
          TextInput({ text: this.bookCategoryDraft, placeholder: '分类' })
            .maxLength(20)
            .height(48)
            .fontSize(16)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .margin({ top: 12, bottom: 8 })
            .onChange((value: string) => this.bookCategoryDraft = value)
          Button('保存书名与分类')
            .width('100%')
            .height(46)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(this.accent())
            .margin({ top: 10 })
            .onClick(() => this.saveSelectedBookDetails())
          if (this.selectedBook() !== undefined) {
            Button(this.selectedBookPinned() ? '取消置顶' : '置顶书籍')
              .width('100%')
              .height(46)
              .fontColor($r('app.color.ui_text_primary'))
              .backgroundColor($r('app.color.ui_surface_button'))
              .margin({ top: 10 })
              .onClick(() => this.toggleSelectedBookPin())
            Button(this.selectedBookFinished() ? '标为正在阅读' : '标为已读完')
              .width('100%')
              .height(46)
              .fontColor($r('app.color.ui_text_primary'))
              .backgroundColor($r('app.color.ui_surface_button'))
              .margin({ top: 10 })
              .onClick(() => this.toggleSelectedBookFinished())
            Button('移除书籍')
              .width('100%')
              .height(46)
              .fontColor($r('app.color.ui_text_error'))
              .backgroundColor($r('app.color.ui_surface_error'))
              .margin({ top: 10, bottom: 8 })
              .onClick((): void => {
                const book = this.selectedBook();
                this.closeUtility();
                if (book !== undefined) {
                  setTimeout((): void => {
                    this.removeBook(book);
                  }, 180);
                }
              })
          }
        }
      }
      .width('92%')
      .padding({ left: 22, right: 22, top: 20, bottom: 20 })
      .backgroundColor($r('app.color.ui_surface_overlay'))
      .borderRadius(22)
      .shadow({ radius: 22, color: '#44000000', offsetY: 8 })
      .opacity(this.utilityProgress)
      .scale({ x: 0.92 + this.utilityProgress * 0.08, y: 0.92 + this.utilityProgress * 0.08 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private ReaderSelectionMenu() {
    Column() {
      Row() {
        Text(this.readerSelectionHasMark() ? '删除标记' : '标记')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_on_accent'))
          .height(42)
          .padding({ left: 18, right: 18 })
          .textAlign(TextAlign.Center)
          .onClick((): void => {
            if (this.readerSelectionHasMark()) {
              this.deleteReaderMarks();
            } else {
              this.readerSelectionColorVisible = !this.readerSelectionColorVisible;
            }
          })
        Text('复制')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_on_accent'))
          .height(42)
          .padding({ left: 18, right: 18 })
          .textAlign(TextAlign.Center)
          .onClick((): void => {
            this.copyReaderSelection();
          })
        Text('评论')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_on_accent'))
          .height(42)
          .padding({ left: 18, right: 18 })
          .textAlign(TextAlign.Center)
          .onClick((): void => this.commentReaderSelection())
      }
      if (this.readerSelectionColorVisible) {
        Row({ space: 12 }) {
          ForEach(['#E35D5B', '#DDAA43', '#4B87D6', '#4D9B69', '#D56B9A'], (color: string) => {
            Text('━━')
              .fontSize(18)
              .fontColor(color)
              .width(34)
              .height(32)
              .textAlign(TextAlign.Center)
              .onClick((): void => this.saveReaderMark(color))
          }, (color: string): string => color)
        }
        .padding({ left: 10, right: 10, bottom: 6 })
      }
    }
    .backgroundColor($r('app.color.ui_selection_surface'))
    .borderRadius(12)
    .shadow({ radius: 10, color: '#55000000', offsetY: 4 })
  }

  private currentPageBodyText(): string {
    const fullText = this.readerCurrentPageText;
    if (this.readerPageIndex !== 0) {
      return fullText;
    }
    const titleLength = Math.min(fullText.length, this.currentChapter().title.length);
    return fullText.substring(titleLength).trim();
  }

  private currentPageBodyAbsoluteStart(): number {
    const fullText = this.readerCurrentPageText;
    const body = this.currentPageBodyText();
    const localStart = body.length === 0 ? Math.min(fullText.length, this.currentChapter().title.length) :
      Math.max(0, fullText.indexOf(body, Math.min(fullText.length, this.currentChapter().title.length)));
    return this.currentPageAbsoluteStart() + localStart;
  }

  private currentSelectablePageText(): string {
    return this.readerPageIndex === 0 ? this.currentPageBodyText() : this.readerCurrentPageText;
  }

  private currentSelectablePageAbsoluteStart(): number {
    return this.readerPageIndex === 0 ? this.currentPageBodyAbsoluteStart() : this.currentPageAbsoluteStart();
  }

  @Builder
  private PagedText() {
    Text(undefined, { controller: this.currentPagedTextController() }) {
      ForEach(this.readerTextSegments(this.currentSelectablePageText(),
        this.currentSelectablePageAbsoluteStart(), this.chapterIndex),
        (segment: ReaderTextSegment, index: number) => {
          if (segment.marked) {
            Span(segment.text)
              .decoration({ type: TextDecorationType.Underline, color: segment.color })
          } else {
            Span(segment.text)
          }
        }, (segment: ReaderTextSegment, index: number): string =>
          `${this.currentSelectablePageAbsoluteStart()}_${index}_${segment.text.length}`)
    }
    .fontSize(this.readerTextSize)
    .fontColor(this.readerTextColor())
    .lineHeight(this.readerTextSize * this.readerLineHeight)
    .width('100%')
    .id(`reader_page_${this.chapterIndex}_${this.readerPageIndex}_${this.currentSelectablePageAbsoluteStart()}`)
    .textSelectable(TextSelectableMode.SELECTABLE_FOCUSABLE)
    .copyOption(CopyOptions.LocalDevice)
    .bindSelectionMenu(TextSpanType.TEXT, this.ReaderSelectionMenu, TextResponseType.LONG_PRESS, {
      onAppear: (): void => this.showReaderSelectionMenu(),
      onDisappear: (): void => this.hideReaderSelectionMenu()
    })
    .onTextSelectionChange((selectionStart: number, selectionEnd: number): void => {
      this.updateReaderSelection(this.currentSelectablePageText(), this.currentSelectablePageAbsoluteStart(),
        this.currentPagedTextController(), selectionStart, selectionEnd);
    })
  }

  @Builder
  private PagedLayer(target: boolean) {
    Column() {
      if (this.pageLayerIndex(target) === 0 && this.pageLayerChapter(target) >= 0 &&
        this.pageLayerChapter(target) < this.chapters.length) {
        Text(this.chapters[this.pageLayerChapter(target)].title)
          .fontSize(this.readerTextSize + 5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.readerTextColor())
          .textAlign(TextAlign.Center)
          .width('100%')
          .margin({ bottom: 28 })
        if (target) {
          Text(this.pageLayerText(true).substring(Math.min(this.pageLayerText(true).length,
            this.chapters[this.pageLayerChapter(true)].title.length)).trim())
            .fontSize(this.readerTextSize)
            .fontColor(this.readerTextColor())
            .lineHeight(this.readerTextSize * this.readerLineHeight)
            .width('100%')
        } else {
          this.PagedText()
        }
      } else {
        if (target) {
          Text(this.pageLayerText(true))
            .fontSize(this.readerTextSize)
            .fontColor(this.readerTextColor())
            .lineHeight(this.readerTextSize * this.readerLineHeight)
            .width('100%')
        } else {
          this.PagedText()
        }
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: this.readerHorizontalPadding(), right: this.readerHorizontalPadding(),
      top: this.readerSafeTop(), bottom: 60 })
    .backgroundColor(this.readerBackground())
    .opacity(this.pageLayerOpacity(target))
    .translate({ x: this.pageLayerTranslation(target) })
    .rotate({x:0,y:1,z:0,centerX:'0%',centerY:'50%',perspective:1200,
      angle:!this.curl || !this.pageDragActive ? 0 : this.pageDragDirection<0 ?
        (target?0:-90*this.pageDragProgress()) : (target?-90*(1-this.pageDragProgress()):0)})
    .zIndex(this.curl && this.pageDragActive && (target===(this.pageDragDirection>0))?2:0)
    .shadow({radius:this.curl && this.pageDragActive?14:0,color:'#37000000',offsetX:4})
  }

  @Builder
  private PagedReader() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.pageDragActive) {
        this.PagedLayer(true)
      }

      this.PagedLayer(false)

      Text(`${this.readerPageIndex + 1}/${Math.max(1, this.readerPages.length)}`)
        .fontSize(12)
        .fontColor(AppTheme.readerSecondaryTextColor(this.readerThemeMode, this.systemDarkMode))
        .position({ x: '82%', y: '94%' })
        .opacity(this.pageDragActive ? 0 : 1)
    }
    .width('100%')
    .height('100%')
    .layoutWeight(1)
    .clip(true)
    .onAreaChange((oldArea: Area, area: Area): void => {
      const width = Number(area.width);
      const height = Number(area.height);
      if (width > 0 && height > 0 && (Math.abs(width - this.readerViewportWidth) > 1 ||
        Math.abs(height - this.readerViewportHeight) > 1)) {
        this.readerViewportWidth = width;
        this.readerViewportHeight = height;
        this.rebuildReaderPages();
      }
    })
    .onTouch((event: TouchEvent): void => {
      this.handlePagedTouch(event);
    })
  }

  @Builder
  private ReaderBackIcon() {
    Row() {
      SymbolGlyph($r('sys.symbol.chevron_left'))
        .fontSize(22)
        .fontColor([$r('sys.color.font_primary')])
    }
    .width('100%')
    .height(48)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private ReaderBookTitle() {
    Column() {
      Text(this.currentBookTitle())
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(`${this.chapterIndex + 1} / ${this.chapters.length}`)
        .fontSize(11)
        .fontColor($r('sys.color.font_secondary'))
        .maxLines(1)
    }
    .width('100%')
    .height(48)
    .padding({ left: 16, right: 16 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private ReaderFloatingLabel(title: boolean) {
    if (title) {
      this.ReaderBookTitle()
    } else {
      this.ReaderBackIcon()
    }
  }

  private handleReaderTopControl(title: boolean): void {
    // The title is a real native light-feedback target, but has no application action.
    if (!title && this.readerControlsVisible) this.closeReader();
  }

  @Builder
  private ReaderFloatingControl(title: boolean) {
    Stack() {
      if (deviceInfo.sdkApiVersion >= 26) {
        // Use the same native floating material container as the working reader footer.
        Tabs({ barPosition: BarPosition.End, index: 0 }) {
          TabContent() {
            Column()
          }
          .tabBar(this.ReaderFloatingLabel(title))
        }
        .width('100%')
        .height('100%')
        .barHeight(48, true)
        .safeAreaPadding({ bottom: 0 })
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barFloatingStyle({
          barWidth: {
            smallBarWidth: title ? this.readerTitleWidth() : 48,
            mediumBarWidth: title ? this.readerTitleWidth() : 48,
            largeBarWidth: title ? this.readerTitleWidth() : 48
          },
          barSideMargin: 0,
          barBottomMargin: 0,
          maskHeight: 0,
          maskColor: Color.Transparent,
          systemMaterial: this.navigationGlass.getMaterial()
        })
        .animationDuration(0)
        .onTabBarClick(() => this.handleReaderTopControl(title))
      } else {
        Button({ type: title ? ButtonType.Capsule : ButtonType.Circle }) {
          this.ReaderFloatingLabel(title)
        }
        .width(title ? this.readerTitleWidth() : 48)
        .height(48)
        .buttonStyle(ButtonStyleMode.NORMAL)
        .backgroundColor($r('app.color.ui_surface'))
        .onClick(() => this.handleReaderTopControl(title))
      }
    }
    // Clip the native bar's surrounding mask to the control, not a rectangular header.
    .width(title ? this.readerTitleWidth() : 48)
    .height(48)
    .borderRadius(24)
    .clip(true)
    .accessibilityGroup(true)
    .accessibilityText(title ? `${this.currentBookTitle()}，${this.chapterIndex + 1} / ${this.chapters.length}` : '返回书架')
    .hitTestBehavior(this.readerControlsVisible ? HitTestMode.Default : HitTestMode.None)
  }

  @Builder
  private ReaderTopControls() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() {
        this.ReaderFloatingControl(false)
      }
      .width(48)
      .height(48)
      .position({ x: 16, y: this.readerControlsTop() })

      Stack() {
        this.ReaderFloatingControl(true)
      }
      .width(this.readerTitleWidth())
      .height(48)
      .position({ x: (this.readerViewportWidth - this.readerTitleWidth()) / 2,
        y: this.readerControlsTop() })
    }
    .height(this.readerControlsTop() + 60)
    .width('100%')
    .opacity(this.readerControlsProgress)
    .translate({ y: (this.readerControlsProgress - 1) * (this.readerControlsTop() + 60) })
    .position({ x: 0, y: 0 })
    .accessibilityLevel(this.readerControlsVisible ? 'auto' : 'no-hide-descendants')
    .hitTestBehavior(this.readerControlsVisible ? HitTestMode.Transparent : HitTestMode.None)
  }

  @Builder
  private ReaderNavigationContents() {
      TabContent() {
        Column()
      }
      .tabBar(this.readerAction(0, $r('sys.symbol.list_bullet'), '目录'))
      TabContent() {
        Column()
      }
      .tabBar(this.readerAction(1, $r('sys.symbol.bookmark'),
        this.isCurrentBookmarked() ? '已书签' : '书签', this.isCurrentBookmarked()))
      TabContent() {
        Column()
      }
      .tabBar(this.readerAction(2, $r('sys.symbol.pencil_tip'),
        this.readerReadMode === 0 ? '长按标记' : '长按笔记'))
      TabContent() {
        Column()
      }
      .tabBar(this.readerAction(3, $r('sys.symbol.gearshape'), '设置'))
  }

  @Builder
  private ReaderBottomControls() {
    // Only the footer belongs to these tabs; the reading viewport is not a tab page.
    Stack() {
      if (deviceInfo.sdkApiVersion >= 26) {
        Tabs({ barPosition: BarPosition.End, index: this.readerNavigationIndex }) {
          this.ReaderNavigationContents()
        }
        .width('100%')
        .height('100%')
        .safeAreaPadding({ bottom: 8 })
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barPosition(BarPosition.End)
        .barFloatingStyle({
          barWidth: { smallBarWidth: 320, mediumBarWidth: 420, largeBarWidth: 520 },
          barSideMargin: 16,
          barBottomMargin: 12,
          systemMaterial: this.navigationGlass.getMaterial()
        })
        .animationDuration(180)
      } else {
        HdsTabs({ barPosition: BarPosition.End, index: this.readerNavigationIndex }) {
          this.ReaderNavigationContents()
        }
        .width('100%')
        .height('100%')
        .safeAreaPadding({ bottom: 8 })
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barPosition(BarPosition.End)
        .barFloatingStyle({
          barWidth: { smallWidth: 320, mediumWidth: 420, largeWidth: 520 },
          barSideMargin: 16,
          barBottomMargin: 12,
          systemMaterialEffect: {
            materialType: this.navigationMaterialType,
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
          },
          thermoCtrl: true
        })
        .animationDuration(180)
      }
    }
    .width('100%')
    .height(132)
    .opacity(this.readerControlsProgress)
    .translate({ y: (1 - this.readerControlsProgress) * 132 })
    .position({ x: 0, y: Math.max(0, this.readerViewportHeight - 132) })
    .accessibilityLevel(this.readerControlsVisible ? 'auto' : 'no-hide-descendants')
    .hitTestBehavior(this.readerControlsVisible ? HitTestMode.Default : HitTestMode.None)
  }

  @Builder
  private ReaderPage() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        if (this.isComicBook()) {
          ComicReader({
            chapters: this.chapters,
            chapterIndex: $chapterIndex,
            readMode: this.readerReadMode,
            backgroundColorValue: this.readerBackground(),
            textColorValue: this.readerTextColor(),
            safeTop: this.readerSafeTop(),
            onToggleControls: (): void => this.toggleReaderControls(),
            onPageChanged: (index: number): void => this.onComicPageChanged(index)
          })
        } else if (this.readerReadMode === 1) {
          Scroll(this.readerScroller) {
          Column() {
            if (this.chapterIndex > 0) {
              Row() {
                Text(`↑ 下拉或点此返回上一章 · ${this.chapters[this.chapterIndex - 1].title}`)
                  .fontSize(13)
                  .fontColor(AppTheme.readerSecondaryTextColor(this.readerThemeMode, this.systemDarkMode))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: this.readerSafeTop(), bottom: 10 })
              .onClick((): void => this.retreatScroll())
            }
            Text(this.currentChapter().title)
              .fontSize(this.readerTextSize + 5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.readerTextColor())
              .textAlign(TextAlign.Center)
              .width('100%')
              .margin({ top: this.chapterIndex > 0 ? 12 : this.readerSafeTop(), bottom: 32 })
              .onClick(() => this.toggleReaderControls())

            ForEach(this.paragraphs(), (paragraph: string, index: number) => {
              Text(undefined, { controller: this.paragraphTextController(index) }) {
                ForEach(this.readerTextSegments(`　　${paragraph}`, this.paragraphAbsoluteStart(index), this.chapterIndex),
                  (segment: ReaderTextSegment, segmentIndex: number) => {
                    if (segment.marked) {
                      Span(segment.text)
                        .decoration({ type: TextDecorationType.Underline, color: segment.color })
                    } else {
                      Span(segment.text)
                    }
                  }, (segment: ReaderTextSegment, segmentIndex: number): string =>
                    `${this.chapterIndex}_${index}_${segmentIndex}_${segment.text.length}`)
                if (this.notesAt(index).length > 0) {
                  Span(`  ◉ ${this.notesAt(index).length}`)
                    .fontColor('#C58A2D')
                    .fontWeight(FontWeight.Bold)
                }
              }
              .fontSize(this.readerTextSize)
              .fontColor(this.readerTextColor())
              .lineHeight(this.readerTextSize * this.readerLineHeight)
              .width('100%')
              .margin({ bottom: 15 })
              .textSelectable(TextSelectableMode.SELECTABLE_FOCUSABLE)
              .copyOption(CopyOptions.LocalDevice)
              .bindSelectionMenu(TextSpanType.TEXT, this.ReaderSelectionMenu, TextResponseType.LONG_PRESS, {
                onAppear: (): void => this.showReaderSelectionMenu(),
                onDisappear: (): void => this.hideReaderSelectionMenu()
              })
              .onTextSelectionChange((selectionStart: number, selectionEnd: number): void => {
                this.updateReaderSelection(`　　${paragraph}`, this.paragraphAbsoluteStart(index),
                  this.paragraphTextController(index), selectionStart, selectionEnd);
              })
              .onClick((): void => {
                if (this.readerSelectionStart >= 0) {
                  this.closeReaderSelection();
                  return;
                }
                const notes = this.notesAt(index);
                if (notes.length > 0) {
                  this.openNoteEditor(index, notes[0]);
                } else {
                  this.toggleReaderControls();
                }
              })
            }, (paragraph: string, index: number) => `${this.chapterIndex}_${index}_${paragraph.length}`)

            if(this.chapterIndex+1<this.chapters.length){
              Column(){
                Text(this.chapters[this.chapterIndex+1].title).fontSize(this.readerTextSize+5).fontWeight(FontWeight.Bold)
                  .fontColor(this.readerTextColor()).textAlign(TextAlign.Center).width('100%')
                  .margin({top:this.readerSafeTop(),bottom:32})
                ForEach(this.paragraphsForChapter(this.chapterIndex+1).slice(0,25),(p:string)=>{
                  Text('　　'+p).fontSize(this.readerTextSize).fontColor(this.readerTextColor())
                    .lineHeight(this.readerTextSize*this.readerLineHeight).width('100%').margin({bottom:15})
                },(p:string,i:number)=>String(this.chapterIndex+1)+'-'+i+'-'+p.length)
              }.width('100%').constraintSize({minHeight:this.readerViewportHeight+80}).justifyContent(FlexAlign.Start)
                .onAreaChange((_,area)=>{
                  this.nextBoundary = Number(area.position.y);
                  if (this.pendingScrollToBottom && this.nextBoundary > 0) {
                    this.finishRetreatScroll();
                  }
                })
                .onClick(()=>this.changeChapter(this.chapterIndex+1))
            } else {
            Row() {
              Button('上一章')
                .enabled(this.chapterIndex > 0)
                .fontColor(this.readerTextColor())
                .backgroundColor('#00000000')
                .onClick(() => this.changeChapter(this.chapterIndex - 1))
              Blank()
              Button(this.chapterIndex + 1 >= this.chapters.length ? '已读完' : '下一章')
                .enabled(this.chapterIndex + 1 < this.chapters.length || this.pendingChapters())
                .fontColor(this.readerTextColor())
                .backgroundColor('#00000000')
                .onClick(() => this.changeChapter(this.chapterIndex + 1))
            }
            .width('100%')
            .margin({ top: 24, bottom: 60 })
            }
          }
          .width('100%')
          .padding({ left: this.readerHorizontalPadding(), right: this.readerHorizontalPadding() })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onTouch((event: TouchEvent): void => this.handleScrollTouch(event))
        .onDidScroll((_xOffset: number, yOffset: number): void => {
          const currentY = this.readerScroller.currentOffset()?.yOffset ?? 0;
          const deltaY = yOffset !== 0 ? yOffset : (currentY - this.lastScrollY);
          this.lastScrollY = currentY;
          this.updateScrollOffset();
          if (ScrollChapterLogic.shouldRetreatByOverscroll(currentY, this.chapterIndex)) {
            this.retreatScroll();
          } else {
            this.advanceScroll(deltaY);
          }
        })
        .onScrollStop(() => {
          this.updateScrollOffset();
          this.persistProgress();
        })
        } else {
          this.PagedReader()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.readerBackground())
      .onAreaChange((oldArea: Area, area: Area): void => {
        const width = Number(area.width);
        const height = Number(area.height);
        if (width > 0 && height > 0 && (Math.abs(width - this.readerViewportWidth) > 1 ||
          Math.abs(height - this.readerViewportHeight) > 1)) {
          this.readerViewportWidth = width;
          this.readerViewportHeight = height;
          if (this.readerReadMode === 0) {
            this.rebuildReaderPages();
          }
        }
      })

      this.ReaderTopControls()
      this.ReaderBottomControls()

      if (this.showCatalog) {
        Row() {
          Column() {
            Row() {
              Text('目录')
                .fontSize(23)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_primary'))
              Blank()
              Text('×')
                .fontSize(28)
                .fontColor($r('app.color.ui_text_secondary'))
                .onClick(() => this.closeCatalog())
            }
            .width('100%')
            .padding({ left: 20, right: 20, top: 24, bottom: 10 })

            Row() {
              ForEach([['bookmark', '书签'], ['catalog', '目录'], ['note', '笔记']], (tab: Array<string>) => {
                Column() {
                  Text(tab[1])
                    .fontSize(15)
                    .fontWeight(this.drawerTab === tab[0] ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.drawerTab === tab[0] ? this.accent() : $r('app.color.ui_text_muted'))
                  Blank()
                    .width(28)
                    .height(3)
                    .borderRadius(2)
                    .backgroundColor(this.drawerTab === tab[0] ? this.accent() : '#00000000')
                    .margin({ top: 8 })
                }
                .layoutWeight(1)
                .onClick(() => this.drawerTab = tab[0])
              }, (tab: Array<string>) => tab[0])
            }
            .height(52)
            .width('100%')
            .border({ width: { bottom: 0.5 }, color: '#DDE1DC' })

            if (this.drawerTab === 'catalog') {
              if (this.isComicBook()) {
                Grid(this.catalogScroller) {
                  ForEach(this.chapters, (chapter: ChapterRecord, index: number) => {
                    GridItem() {
                      Column({ space: 4 }) {
                        if (this.comicThumbUri(chapter).length > 0) {
                          Image(this.comicThumbUri(chapter))
                            .width('100%')
                            .aspectRatio(0.72)
                            .objectFit(ImageFit.Cover)
                            .borderRadius(8)
                            .border({
                              width: index === this.chapterIndex ? 2 : 0.5,
                              color: index === this.chapterIndex ? this.accent() : $r('app.color.ui_border')
                            })
                        } else {
                          Column() {
                            Text(chapter.title)
                              .fontSize(12)
                              .fontColor($r('app.color.ui_text_secondary'))
                              .maxLines(3)
                              .textAlign(TextAlign.Center)
                          }
                          .width('100%')
                          .aspectRatio(0.72)
                          .justifyContent(FlexAlign.Center)
                          .padding(6)
                          .backgroundColor($r('app.color.ui_surface_subtle'))
                          .borderRadius(8)
                          .border({
                            width: index === this.chapterIndex ? 2 : 0.5,
                            color: index === this.chapterIndex ? this.accent() : $r('app.color.ui_border')
                          })
                        }
                        Text(`${index + 1}`)
                          .fontSize(12)
                          .fontWeight(index === this.chapterIndex ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(index === this.chapterIndex ? this.accent() : $r('app.color.ui_text_secondary'))
                      }
                      .width('100%')
                      .onClick(() => this.changeChapter(index))
                    }
                  }, (chapter: ChapterRecord, index: number) => `thumb_${index}_${chapter.title}`)
                }
                .columnsTemplate('1fr 1fr 1fr')
                .columnsGap(8)
                .rowsGap(10)
                .padding({ left: 14, right: 14, top: 12, bottom: 16 })
                .layoutWeight(1)
                .scrollBar(BarState.On)
              } else {
              List({scroller:this.catalogScroller}) {
                ForEach(this.chapters, (chapter: ChapterRecord, index: number) => {
                  ListItem() {
                    Row() {
                      Text(`${index + 1}`)
                        .fontSize(13)
                        .fontColor(index === this.chapterIndex ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_muted'))
                        .textAlign(TextAlign.Center)
                        .width(30)
                        .height(30)
                        .borderRadius(15)
                        .backgroundColor(index === this.chapterIndex ? this.accent() : $r('app.color.ui_surface_button'))
                      Text(chapter.title)
                        .fontSize(16)
                        .fontColor(index === this.chapterIndex ? this.accent() : $r('app.color.ui_text_primary'))
                        .fontWeight(index === this.chapterIndex ? FontWeight.Bold : FontWeight.Normal)
                        .maxLines(2)
                        .layoutWeight(1)
                        .margin({ left: 12 })
                    }
                    .width('100%')
                    .padding({ left: 18, right: 18, top: 13, bottom: 13 })
                    .onClick(() => this.changeChapter(index))
                  }
                }, (chapter: ChapterRecord, index: number) => `${index}_${chapter.title}`)
              }
              .layoutWeight(1)
              .scrollBar(BarState.On).scrollBarWidth(7).scrollBarColor(this.accent())
              .onAppear(()=>{setTimeout(()=>{if(this.showCatalog && this.drawerTab==='catalog') this.catalogScroller.scrollToIndex(this.chapterIndex,false,ScrollAlign.CENTER)},60)})
              }
            } else if (this.drawerTab === 'bookmark') {
              if (this.currentBookmarks().length === 0) {
                Text('还没有书签')
                  .fontSize(16)
                  .fontColor($r('app.color.ui_text_muted'))
                  .margin({ top: 44 })
              } else {
                List() {
                  ForEach(this.currentBookmarks(), (bookmark: BookmarkRecord) => {
                    ListItem() {
                      Column() {
                        Text(bookmark.chapterTitle)
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor($r('app.color.ui_text_primary'))
                          .maxLines(1)
                          .width('100%')
                        Text(bookmark.summary)
                          .fontSize(13)
                          .fontColor($r('app.color.ui_text_secondary'))
                          .maxLines(2)
                          .width('100%')
                          .margin({ top: 6 })
                      }
                      .width('100%')
                      .padding({ left: 18, right: 18, top: 14, bottom: 14 })
                      .onClick(() => this.openBookmark(bookmark))
                    }
                  }, (bookmark: BookmarkRecord) => bookmark.id)
                }
                .layoutWeight(1)
              }
            } else {
              if (this.currentNotes().length === 0) {
                Text('还没有笔记')
                  .fontSize(16)
                  .fontColor($r('app.color.ui_text_muted'))
                  .margin({ top: 44 })
              } else {
                List() {
                  ForEach(this.currentNotes(), (note: NoteRecord) => {
                    ListItem() {
                      Column() {
                        Text(note.selectedText)
                          .fontSize(14)
                          .fontColor($r('app.color.ui_text_body'))
                          .maxLines(2)
                          .width('100%')
                        Text(note.noteText)
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor($r('app.color.ui_text_primary'))
                          .maxLines(2)
                          .width('100%')
                          .margin({ top: 7 })
                      }
                      .width('100%')
                      .padding({ left: 18, right: 18, top: 14, bottom: 14 })
                      .onClick(() => this.openDrawerNote(note))
                    }
                  }, (note: NoteRecord) => note.id)
                }
                .layoutWeight(1)
              }
            }
          }
          .width('84%')
          .height('100%')
          .backgroundColor($r('app.color.ui_surface_overlay'))
          .translate({ x: (this.catalogProgress - 1) * 360 })
          Blank()
            .layoutWeight(1)
            .height('100%')
            .backgroundColor('#66000000')
            .opacity(this.catalogScrimProgress)
            .onClick(() => this.closeCatalog())
        }
        .width('100%')
        .height('100%')
      }

      if (this.showSettings) {
        Scroll() {
        Column() {
          Row() {
            Text('阅读设置')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ui_text_primary'))
            Blank()
            Text('完成')
              .fontSize(16)
              .fontColor(this.accent())
              .onClick(() => this.closeSettings())
          }
          .width('100%')

          Row() {
            Text('平滑')
              .fontSize(14)
              .fontColor(this.readerReadMode === 0 && !this.curl ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(40)
              .borderRadius(20)
              .backgroundColor(this.readerReadMode === 0 && !this.curl ? this.accent() : $r('app.color.ui_surface_button'))
              .margin({ right: 8 })
              .onClick((): void => {
                this.curl=false
                this.db?.putSync('curl',false)
                this.db?.flush()
                this.setReaderReadMode(0);
              })
            Text('仿真').fontSize(14).textAlign(TextAlign.Center).layoutWeight(1).height(40).borderRadius(20)
              .margin({right:8}).fontColor(this.readerReadMode===0 && this.curl?Color.White:$r('app.color.ui_text_primary'))
              .backgroundColor(this.readerReadMode===0 && this.curl?this.accent():$r('app.color.ui_surface_button'))
              .onClick(()=>{
                this.curl=true
                this.db?.putSync('curl',true)
                this.db?.flush()
                this.setReaderReadMode(0)
              })
            Text('滚动')
              .fontSize(14)
              .fontColor(this.readerReadMode === 1 ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(40)
              .borderRadius(20)
              .backgroundColor(this.readerReadMode === 1 ? this.accent() : $r('app.color.ui_surface_button'))
              .onClick((): void => {
                this.setReaderReadMode(1);
              })
          }
          .width('100%')
          .margin({ top: 18 })

          Text(`字号  ${Math.round(this.readerTextSize)}`)
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .width('100%')
            .margin({ top: 22 })
          Slider({ value: this.readerTextSize, min: 14, max: 32, step: 1 })
            .selectedColor('#486555')
            .onChange((value: number) => {
              this.readerTextSize = value;
              if (this.readerReadMode === 0) {
                this.rebuildReaderPages();
              }
            })

          Text(`行距  ${this.readerLineHeight.toFixed(1)}`)
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .width('100%')
            .margin({ top: 12 })
          Slider({ value: this.readerLineHeight, min: 1.2, max: 2.2, step: 0.1 })
            .selectedColor('#486555')
            .onChange((value: number) => {
              this.readerLineHeight = value;
              if (this.readerReadMode === 0) {
                this.rebuildReaderPages();
              }
            })

          Text(`页边距  ${Math.round(this.readerPageMargin)}`)
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .width('100%')
            .margin({ top: 12 })
          Slider({ value: this.readerPageMargin, min: 12, max: 40, step: 2 })
            .selectedColor('#486555')
            .onChange((value: number) => {
              this.readerPageMargin = value;
              if (this.readerReadMode === 0) {
                this.rebuildReaderPages();
              }
            })

          Row() {
            ForEach(['默认', '纸张', '护眼', '夜间'], (label: string, index: number) => {
              Text(label)
                .fontSize(14)
                .fontColor(this.readerThemeMode === index ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(40)
                .borderRadius(20)
                .backgroundColor(this.readerThemeMode === index ? this.accent() : $r('app.color.ui_surface_button'))
                .margin({ right: index < 3 ? 8 : 0 })
                .onClick(() => {
                  animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
                    this.readerThemeMode = index;
                  });
                })
            })
          }
          .width('100%')
          .margin({ top: 20, bottom: 10 })
        }
        .width('100%')
        .padding({ left: 22, right: 22, top: 20, bottom: 24 })
        }
        .width('100%')
        .height(this.readerSettingsPanelHeight())
        .scrollBar(BarState.Off)
        .backgroundColor($r('app.color.ui_surface'))
        .borderRadius({ topLeft: 22, topRight: 22 })
        .position({ x: 0, y: this.readerSettingsPanelTop() })
        .shadow({ radius: 22, color: '#33000000', offsetY: -4 })
        .opacity(this.settingsProgress)
        .translate({ y: (1 - this.settingsProgress) * 360 })
      }

      if (this.noteEditorVisible) {
        Column() {
          Row() {
            Text(this.editingNoteId.length === 0 ? '写笔记' : '编辑笔记')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ui_text_primary'))
            Blank()
            Text('取消')
              .fontSize(15)
              .fontColor($r('app.color.ui_text_muted'))
              .onClick(() => this.closeNoteEditor())
          }
          .width('100%')
          Text(this.noteParagraphIndex >= 0 && this.noteParagraphIndex < this.paragraphs().length ?
            this.paragraphs()[this.noteParagraphIndex] : '')
            .fontSize(14)
            .fontColor($r('app.color.ui_text_secondary'))
            .maxLines(3)
            .width('100%')
            .margin({ top: 14, bottom: 12 })
          TextArea({ text: this.noteDraft, placeholder: '记录你的想法…' })
            .maxLength(2000)
            .fontSize(16)
            .height(120)
            .fontColor($r('app.color.ui_text_primary'))
            .placeholderColor($r('app.color.ui_text_muted'))
            .caretColor(this.accent())
            .backgroundColor($r('app.color.ui_surface_subtle'))
            .borderRadius(12)
            .onChange((value: string) => this.noteDraft = value)
          Row() {
            if (this.editingNoteId.length > 0) {
              Button('删除')
                .fontColor($r('app.color.ui_text_error'))
                .backgroundColor($r('app.color.ui_surface_error'))
                .onClick(() => this.deleteEditingNote())
            }
            Blank()
            Button('保存')
              .fontColor($r('app.color.ui_text_on_accent'))
              .backgroundColor(this.accent())
              .enabled(this.noteDraft.trim().length > 0)
              .onClick(() => this.saveNote())
          }
          .width('100%')
          .margin({ top: 16 })
        }
        .width('100%')
        .padding({ left: 22, right: 22, top: 20, bottom: 24 })
        .backgroundColor($r('app.color.ui_surface'))
        .borderRadius({ topLeft: 22, topRight: 22 })
        .position({ x: 0, y: '42%' })
        .shadow({ radius: 24, color: '#44000000', offsetY: -4 })
        .opacity(this.noteProgress)
        .translate({ y: (1 - this.noteProgress) * 420 })
      }
    }
    .width('100%')
    .height('100%')
    .opacity(this.readerProgress)
    .scale({ x: 0.985 + this.readerProgress * 0.015, y: 0.985 + this.readerProgress * 0.015 })
  }

  build() {
    Stack() {
      if (this.page === 'reader') {
        this.ReaderPage();
      } else {
        this.ShelfPage();
      }
      if (this.onboardingVisible) {
        OnboardingOverlay({
          step: this.onboardingStep,
          tint: this.accent(),
          onNext: (): void => this.advanceOnboarding(),
          onPrev: (): void => this.retreatOnboarding(),
          onSkip: (): void => this.skipOnboarding()
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}

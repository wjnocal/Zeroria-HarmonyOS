import { Fanqie } from '../data/Fanqie';
import { FanqieWeb } from '../data/FanqieWeb';
import { PlatformAccountsSheet } from '../components/PlatformAccounts';
import { BrowserPane } from './Browser';
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { OnlineDownloadManager } from '../data/OnlineDownloadManager';
import { OnlineBookService, OnlineDownloadCancelToken } from '../data/OnlineBookService';
import { OnlineSearchGrouper } from '../data/OnlineSearchGrouper';
import { OnlineBookGroup, OnlineBookResult, OnlineSourceInfo } from '../model/Models';

@Component
export struct OnlineSearch {
  @Link @Watch('consume') request:string
  @State private history:string[]=[]
  @State private web:boolean=false
  @State private webUrl:string=''
  @State private sourceSheet:boolean=false
  @State private downloads:boolean=false
  @State private pick:boolean=false
  @State private searched:boolean=false
  private db?:preferences.Preferences
  private consume():void{
    if(!this.request || !this.sources.length)return
    this.stopSearch()
    this.query=this.request
    this.request=''
    this.web=false
    this.submit()
  }
  private switchMode(web:boolean):void{
    this.getUIContext().animateTo({duration:270,curve:Curve.Friction},()=>{this.web=web})
  }
  private clear():void{
    this.stopSearch()
    this.searched=false
    this.groups=[]
    this.query=''
    this.selectedGroupIndex=-1
  }
  @StorageLink('readerTint') private tint:number=0
  private accent():ResourceColor{
    const colors:ResourceColor[]=[$r('sys.color.brand'),'#64748B','#2972C6','#7952BA','#C04F75','#B85C37']
    return colors[this.tint]
  }
  @State private mode: string = 'keyword';
  @State private format: string = 'txt';
  @State private query: string = '';
  @State private sources: Array<OnlineSourceInfo> = new Array<OnlineSourceInfo>();
  @State private selectedSourceIds: Array<string> = new Array<string>();
  @State private groups: Array<OnlineBookGroup> = new Array<OnlineBookGroup>();
  @State private busy: boolean = false;
  @State private statusText: string = '选择书源后搜索，多个书源的同名结果会自动合并';
  @State private selectedGroupIndex: number = -1;
  @State private viewportHeight: number = 720;
  @StorageLink('onlineDownloadStatus') private downloadStatus: string = 'idle';
  @StorageLink('onlineDownloadMessage') private downloadMessage: string = '';
  @StorageLink('onlineDownloadCompleted') private downloadCompleted: number = 0;
  @StorageLink('onlineDownloadTotal') private downloadTotal: number = 0;
  @StorageLink('onlineDownloadTitle') private downloadTitle: string = '';
  @StorageLink('onlineDownloadUpdatedAt') private downloadUpdatedAt: number = 0;
  @StorageLink('onlineDownloadBookId') private readableBookId: string = '';
  private service: OnlineBookService | undefined = undefined;
  private searchToken: OnlineDownloadCancelToken | undefined = undefined;
  private searchTicket: number = 0;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.service = new OnlineBookService(context);
    this.db=preferences.getPreferencesSync(context,{name:'discovery'})
    this.history=this.db.getSync('history',[]) as string[]
    this.loadSources().then(()=>this.consume())
  }

  aboutToDisappear(): void {
    this.stopSearch();
    this.previewToken?.cancel()
  }

  private stopSearch(): void {
    if (!this.busy) return;
    this.searchTicket++;
    this.searchToken?.cancel();
    this.searchToken = undefined;
    this.busy = false;
    this.statusText = this.groups.length > 0 ? `已停止搜索，保留 ${this.groups.length} 本书的结果` : '已停止搜索，可重新搜索';
  }

  @StorageLink('fanqieRevision') @Watch('refreshFanqie') private fanqieRevision:number=0
  @StorageLink('fanqieWebEnabled') private fanqieWebEnabled:boolean=false
  private async refreshFanqie():Promise<void>{
    if (!this.service) return
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.fanqieWebEnabled = FanqieWeb.enabled(context);
    this.stopSearch()
    this.sources = await this.service.getSources()
    const fanqieInfo = this.sources.find((s: OnlineSourceInfo): boolean => s.id === 'fanqie');
    this.toggleSource('fanqie', fanqieInfo?.searchable ?? true)
    this.db?.putSync('selection',this.selectedSourceIds)
    this.db?.flush()
    if (this.pick && this.candidate.sourceId === 'fanqie' && this.candidate.url.length > 0) {
      this.preview(this.candidate)
    }
  }

  private async loadSources(): Promise<void> {
    try {
      this.sources = await this.service!.getSources();
      this.selectedSourceIds = this.sources.filter((source: OnlineSourceInfo): boolean => source.enabled && source.searchable)
        .map((source: OnlineSourceInfo): string => source.id);
      if(this.db?.hasSync('selection')){
        const ids=this.db.getSync('selection',[]) as string[]
        this.selectedSourceIds=this.selectedSourceIds.filter((id:string)=>ids.includes(id))
      }
    } catch (error) {
      this.statusText = `读取书源失败：${String(error)}`;
    }
  }

  private toggleSource(id: string, selected: boolean): void {
    const values = this.selectedSourceIds.slice();
    const index = values.indexOf(id);
    if (selected && index < 0) {
      values.push(id);
    } else if (!selected && index >= 0) {
      values.splice(index, 1);
    }
    this.selectedSourceIds = values;
  }

  private async submit(): Promise<void> {
    if (this.busy) return;
    const value = this.query.trim();
    if (value.length === 0) {
      promptAction.showToast({ message: this.mode === 'keyword' ? '请输入书名或作者' : '请输入书籍详情页网址' });
      return;
    }
    this.mode=(/^https?:\/\//i.test(value) || /^[0-9]{10,22}$/.test(value))?'url':'keyword'
    if (this.mode==='keyword' && this.selectedSourceIds.length === 0) {
      promptAction.showToast({ message: '请至少选择一个书源' });
      return;
    }
    if (this.mode === 'url') {
      try {
        const result = await this.service!.resultForUrl(value, this.sources.filter((s:OnlineSourceInfo)=>s.enabled).map((s:OnlineSourceInfo)=>s.id));
        this.preview(result);
      } catch (error) {
        promptAction.showToast({message:String(error)});
      }
      return;
    }
    this.history=[value].concat(this.history.filter((v:string)=>v!==value)).slice(0,12)
    this.db?.putSync('history',this.history)
    this.db?.flush()
    this.searched=true
    this.busy = true;
    const ticket = ++this.searchTicket;
    const token = new OnlineDownloadCancelToken('搜索已取消');
    this.searchToken = token;
    this.groups = new Array<OnlineBookGroup>();
    this.statusText = '准备搜索…';
    try {
      const results = await this.service!.searchSelected(value, this.selectedSourceIds,
        (message: string): void => {
          if (ticket === this.searchTicket) this.statusText = message;
        }, token, (results: Array<OnlineBookResult>): void => {
          if (ticket !== this.searchTicket) return;
          this.updateSearchResults(results, value);
        });
      if (ticket !== this.searchTicket) return;
      this.updateSearchResults(results, value);
    } catch (error) {
      if (ticket === this.searchTicket) this.statusText = String(error);
    } finally {
      if (ticket === this.searchTicket) {
        this.busy = false;
        this.searchToken = undefined;
      }
    }
  }

  private updateSearchResults(results: Array<OnlineBookResult>, keyword: string): void {
    const selected = this.groups[this.selectedGroupIndex];
    this.groups = OnlineSearchGrouper.group(results, keyword);
    this.selectedGroupIndex = selected === undefined ? -1 :
      this.groups.findIndex((group: OnlineBookGroup): boolean =>
        group.title === selected.title && group.author === selected.author);
  }

  @State private previewing:boolean=false
  @State private headings:string[]=[]
  @State private candidate:OnlineBookResult=new OnlineBookResult()
  @State private previewMessage:string=''
  @State private previewLocked:number=0
  @State private showAccounts:boolean=false
  private previewToken?:OnlineDownloadCancelToken
  private openFanqieLogin(): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/Browser',
      params: { initialUrl: FanqieWeb.HOME, fanqieLogin: true }
    });
  }
  @Builder
  private accountsSheet() {
    Column({ space: 8 }) {
      Text(this.fanqieWebEnabled ? '账号管理' : '登录账号')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ui_text_primary'))
        .width('100%')
      PlatformAccountsSheet({
        tint: this.accent(),
        onOpenFanqieLogin: (): void => this.openFanqieLogin(),
        onDisabled: (): void => {
          if (this.pick && this.candidate.sourceId === 'fanqie') {
            this.preview(this.candidate);
          }
        },
        onClose: (): void => { this.showAccounts = false; }
      })
    }.padding(22).width('100%')
  }
  private async preview(result:OnlineBookResult):Promise<void>{
    this.previewToken?.cancel()
    const token=new OnlineDownloadCancelToken()
    this.previewToken=token
    this.candidate=result
    this.headings=[]
    this.previewLocked=0
    this.previewMessage='正在读取目录…'
    this.previewing=true
    this.pick=true
    try{
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.fanqieWebEnabled = FanqieWeb.enabled(context);
      const detail=await this.service!.previewDetail(result,token)
      if(!token.cancelled){
        if(result.sourceId==='fanqie') this.candidate.bookName=result.bookName
        const names=detail.chapters.map((c)=>c.title)
        this.headings=names
        this.previewLocked=detail.locked
        const lockedHint = detail.locked > 0 ? `（另有 ${detail.locked} 章锁定）` : ''
        this.previewMessage=names.length?'共 '+names.length+' 章'+lockedHint+' · '+names[names.length-1]:'此书源暂时没有目录'
      }
    }catch(error){
      if(!token.cancelled){
        const message = error instanceof Error ? error.message : ''
        this.previewMessage = message.length > 0 ? message : '无法读取目录，请重试或切换书源'
      }
    }
  }
  @Builder
  private directory(){
    Column({space:14}){
      Text(this.candidate.bookName).fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      Text(this.candidate.sourceName+' · '+this.previewMessage).fontSize(14).fontColor($r('app.color.ui_text_secondary'))
      if(this.candidate.sourceId==='fanqie' && Fanqie.load().endpoint.length===0){
        Row({ space: 10 }) {
          Text(this.fanqieWebEnabled ? '已启用番茄 SVIP 网页登录' :
            (this.previewLocked > 0 ? `另有 ${this.previewLocked} 章需番茄权限` : '当前仅预览公开章节'))
            .fontSize(13)
            .fontColor($r('app.color.ui_text_secondary'))
            .layoutWeight(1)
          Button(this.fanqieWebEnabled ? '账号管理' : '登录番茄 SVIP')
            .height(32)
            .fontSize(13)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(this.accent())
            .borderRadius(8)
            .onClick((): void => { this.showAccounts = true; })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor($r('app.color.ui_surface_subtle'))
        .borderRadius(12)
        .bindSheet($$this.showAccounts, this.accountsSheet(), { height: '58%', showClose: true })
      }
      List(){
        ForEach(this.headings,(heading:string,index:number)=>{
          ListItem(){Text(heading).fontSize(15).fontColor($r('app.color.ui_text_primary')).padding(12).maxLines(2)}
        },(h:string,i:number)=>i+':'+h)
      }.layoutWeight(1).width('100%').scrollBar(BarState.On).scrollBarWidth(7)
      Row({space:8}){this.FormatSegment('TXT','txt');this.FormatSegment('EPUB','epub')}.width('100%')
      Button(this.headings.length?'下载或追加章节 · '+this.format.toUpperCase():'重新读取目录')
        .backgroundColor(this.accent()).width('100%').onClick(()=>{
          if(this.headings.length){this.pick=false;this.beginDownload(this.candidate)}
          else this.preview(this.candidate)
        })
    }.padding(22).width('100%').height('100%')
  }
  private beginDownload(result: OnlineBookResult): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const started = OnlineDownloadManager.shared().start(context, result, this.format);
    if (!started) {
      promptAction.showToast({ message: '已有一本书正在下载，请稍候' });
      return;
    }
    this.selectedGroupIndex = -1;
    promptAction.showToast({ message: '已开始后台下载，可返回书架继续使用应用' });
  }

  private selectAllSearchable(): void {
    this.selectedSourceIds = this.sources.filter((source: OnlineSourceInfo): boolean =>
      source.enabled && (this.mode === 'url' || source.searchable)).map((source: OnlineSourceInfo): string => source.id);
  }

  private openBrowser(initialUrl: string = ''): void {
    const value = initialUrl.length > 0 ? initialUrl : this.query.trim();
    this.sourceSheet=false
    this.webUrl=value
    this.switchMode(true)
  }

  private readDownloadingBook(): void {
    if (this.readableBookId.length === 0) return;
    AppStorage.setOrCreate<string>('openLocalBookId', this.readableBookId);
    this.downloads=false
  }

  @Builder
  private FormatSegment(label: string, value: string) {
    Button(label)
      .height(38)
      .layoutWeight(1)
      .fontSize(14)
      .fontWeight(this.format === value ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.format === value ? $r('app.color.ui_text_on_accent') : $r('app.color.ui_text_primary'))
      .backgroundColor(this.format === value ? this.accent() : $r('app.color.ui_surface_button'))
      .borderRadius(10)
      .scale({ x: this.format === value ? 1 : 0.98, y: this.format === value ? 1 : 0.98 })
      .animation({ duration: 160, curve: Curve.EaseOut })
      .onClick((): void => {
        if (this.format !== value) {
          this.format = value;
        }
      })
  }

  @Builder
  private DownloadCard() {
    if (this.downloadStatus === 'running' || this.downloadStatus === 'completed' ||
      this.downloadStatus === 'failed' || this.downloadStatus === 'cancelled') {
      Column({ space: 8 }) {
        Row() {
          Text(this.downloadStatus === 'running' ? '后台下载中' :
            this.downloadStatus === 'completed' ? '下载完成' :
              this.downloadStatus === 'cancelled' ? '下载已取消' : '下载失败')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.downloadStatus === 'failed' ? $r('app.color.ui_text_error') : this.accent())
          Blank()
          if (this.downloadStatus === 'running') {
            Button('取消')
              .height(30)
              .fontSize(13)
              .backgroundColor($r('app.color.ui_surface_button'))
              .fontColor($r('app.color.ui_text_primary'))
              .onClick((): void => OnlineDownloadManager.shared().cancel())
          }
        }
        .width('100%')
        Text(this.downloadMessage)
          .fontSize(13)
          .fontColor($r('app.color.ui_text_secondary'))
          .width('100%')
          .maxLines(2)
        if (this.downloadStatus === 'running' && this.downloadTotal > 0) {
          Progress({ value: this.downloadCompleted, total: this.downloadTotal, type: ProgressType.Linear })
            .width('100%')
            .color('#4E735F')
        }
        if (this.readableBookId.length > 0) {
          Button(this.downloadStatus === 'running' ? '立即阅读（后续章节继续下载）' : '阅读已下载章节')
            .width('100%')
            .height(42)
            .fontSize(14)
            .backgroundColor(this.accent())
            .fontColor($r('app.color.ui_text_on_accent'))
            .onClick((): void => this.readDownloadingBook())
        }
      }
      .width('100%')
      .padding(14)
      .backgroundColor($r('app.color.ui_surface_success'))
      .borderRadius(14)
      .margin({ top: 12 })
    }
  }

  @Builder
  private ResultCard(group: OnlineBookGroup) {
    Column({ space: 7 }) {
      Row() {
        Text(group.title)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ui_text_primary'))
          .layoutWeight(1)
          .maxLines(1)
        Text(`${group.versions.length} 个书源`)
          .fontSize(12)
          .fontColor(this.accent())
          .backgroundColor($r('app.color.ui_surface_success'))
          .borderRadius(9)
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
      }
      .width('100%')
      if (group.author.length > 0) {
        Text(group.author)
          .fontSize(13)
          .fontColor($r('app.color.ui_text_secondary'))
          .width('100%')
      }
      Text(group.versions.map((item: OnlineBookResult): string => item.sourceName).join(' · '))
        .fontSize(12)
        .fontColor($r('app.color.ui_text_muted'))
        .width('100%')
        .maxLines(1)
    }
    .width('100%')
    .padding({top:15,bottom:15,left:12,right:12})
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({y:10})))
    .backgroundColor($r('app.color.ui_surface'))
    .borderRadius(14)
    .onClick((): void => {
      this.pick=true
      this.selectedGroupIndex = this.groups.findIndex((item: OnlineBookGroup): boolean =>
        item.title === group.title && item.author === group.author);
    })
  }

  @Builder
  private sourcesPanel(){
    Scroll(){
      Column({space:12}){
            Row() {
              Text('使用书源')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ui_text_primary'))
              Blank()
              Button('全选')
                .height(32)
                .fontSize(13)
                .backgroundColor($r('app.color.ui_surface_button'))
                .fontColor(this.accent())
                .onClick((): void => this.selectAllSearchable())
              Button('清空')
                .height(32)
                .fontSize(13)
                .backgroundColor($r('app.color.ui_surface_button'))
                .fontColor(this.accent())
                .margin({ left: 6 })
                .onClick((): void => { this.selectedSourceIds = new Array<string>(); })
            }
            .width('100%')

            Column() {
              ForEach(this.sources, (source: OnlineSourceInfo) => {
                Row({ space: 8 }) {
                  Checkbox({ name: source.id, group: 'onlineSources' })
                    .select(this.selectedSourceIds.indexOf(source.id) >= 0)
                    .enabled(source.enabled && source.searchable)
                    .selectedColor(this.accent())
                    .onChange((selected: boolean): void => this.toggleSource(source.id, selected))
                  Column({ space: 2 }) {
                    Text(`${source.name}${source.needProxy ? ' · 需代理' : ''}${!source.searchable ? ' · 仅网址' : ''}`)
                      .fontSize(14)
                      .fontColor(source.enabled ? $r('app.color.ui_text_primary') : $r('app.color.ui_text_muted'))
                    Text(`并发 ${source.concurrency}${source.comment.length > 0 ? ` · ${source.comment}` : ''}`)
                      .fontSize(11)
                      .fontColor($r('app.color.ui_text_muted'))
                      .maxLines(1)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  Button('打开')
                    .height(30)
                    .fontSize(12)
                    .fontColor(this.accent())
                    .backgroundColor($r('app.color.ui_surface_button'))
                    .enabled(source.enabled)
                    .onClick((): void => this.openBrowser(source.baseUrl))
                }
                .width('100%')
                .padding({ top: 8, bottom: 8 })
              }, (source: OnlineSourceInfo): string => source.id)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 4, bottom: 4 })
            .backgroundColor($r('app.color.ui_surface'))
            .borderRadius(14)


      }.padding(20)
    }.height('100%')
  }

  @Builder
  private versions(){
    if(this.previewing){this.directory()}
    else if(this.selectedGroupIndex>=0 && this.selectedGroupIndex<this.groups.length){
      Column({space:14}){
        Text(this.groups[this.selectedGroupIndex].title).fontSize(21).fontWeight(FontWeight.Bold).maxLines(2)
          .fontColor($r('app.color.ui_text_primary'))
        Text('选择书源，预览目录').fontColor($r('app.color.ui_text_secondary')).fontSize(14)
        List({space:8}){
          ForEach(this.groups[this.selectedGroupIndex].versions,(r:OnlineBookResult)=>{
            ListItem(){
              Row(){
                Column({space:5}){
                  Text(r.sourceName).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_primary'))
                  Text([r.author,r.latestChapter].filter((t:string)=>!!t).join(' · ')).fontSize(13).maxLines(1)
                    .fontColor($r('app.color.ui_text_secondary'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Text('›').fontColor(this.accent()).fontSize(23)
              }.padding(15).borderRadius(16).backgroundColor($r('app.color.ui_surface_button')).width('100%')
                .onClick(()=>{this.preview(r)})
            }
          },(r:OnlineBookResult)=>r.sourceId+r.url)
        }.layoutWeight(1)
      }.width('100%').height('100%').padding(22)
    }
  }

  @Builder
  private tasks(){
    Column({space:22}){
      Text('下载管理').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      if(this.downloadStatus==='idle'){
        Text('暂无下载任务').fontColor($r('app.color.ui_text_secondary'))
      }else{this.DownloadCard()}
    }.width('100%').padding(22)
  }

  @Builder
  private start(){
    Column({space:14}){
      if(this.history.length){
        Row(){
          Text('最近搜索').fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
          Blank()
          Text('清空').fontColor(this.accent()).fontSize(13).onClick(()=>{
            this.history=[]
            this.db?.deleteSync('history')
            this.db?.flush()
          })
        }.width('100%')
        Scroll(){
          Row({space:8}){
            ForEach(this.history,(term:string)=>{
              Button(term).height(34).fontSize(14).fontColor(this.accent()).backgroundColor($r('app.color.ui_surface_button'))
                .onClick(()=>{this.query=term;this.submit()})
            },(term:string)=>term)
          }
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start)
      }
      Text('从书源开始').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        .width('100%').margin({top:8})
      ForEach(this.sources.filter((s:OnlineSourceInfo)=>this.selectedSourceIds.includes(s.id)).slice(0,4),(s:OnlineSourceInfo)=>{
        Row({space:14}){
          Text(s.name.slice(0,1)).fontWeight(FontWeight.Bold).fontSize(20).fontColor(this.accent()).width(42)
            .height(46).textAlign(TextAlign.Center).backgroundColor($r('app.color.ui_surface_button')).borderRadius(9)
          Column({space:5}){
            Text(s.name).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
            Text(s.baseUrl.split('/')[2]??s.baseUrl).fontSize(13).fontColor($r('app.color.ui_text_secondary'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text('↗').fontColor($r('app.color.ui_text_muted')).fontSize(17)
        }.width('100%').padding({top:3,bottom:3}).onClick(()=>this.openBrowser(s.baseUrl))
      },(s:OnlineSourceInfo)=>s.id)
      Text('直接粘贴详情页网址也能读取目录。请仅下载你有权使用的内容。')
        .width('100%').fontSize(13).lineHeight(20).fontColor($r('app.color.ui_text_secondary'))
    }.width('100%')
  }

  @Builder
  private searchBody(){
    Column({space:12}){
      Row({space:8}){
        SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(19).fontColor([$r('app.color.ui_text_secondary')])
        TextInput({text:this.query,placeholder:'书名、作者或详情页网址'}).fontSize(16).layoutWeight(1)
          .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
          .caretColor(this.accent()).backgroundColor(Color.Transparent).padding(0).enterKeyType(EnterKeyType.Search)
          .onChange((s:string)=>{if(!s)this.clear();else this.query=s})
          .onSubmit(()=>{this.stopSearch();this.submit()})
        if(this.query.length){
          Text('×').width(26).fontSize(22).textAlign(TextAlign.Center).fontColor($r('app.color.ui_text_secondary')).onClick(()=>this.clear())
        }
        Button('→',{type:ButtonType.Circle}).width(36).height(36).fontSize(22).fontColor(Color.White)
          .accessibilityText('搜索').backgroundColor(this.accent()).enabled(this.query.trim().length>0)
          .onClick(()=>{this.stopSearch();this.submit()})
      }.height(52).padding({left:16,right:8}).width('100%').backgroundColor($r('app.color.ui_surface')).borderRadius(26)
      Row(){
        Text('书源  '+this.selectedSourceIds.length).fontColor(this.accent()).fontSize(15).onClick(()=>this.sourceSheet=true)
      .bindSheet($$this.sourceSheet,this.sourcesPanel(),{height:'80%',showClose:true,onDisappear:()=>{
        this.db?.putSync('selection',this.selectedSourceIds)
        this.db?.flush()
      }})

        Blank()
        if(this.busy){
          Text('停止').fontColor($r('app.color.ui_text_error')).onClick(()=>this.stopSearch())
          Blank()
        }
        Text(this.downloadStatus==='running'?'下载中 '+this.downloadCompleted+'/'+this.downloadTotal:'下载管理')
          .fontColor(this.accent()).fontSize(15).onClick(()=>this.downloads=true)
      .bindSheet($$this.downloads,this.tasks(),{height:'52%',showClose:true})
      }.width('100%').padding({left:6,right:6}).height(32)
      if(this.searched){
        Row({space:8}){
          if(this.busy){LoadingProgress().width(18).height(18).color(this.accent())}
          Text(this.statusText).layoutWeight(1).fontSize(12).maxLines(1).fontColor($r('app.color.ui_text_secondary'))
          Text(this.groups.length+' 本').fontSize(13).fontColor(this.accent())
        }.width('100%')
      }
      Scroll(){
        Column({space:10}){
          if(!this.searched){this.start()}
          else if(!this.busy && !this.groups.length){
            Text('没有匹配的书籍').fontColor($r('app.color.ui_text_secondary')).padding(32)
          }else{
            ForEach(this.groups,(g:OnlineBookGroup)=>{this.ResultCard(g)},(g:OnlineBookGroup)=>g.title+g.author+g.versions.length)
          }
        }.width('100%').padding({top:8,bottom:116})
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%').padding({left:20,right:20})
  }

  build(){
    Column({space:12}){
      Text('发现').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).margin({top:10})
      Stack({alignContent:Alignment.Start}){
        Row().width('50%').height(34).borderRadius(17).backgroundColor($r('app.color.ui_surface'))
          .translate({x:this.web?'100%':'0%'})
        Row(){
          ForEach(['在线搜书','网页浏览'],(title:string,i:number)=>{
            Text(title).fontSize(15).fontWeight(this.web===(i===1)?FontWeight.Bold:FontWeight.Normal)
              .fontColor($r('app.color.ui_text_primary')).textAlign(TextAlign.Center).height(36).layoutWeight(1)
              .onClick(()=>this.switchMode(i===1))
          })
        }.width('100%')
      }.padding(3).backgroundColor($r('app.color.ui_surface_button')).borderRadius(21).margin({left:20,right:20})
      Stack(){
        Column(){this.searchBody()}.hitTestBehavior(this.web?HitTestMode.None:HitTestMode.Default).accessibilityLevel(this.web?'no-hide-descendants':'auto')
          .translate({x:this.web?-24:0}).opacity(this.web?0:1)
        if(this.web){
          BrowserPane({embedded:true,initial:this.webUrl,onExit:()=>this.switchMode(false)})
            .padding({bottom:96}).transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({x:30})))
        }
      }.layoutWeight(1).width('100%')
    }.width('100%').height('100%').safeAreaPadding({top:8}).backgroundColor($r('app.color.ui_background'))
      .bindSheet($$this.pick,this.versions(),{height:'80%',showClose:true,onDisappear:()=>{
        this.previewToken?.cancel()
        this.previewing=false
      }})
  }
}

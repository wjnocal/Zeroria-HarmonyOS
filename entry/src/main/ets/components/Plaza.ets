import { webview } from '@kit.ArkWeb'
import { BookRecord } from '../model/Models'
import { util } from '@kit.ArkTS'
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { RankBook, FQ_SITE, FqPage, FqCategory, fetchChart, rankPath } from '../data/FanqieCharts'

class Board {
  name: string = ''
  slug: string = ''
  group: string = ''
}
class Catalog {
  male: Board[] = []
  female: Board[] = []
}
class Option {
  name: string = ''
  value: string = ''
}
class Ranking {
  books: RankBook[] = []
  categories: Option[] = []
  periods: Option[] = []
  nextPath: string = ''
  time: number = 0
}

export function coverKey(title: string, author: string): string {
  return 'cover.' + title.trim().slice(0,48) + ':' + author.trim().slice(0,30)
}

@Component
export struct Jacket {
  @Prop remote: string = ''
  @Prop bid: string = ''
  @Prop title: string = ''
  @State private retry: number = 0
  build() {
    Stack() {
      Text(this.title.slice(0,1)).fontWeight(FontWeight.Bold).fontSize(21).fontColor($r('app.color.ui_text_accent'))
      if (this.remote && this.retry < 3) {
        Image(this.remote).width('100%').height('100%').objectFit(ImageFit.Cover)
          .onError(()=>{ if (this.retry < 3) setTimeout(()=>this.retry++,600*(1+this.retry)) })
          .id('fq-'+this.bid+'-'+this.retry)
      }else if (this.bid.startsWith('file://')){
        Image(this.bid).width('100%').height('100%').objectFit(ImageFit.Cover)
      }else if (/^\d{1,16}$/.test(this.bid) && this.retry < 3) {
        Image('https://bookcover.yuewen.com/qdbimg/349573/' + this.bid + '/' + (this.retry === 1 ? '300' : '180'))
          .width('100%').height('100%').objectFit(ImageFit.Cover)
          .onError(() => { if (this.retry < 3) setTimeout(() => this.retry++, 600 * (this.retry + 1)) })
      }
    }.backgroundColor($r('app.color.ui_surface_button')).borderRadius(6).clip(true).width('100%').height('100%')
  }
}

@Component
export struct Plaza {
  onSearch: (title:string)=>void = ()=>{}
  @Link @Watch('levelChanged') level: number
  @Prop accent: ResourceColor = $r('sys.color.brand')
  @State private female: boolean = false
  @State private fanqie: boolean = false
  @State private catalog: Catalog = new Catalog()
  @State private board: Board = new Board()
  @State private page: Ranking = new Ranking()
  @State private picks: RankBook[] = []
  @State private featured: RankBook = new RankBook()
  @State private showing: boolean = false
  @State private message: string = ''
  @State private busy: boolean = false
  @State private category: string = ''
  @State private period: string = ''
  @State private render: boolean = false
  private controller: webview.WebviewController = new webview.WebviewController()
  private scroller: Scroller = new Scroller()
  private db?: preferences.Preferences
  private serial: number = 0
  private attached: boolean = false
  private script: string = ''
  private mobile: string = ''
  private started: boolean = false
  private beginFirstLoad(): void {
    if (this.started || !this.attached) return
    this.started = true
    if (this.level===0) this.load()
  }

  private levelChanged():void {
    this.serial++
    this.busy=false
    if (this.attached) this.scroller.scrollEdge(Edge.Top)
    if (this.level===2) {
      this.page = this.board.slug==='yuepiao' ? this.homeMonthly : new Ranking()
      this.message = ''
      this.busy = true
      this.renderBoard = true
      if (this.boardReady) this.load()
    } else if (this.level===0 && this.started) {
      this.load()
    }
  }
  private read(file: string): string {
    const raw = this.getUIContext().getHostContext()!.resourceManager.getRawFileContentSync(file)
    return util.TextDecoder.create('utf-8').decodeWithStream(raw)
  }
  aboutToAppear(): void {
    this.db = preferences.getPreferencesSync(this.getUIContext().getHostContext() as common.UIAbilityContext, {name:'plaza'})
    this.catalog = JSON.parse(this.read('QidianBoards.json')) as Catalog
    this.script = this.read('QidianBoardScript.js')
    this.mobile = this.read('QidianCharts.js')
    this.female = this.db.getSync('female',false) as boolean
    this.fanqie = this.db.getSync('fanqie',false) as boolean
  }
  aboutToDisappear(): void { this.serial++; this.attached=false; this.started = false; this.renderBoard=false; this.boardReady=false }
  private host(): string { return this.female ? 'qdmm.com' : 'qidian.com' }
  private path(): string {
    let p = '/rank/' + this.board.slug + '/'
    if (this.category) p += (this.female ? 'chanId' : 'chn') + this.category + '/'
    if (this.period) p += this.board.slug === 'yuepiao' ?
      'year' + this.period.slice(0,4) + '-month' + this.period.slice(4) + '/' :
      (this.female ? 'dateType' : 'datetype') + this.period + '/'
    return p
  }
  private original(): string {
    return this.level === 0 ? 'https://m.' + this.host() + '/rank/yuepiao/' :
      'https://www.' + this.host() + (this.level === 1 ? '/rank/' : this.path())
  }
  private open(url: string): void {
    this.getUIContext().getRouter().pushUrl({url:'pages/Browser',params:{initialUrl:url}})
  }
  private channel(f: boolean): void {
    if (f === this.female) return
    this.female = f
    this.db?.putSync('female',f)
    this.db?.flush()
    this.homeMonthly = new Ranking()
    this.picks = []
    this.page = new Ranking()
    if (this.level === 0) this.load()
  }
  private switchSite(fq: boolean): void {
    if (this.fanqie === fq) return
    this.serial++
    this.busy = false
    this.fanqie = fq
    this.db?.putSync('fanqie',fq)
    this.db?.flush()
    this.scroller.scrollEdge(Edge.Top)
    if (!fq && this.started) this.load()
  }
  private choose(b: Board): void {
    this.board = b
    this.period = ''
    this.category = ''
    this.level = 2
  }
  private months(): Option[] {
    const items: Option[] = []
    const now = new Date(Date.now()+28800000)
    for (let i=1;i<12;i++) {
      const d = new Date(Date.UTC(now.getUTCFullYear(),now.getUTCMonth()-i,1))
      const m = ('0'+(d.getUTCMonth()+1)).slice(-2)
      items.push({name:d.getUTCFullYear()+'年'+m+'月',value:String(d.getUTCFullYear())+m})
    }
    return items
  }
  private async fetch(url:string, token:number, desktop:boolean, more:boolean = false):Promise<Ranking> {
    const web = desktop ? this.boardWeb : this.controller
    const empty = new Ranking()
    const monthly = !desktop && url.endsWith('/rank/yuepiao/')
    const key = 'rank.v2.' + url
    const script = desktop ? this.script : this.mobile
    // Match the document at extraction time, not the pending navigation URL.
    const guarded = '(location.origin+location.pathname.replace(/\\/$/,"")===' + JSON.stringify(url.slice(0,-1)) +
      ' && document.readyState!=="loading") ? ('+script.trim()+') : ""'
    const cached = this.db?.getSync(key,'') as string
    let old = empty
    if (cached) {
      try { old = JSON.parse(cached) as Ranking } catch (_) {}
    }
    if (desktop && !more && !this.refreshing && Date.now()-old.time < 900000) return old
    try {
      if (!more || desktop || web.getUrl().split('?')[0]!==url) {
        web.loadUrl(url)
      } else {
        await web.runJavaScript('window.scrollTo(0,document.body.scrollHeight)')
      }
      for (let i=0;i<(desktop ? 45 : 27);i++) {
        await new Promise<void>((done)=>{ setTimeout(done,400) })
        if (this.serial !== token) return empty
        if (desktop && i===8 && !web.getTitle() && web.getProgress()===100) {
          web.loadUrl(url)
          continue
        }
        if (web.getUrl().split(/[?#]/)[0].replace(/\/$/,'') !== url.slice(0,-1)) continue
        let result = ''
        try {
          result = await web.runJavaScript(guarded)
        } catch (_) {
          // A navigation can invalidate the old JS context before the new one is ready.
          continue
        }
        if (token !== this.serial) return empty
        if (!result || result === 'null' || result === '""') continue
        const data = result.startsWith('"') ? JSON.parse(result) as string : result
        if (!data) continue
        const p = desktop ? JSON.parse(data) as Ranking : new Ranking()
        if (!desktop) p.books = JSON.parse(data) as RankBook[]
        if (!p.books.length || (more && !desktop && p.books.length <= this.page.books.length)) continue
        if (desktop && p.books.length<20 && web.getProgress()<100) continue
        const ids = new Set<string>()
        let ok = true
        const base = desktop && more ? this.page.books.length : 0
        for (let j=0;j<p.books.length;j++) {
          const b = p.books[j]
          if ((!desktop && monthly !== !!b.votes?.endsWith('月票')) || b.rank !== j+1+base || !b.title || !/^\d{1,16}$/.test(b.id) || ids.has(b.id)) { ok=false; break }
          ids.add(b.id)
        }
        if (!ok || token !== this.serial) continue
        p.time = Date.now()
        try {
          p.books.forEach((b:RankBook)=>{ if (b.author) this.db?.putSync(coverKey(b.title,b.author),b.id) })
          if (!more && JSON.stringify(p).length<18000) this.db?.putSync(key,JSON.stringify(p))
          this.db?.flush()
        } catch (_) {
          // Preference size limits must not discard a successfully parsed page.
        }
        return p
      }
    } catch (_) {}
    if (!more && old.books.length && token === this.serial) this.message = '暂时无法刷新，显示上次结果'
    return more ? empty : old
  }
  private boardWeb: webview.WebviewController = new webview.WebviewController()
  private boardReady: boolean = false
  @State private renderBoard: boolean = false
  private homeMonthly: Ranking = new Ranking()

  private attachBoard(): void {
    // Request the desktop layout only in this Web, independently of the mobile homepage.
    const engine = this.boardWeb.getUserAgent().match(/Chrome\/[\d.]+/)
    this.boardWeb.setCustomUserAgent('Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) ' +
      (engine ? engine[0] : 'Chrome/132.0.0.0') + ' Safari/537.36')
    setTimeout(()=>this.beginBoard(),500)
  }
  private beginBoard(): void {
    if (this.boardReady || !this.renderBoard) return
    this.boardReady = true
    if (this.level===2) this.load()
  }
  private refreshing:boolean = false
  private async load(more:boolean=false,refresh:boolean=false):Promise<void> {
    if (this.fanqie || (!this.started && this.level===0)) return
    if (this.level===1 || (this.level===2 && !this.boardReady)) return
    const token = ++this.serial
    this.message = ''
    this.refreshing = refresh
    this.busy = true
    if (!more) {
      this.scroller.scrollEdge(Edge.Top)
      if (!refresh) {
        const freshPage = new Ranking()
        if (this.level===2 && (this.period || this.category)) {
          freshPage.categories = this.page.categories
          freshPage.periods = this.page.periods
        }
        const currentMonth = this.level===2 && this.board.slug==='yuepiao' && !this.period && !this.category
        this.page = currentMonth ? this.homeMonthly : freshPage
      }
    }
    const desktop = this.level === 2
    let url = this.original()
    if (desktop && more) {
      const next = this.page.nextPath
      const prefix = this.board.slug === 'yuepiao' && this.period ? this.path().slice(0,-1)+'-' : this.path()
      if (!next.startsWith(prefix) || !/^\/rank\/[a-zA-Z0-9/-]+$/.test(next) ||
        !next.endsWith('page'+(this.page.books.length/20+1)+'/')) {
        this.message='没有更多可读排名'; this.busy=false; return
      }
      url = 'https://www.' + this.host() + next
    }
    if (!desktop && !more) {
      const picksUrl = 'https://m.'+this.host()+(this.female?'/strongrec/':'/rank/newbook/')
      let fresh = await this.fetch(picksUrl,token,false)
      if (token!==this.serial) return
      if (!fresh.books.length && !this.picks.length) {
        fresh = await this.fetch(picksUrl,token,false)
        if (token!==this.serial) return
      }
      if (fresh.books.length) this.picks = fresh.books
    }
    const incoming = await this.fetch(url,token,desktop,more)
    if (token!==this.serial) return
    if (incoming.books.length > 0) {
      if (desktop && more) {
        const prior = this.page.books
        if (incoming.books.some((item:RankBook)=>prior.some((b:RankBook)=>b.id===item.id))) {
          this.message='排名已变化，请刷新'
          this.busy=false
          return
        }
        incoming.books = prior.concat(incoming.books)
      }
      if (!desktop) this.homeMonthly = incoming
      this.page = incoming
    } else if (!more && this.page.books.length) {
      this.message='暂时无法刷新，已保留当前排名'
    } else this.message=more?'暂无更多可读排名':'暂时没有读到榜单，请刷新或打开原榜'
    this.busy=false
  }

  @Builder
  private tile(b: RankBook, compact: boolean) {
    Column() {
      Row() {
        if (!compact) {
          Text(String(b.rank).padStart(2,'0')).width(36).fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor(b.rank<=3?'#CE6742':$r('app.color.ui_text_muted'))
        }
        Column(){ Jacket({bid:b.id,title:b.title}) }.width(compact?76:54).height(compact?106:76)
        if (!compact) {
          Column({space:5}) {
            Text(b.title).fontSize(17).fontWeight(FontWeight.Bold).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
              .fontColor($r('app.color.ui_text_primary'))
            Text(b.author+' · '+b.category).fontSize(13).fontColor($r('app.color.ui_text_secondary')).maxLines(1)
            Text(b.votes || b.words).fontSize(13).fontColor(this.accent).maxLines(1)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({left:14})
        }
      }.width('100%')
      if (compact) {
        Text(b.title).fontWeight(FontWeight.Medium).fontSize(13).maxLines(2).margin({top:7})
          .fontColor($r('app.color.ui_text_primary')).width('100%')
      }
    }.width(compact?86:'100%').padding({top:10,bottom:10})
      .onClick(()=>{this.featured=b;this.showing=true})
  }
  @Builder
  private details(){
    Column({space:16}){
      Column(){ Jacket({bid:this.featured.id,title:this.featured.title,remote:this.featured.cover || ''}) }.width(86).height(120)
      Text(this.featured.title).fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
      Text(this.featured.author+' · '+this.featured.category).fontColor($r('app.color.ui_text_secondary'))
      if (this.fanqie) {
        Button('查看目录与下载').width('100%').height(48).backgroundColor(this.accent).onClick(()=>{
          this.showing=false
          this.onSearch(FQ_SITE+'/page/'+this.featured.id)
        })
        Button('在线搜这本书').width('100%').height(44)
          .fontColor($r('app.color.ui_text_primary'))
          .backgroundColor($r('app.color.ui_surface_button')).onClick(()=>{
          this.showing=false
          this.onSearch(this.featured.title)
        })
      } else {
        Button('在线搜这本书').width('100%').height(48).backgroundColor(this.accent).onClick(()=>{
          this.showing=false
          this.onSearch(this.featured.title)
        })
      }
      Text(this.fanqie?'到番茄查看作品 ↗':'到起点查看作品 ↗').fontColor(this.accent).onClick(()=>{
        this.showing=false
        this.open(this.fanqie ? FQ_SITE+'/page/'+this.featured.id : 'https://m.'+this.host()+'/book/'+this.featured.id+'/')
      })
      Scroll(){ Text(this.featured.intro).lineHeight(26).fontColor($r('app.color.ui_text_secondary')) }.layoutWeight(1)
    }.width('100%').height('100%').padding(24)
  }
  @Builder
  private filter(options:Option[],isCategory:boolean,label:string){
    Scroll() {
      Row({space:14}){
        Text(label).fontColor((isCategory?this.category:this.period)===''?this.accent:$r('app.color.ui_text_secondary'))
          .onClick(()=>{ if(isCategory)this.category='';else this.period=''; this.load() })
        ForEach(options,(item:Option)=>{
          Text(item.name).fontColor((isCategory?this.category:this.period)===item.value?this.accent:$r('app.color.ui_text_secondary'))
            .onClick(()=>{ if(isCategory)this.category=item.value;else this.period=item.value; this.load() })
        },(item:Option)=>item.value)
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).height(42).width('100%').align(Alignment.Start)
  }
  build(){
    Stack(){
      if(this.render){
        Web({src:'about:blank',controller:this.controller})
          .width('100%').height('100%').opacity(0).hitTestBehavior(HitTestMode.None)
          .fileAccess(false).domStorageAccess(true)
          .onControllerAttached(()=>{this.attached=true
            setTimeout(()=>this.beginFirstLoad(),500)
          })
          .onPageEnd((event)=>{
            if (event?.url === 'about:blank') this.beginFirstLoad()
          })
      }
      if(this.renderBoard){
        Web({src:'about:blank',controller:this.boardWeb})
          .width(1200).height(900).opacity(0).hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no-hide-descendants').fileAccess(false).domStorageAccess(true)
          .onControllerAttached(()=>this.attachBoard())
          .onPageEnd((event)=>{if(event?.url==='about:blank') this.beginBoard()})
      }
      Column(){
        Row({space:10}){
          if(this.level>0){
            Button('‹').width(42).height(42).fontSize(25).backgroundColor($r('app.color.ui_surface_button')).fontColor(this.accent)
              .onClick(()=>this.level--)
          }
          Text(this.level===0?'广场':this.level===1?'全部榜单':this.board.name).fontSize(this.level===0?31:23)
            .fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
          if(this.level!==2){
            Row(){
              ForEach(['男频','女频'],(name:string,i:number)=>{
                Text(name).height(32).width(60).textAlign(TextAlign.Center).fontSize(14)
                  .fontColor($r('app.color.ui_text_primary')).borderRadius(17)
                  .backgroundColor(this.female===(i===1)?$r('app.color.ui_surface'):Color.Transparent)
                  .onClick(()=>this.channel(i===1))
              })
            }.padding(3).backgroundColor($r('app.color.ui_surface_button')).borderRadius(21)
          }else{ Text('刷新').fontColor(this.accent).onClick(()=>this.load(false,true)) }
        }.width('100%').height(68)
        if (this.level===0) {
          Row({space:8}) {
            ForEach(['起点中文网','番茄小说'],(site:string,index:number)=>{
              Text(site).fontSize(15).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
                .fontColor(this.fanqie===(index===1)?this.accent:$r('app.color.ui_text_secondary'))
                .backgroundColor(this.fanqie===(index===1)?$r('app.color.ui_surface') : Color.Transparent)
                .borderRadius(18).height(36).layoutWeight(1)
                .onClick(()=>this.switchSite(index===1))
            })
          }.width('100%').padding(4).backgroundColor($r('app.color.ui_surface_button')).borderRadius(22).margin({bottom:14})
        }
        Scroll(this.scroller){
          Column(){
            if (this.fanqie) {
              if (this.render) {
                FanqiePanel({female:this.female,accent:this.accent,
                  selectBook:(book:RankBook)=>{this.featured=book;this.showing=true},
                  openRank:(url:string)=>this.open(url)})
              }
            } else if (this.level===1) {
              ForEach(['热门作品','新书排行'],(group:string)=>{
                Text(group).width('100%').fontSize(20).fontWeight(FontWeight.Bold).margin({top:18,bottom:12}).fontColor($r('app.color.ui_text_primary'))
                Flex({wrap:FlexWrap.Wrap,justifyContent:FlexAlign.SpaceBetween}){
                  ForEach((this.female?this.catalog.female:this.catalog.male).filter((b:Board)=>b.group===group),(b:Board)=>{
                    Row(){
                      Text(b.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
                      Text('›').fontColor(this.accent).fontSize(19)
                    }.width('48.5%').height(56).padding(12).borderRadius(17).margin({bottom:10})
                      .backgroundColor($r('app.color.ui_surface')).onClick(()=>this.choose(b))
                  },(b:Board)=>this.host()+b.slug)
                }
              })
              Text('起点排行榜 ↗').fontColor(this.accent).padding(15).onClick(()=>this.open(this.original()))
            } else {
              if(this.level===0){
                Row(){
                  Text('人气新书').fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
                  Blank()
                  Text('刷新').fontColor(this.accent).onClick(()=>this.load(false,true))
                }.width('100%')
                Scroll(){
                  Row({space:12}){
                    ForEach(this.picks,(b:RankBook)=>{ this.tile(b,true) },(b:RankBook)=>b.id)
                  }.alignItems(VerticalAlign.Top)
                }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
                Row(){
                  Text('全部榜单').fontWeight(FontWeight.Bold).fontSize(17).fontColor(this.accent)
                  Blank()
                  Text('畅销 · 推荐 · 新书   ›').fontSize(13).fontColor(this.accent)
                }.width('100%').padding(16).backgroundColor($r('app.color.ui_surface_button')).borderRadius(17)
                  .margin({top:10,bottom:18}).onClick(()=>{this.level=1})
              }
              Row(){
                Text(this.level===0?'月票总榜':(this.female?'女频':'男频')).fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
                Blank()
                Text('起点原榜 ↗').fontColor(this.accent).fontSize(14).onClick(()=>this.open(this.original()))
              }.width('100%').margin({bottom:8})
              if(this.level===2 && this.page.categories.length>0){ this.filter(this.page.categories,true,'全部分类') }
              if(this.level===2 && this.board.slug==='yuepiao'){ this.filter(this.months(),false,'当月') }
              else if(this.level===2 && this.page.periods.length>1){this.filter(this.page.periods.slice(1),false,this.page.periods[0].name)}
              ForEach(this.page.books,(b:RankBook)=>{
                this.tile(b,false)
                Divider().opacity(0.2)
              },(b:RankBook)=>b.id+':'+b.rank+':'+b.votes+':'+b.words)
              if(this.message){ Text(this.message).padding(12).fontColor($r('app.color.ui_text_secondary')) }
              if(this.busy){ LoadingProgress().width(32).height(32).color(this.accent) }
              else if(this.page.books.length>0 && (this.level===0 || this.page.nextPath)){
                Button('继续查看排名  ↓').backgroundColor($r('app.color.ui_surface_button')).fontColor(this.accent)
                  .onClick(()=>this.load(true))
              }
            }
          }.width('100%').padding({bottom:125})
        }.layoutWeight(1).scrollBar(BarState.Off)
      }.width('100%').height('100%').padding({left:20,right:20}).safeAreaPadding({top:8})
        .bindSheet($$this.showing,this.details(),{height:'76%',showClose:true})
    }.width('100%').height('100%').onVisibleAreaChange([0.1],(_visible:boolean,ratio:number)=>{
      if(ratio>0.1 && !this.render){this.render=true}
    })
  }
}

@Component
struct FanqiePanel {
  @Prop @Watch('reload') female: boolean = false
  @Prop accent: ResourceColor = $r('sys.color.brand')
  selectBook: (book:RankBook)=>void = ()=>{}
  openRank: (url:string)=>void = ()=>{}
  @State private fresh: boolean = false
  @State private category: FqCategory = { id:'1140',name:'东方仙侠' }
  @State private options: FqCategory[] = []
  @State private choosing: boolean = false
  @State private picks: RankBook[] = []
  @State private rotation: number = 0
  @State private chart: FqPage = new FqPage()
  @State private message: string = ''
  @State private homeError: boolean = false
  @State private loading: boolean = false
  private db?: preferences.Preferences
  private homeTicket: number = 0
  private rankTicket: number = 0
  private cache: Map<string,FqPage> = new Map<string,FqPage>()

  aboutToAppear(): void {
    this.db = preferences.getPreferencesSync(this.getUIContext().getHostContext() as common.UIAbilityContext,{name:'plaza'})
    this.reload()
  }
  aboutToDisappear(): void { this.homeTicket++; this.rankTicket++ }

  private cachePrefix(): string { return this.female ? 'fq.female.' : 'fq.male.' }
  private path(): string { return rankPath(this.female,this.fresh,this.category.id) }
  private reload(): void {
    const id = this.db?.getSync(this.cachePrefix()+'id','') as string
    const label = this.db?.getSync(this.cachePrefix()+'name','') as string
    if (label && /^[0-9]{1,9}$/.test(id)) this.category = {id:id,name:label}
    else if (this.female) this.category = {id:'749',name:'青春甜宠'}
    else this.category = {id:'1140',name:'东方仙侠'}
    this.fresh = this.db?.getSync(this.cachePrefix()+'fresh',false) as boolean
    this.rotation = 0
    this.options = []
    this.home()
    this.rank()
  }
  private async home(force:boolean=false): Promise<void> {
    const token = ++this.homeTicket
    const key = this.cachePrefix()+'picks'
    const old = this.cache.get(key)
    this.picks = old?.books ?? []
    this.homeError = false
    if (old && !force && Date.now()-old.time<900000) return
    try {
      const page = await fetchChart(this.female,false,()=>this.homeTicket===token)
      if (token!==this.homeTicket) return
      this.picks = page.books
      if (!page.partial) this.cache.set(key,page)
    } catch (_) { if (token===this.homeTicket) this.homeError = true }
  }
  private async rank(force:boolean=false): Promise<void> {
    const token = ++this.rankTicket
    const path = this.path()
    const old = this.cache.get(path)
    this.chart = old ?? new FqPage()
    this.message = ''
    this.loading = false
    if (old) this.options = old.categories
    if (old && !force && Date.now()-old.time<900000) return
    this.loading = true
    try {
      const page = await fetchChart(this.female,this.fresh,()=>this.rankTicket===token,this.category)
      if (token!==this.rankTicket) return
      this.chart = page
      this.options = page.categories
      if (page.partial) this.message = '部分作品暂未加载'
      else this.cache.set(path,page)
    } catch (_) {
      if (token===this.rankTicket) this.message = old ? '刷新失败，保留上次结果' : '暂未获取榜单，请重试'
    } finally { if (token===this.rankTicket) this.loading = false }
  }

  private switched(): void {
    this.db?.putSync(this.cachePrefix()+'fresh',this.fresh)
    this.db?.putSync(this.cachePrefix()+'id',this.category.id)
    this.db?.putSync(this.cachePrefix()+'name',this.category.name)
    this.db?.flush()
    this.rank()
  }

  @Builder
  private directory() {
    Column({space:14}) {
      Text((this.female?'女频':'男频')+(this.fresh?'新书榜':'阅读榜')+' · 分类').fontSize(20)
        .fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary')).width('100%')
      Scroll(){
        Flex({wrap:FlexWrap.Wrap,justifyContent:FlexAlign.SpaceBetween}) {
          ForEach(this.options,(choice:FqCategory)=>{
            Text(choice.name).width('32%').height(44).margin({bottom:10}).borderRadius(15)
              .backgroundColor($r('app.color.ui_surface_button')).textAlign(TextAlign.Center).fontSize(14)
              .fontColor(choice.id===this.category.id?this.accent:$r('app.color.ui_text_primary'))
              .fontWeight(choice.id===this.category.id?FontWeight.Bold:FontWeight.Medium)
              .onClick(()=>{
                this.choosing=false
                if (choice.id===this.category.id) return
                this.category=choice
                this.switched()
              })
          },(choice:FqCategory)=>choice.id)
        }
      }.layoutWeight(1)
      Text('查看番茄原榜 ↗').fontColor(this.accent).onClick(()=>{this.choosing=false;this.openRank(FQ_SITE+this.path())})
    }.width('100%').height('100%').padding(22)
  }

  private shown(): RankBook[] {
    const books:RankBook[] = []
    for (let i=0; i<Math.min(3,this.picks.length); i++) books.push(this.picks[(this.rotation+i)%this.picks.length])
    return books
  }

  build() {
    Column(){
      Row(){
        Text(this.female?'女频精选':'男频精选').fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ui_text_primary'))
        Blank()
        if (this.homeError) {
          Text('重试').fontColor(this.accent).onClick(()=>this.home(true))
        } else if (this.picks.length>3) {
          Text('换一批').fontColor(this.accent).onClick(()=>{
            this.getUIContext().animateTo({duration:210},()=>{this.rotation=(this.rotation+3)%this.picks.length})
          })
        }
      }.width('100%').margin({bottom:12})
      if (!this.picks.length) {
        Text(this.homeError?'精选暂不可用':'正在读取精选作品…').fontSize(14).fontColor($r('app.color.ui_text_secondary')).height(100)
      }
      Row({space:16}){
        ForEach(this.shown(),(book:RankBook)=>{
          Column({space:5}){
            Column(){ Jacket({bid:book.id,title:book.title,remote:book.cover || ''}) }.width('100%').aspectRatio(0.72)
            Text(book.title).fontWeight(FontWeight.Medium).fontSize(14).maxLines(2).height(40)
              .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary')).width('100%')
            Text(book.author).fontSize(12).fontColor($r('app.color.ui_text_secondary')).maxLines(1).width('100%')
          }.layoutWeight(1).onClick(()=>this.selectBook(book))
        },(book:RankBook)=>'pick:'+book.id+book.cover)
      }.width('100%').alignItems(VerticalAlign.Top).margin({bottom:18})
      Row(){
        ForEach(['阅读榜','新书榜'],(label:string,i:number)=>{
          Text(label).height(38).width(74).fontSize(15).fontWeight(FontWeight.Medium).borderRadius(18)
            .textAlign(TextAlign.Center).fontColor(this.fresh===(i===1)?this.accent:$r('app.color.ui_text_secondary'))
            .backgroundColor(this.fresh===(i===1)?$r('app.color.ui_surface'):Color.Transparent)
            .onClick(()=>{if (this.fresh!==(i===1)){this.fresh=i===1;this.switched()}})
        })
        Blank()
        Text(this.category.name+'  ﹀').fontColor(this.accent).fontSize(14).padding(8)
          .onClick(()=>{if (this.options.length) this.choosing=true;else if (!this.loading) this.rank(true)})
      }.width('100%').backgroundColor($r('app.color.ui_surface_button')).padding(4).borderRadius(22)
        .bindSheet($$this.choosing,this.directory(),{height:'72%',showClose:true})
      Row({space:14}){
        Text(this.loading?'正在更新…':this.message || (this.chart.books.length?'按在读人数排名':'该分类暂无上榜作品'))
          .fontColor($r('app.color.ui_text_secondary')).fontSize(13).layoutWeight(1)
        if (!this.loading){Text('刷新').fontColor(this.accent).fontSize(14).onClick(()=>{this.home(true);this.rank(true)})}
        Text('原榜 ↗').fontColor(this.accent).fontSize(14).onClick(()=>this.openRank(FQ_SITE+this.path()))
      }.width('100%').height(46)
      ForEach(this.chart.books,(book:RankBook)=>{
        Row(){
          Text(String(book.rank).padStart(2,'0')).width(36).fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor(book.rank<=3?'#CE6742':$r('app.color.ui_text_muted'))
          Column(){ Jacket({bid:book.id,title:book.title,remote:book.cover || ''}) }.width(54).height(76)
          Column({space:5}){
            Text(book.title).fontSize(17).fontWeight(FontWeight.Bold).maxLines(2)
              .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor($r('app.color.ui_text_primary'))
            Text(book.author+' · '+book.category).fontSize(13).fontColor($r('app.color.ui_text_secondary')).maxLines(1)
            Text(book.votes || book.words).fontSize(13).fontColor(this.accent)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({left:14})
        }.padding({top:11,bottom:11}).width('100%').onClick(()=>this.selectBook(book))
        Divider().opacity(0.2)
      },(book:RankBook)=>this.path()+':'+this.chart.time+':'+book.id)
      if (this.loading) { LoadingProgress().width(32).height(32).color(this.accent) }
      else { Text('到番茄查看完整榜单 ↗').padding(16).fontColor(this.accent).onClick(()=>this.openRank(FQ_SITE+this.path())) }
    }.width('100%')
  }
}

@Component
export struct CoverResolver {
  @Prop @Watch('scan') books: BookRecord[] = []
  @Link revision: number
  @State private needed:boolean=false
  private controller:webview.WebviewController=new webview.WebviewController()
  private db?:preferences.Preferences
  private busy:boolean=false
  private ready:boolean=false
  private active:boolean=false
  private attempted:Set<string>=new Set<string>()
  aboutToAppear():void{
    this.active=true
    this.db=preferences.getPreferencesSync(this.getUIContext().getHostContext() as common.UIAbilityContext,{name:'plaza'})
    this.scan()
  }
  aboutToDisappear():void{ this.active=false }
  private async scan():Promise<void>{
    if(!this.active || this.busy)return
    const book=this.books.find((b:BookRecord)=>!b.coverPath && !!b.downloadKey && !!b.author && b.author!=='未知作者' &&
      !this.attempted.has(b.id) && !this.db?.getSync(coverKey(b.title,b.author),''))
    if(!book)return
    if(!this.ready){this.needed=true;return}
    this.busy=true
    this.attempted.add(book.id)
    try {
      const data=this.getUIContext().getHostContext()!.resourceManager.getRawFileContentSync('QidianCoverLookup.js')
      const script=util.TextDecoder.create('utf-8').decodeWithStream(data)
      this.controller.loadUrl('https://m.qidian.com/search?kw='+encodeURIComponent(book.title))
      for(let i=0;i<14;i++){
        await new Promise<void>((done)=>{setTimeout(done,600)})
        if(!this.active)return
        if(!this.controller.getUrl().startsWith('https://m.qidian.com/'))continue
        const r=await this.controller.runJavaScript(script)
        if(!r || r==='null')continue
        const rows=JSON.parse(r.startsWith('"')?JSON.parse(r) as string:r) as RankBook[]
        if(!rows.length)continue
        const hit=rows.find((item:RankBook)=>item.title.trim()===book.title.trim() &&
          item.author.split('·')[0].trim()===book.author.trim() && /^\d{1,16}$/.test(item.id))
        if(hit){
          this.db?.putSync(coverKey(book.title,book.author),hit.id)
          this.db?.flush()
          this.revision++
        }
        break
      }
    } catch(_){} finally {
      this.busy=false
      if(this.active)setTimeout(()=>this.scan(),900)
    }
  }
  build(){
    if(this.needed){
      Web({src:'about:blank',controller:this.controller}).width(360).height(600)
        .fileAccess(false).opacity(0).hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
        .onControllerAttached(()=>{this.ready=true;this.scan()})
    }
  }
}

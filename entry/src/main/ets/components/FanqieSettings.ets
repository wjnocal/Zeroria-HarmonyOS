import { common } from '@kit.AbilityKit'
import { Fanqie, FanqieConfig } from '../data/Fanqie'
import { OnlineBookService, OnlineDownloadCancelToken } from '../data/OnlineBookService'

@Component
export struct FanqieSettings {
  @Prop tint: ResourceColor = $r('sys.color.brand')
  @State private address: string = ''
  @State private secret: string = ''
  @State private search: boolean = false
  @State private message: string = ''
  @State private busy: boolean = false
  private testToken?: OnlineDownloadCancelToken

  aboutToAppear(): void {
    const config = Fanqie.load()
    this.address = config.endpoint
    this.secret = config.token
    this.search = config.search
  }

  aboutToDisappear(): void { this.testToken?.cancel() }
  private accent(): ResourceColor { return this.tint }

  private async apply(test: boolean): Promise<void> {
    const config = new FanqieConfig()
    config.endpoint = this.address.trim()
    config.token = this.secret.trim()
    config.search = this.search
    this.busy = true
    const token = new OnlineDownloadCancelToken()
    this.testToken = token
    try {
      Fanqie.validate(config)
      if (test) {
        this.message = '正在测试《西游记》第二回…'
        const service = new OnlineBookService(this.getUIContext().getHostContext() as common.UIAbilityContext)
        const status = await service.testFanqie(config, token)
        if (!token.cancelled) this.message = status + '。请点保存使配置生效。'
      } else {
        try { Fanqie.save(config) } catch (_) { throw new Error('本机安全存储写入失败，配置未保存') }
        AppStorage.setOrCreate<number>('fanqieRevision', Date.now())
        this.message = '已保存。请到「发现」粘贴番茄作品详情链接。'
      }
    } catch (error) {
      if (!token.cancelled) this.message = (error as Error).message || '连接失败，请检查接口格式'
    } finally {
      if (!token.cancelled) this.busy = false
    }
  }

  build() {
    Column({space:14}) {
      Text('在「发现」粘贴 fanqienovel.com/page/… 即可预览公开目录。下载需自行提供有权使用的兼容正文服务。')
        .fontSize(14).lineHeight(22).fontColor($r('app.color.ui_text_secondary'))
      TextInput({text:this.address, placeholder:'HTTPS 服务根地址'})
        .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
        .caretColor(this.accent()).backgroundColor($r('app.color.ui_surface_subtle')).enabled(!this.busy)
        .onChange((v:string)=>{this.address=v;this.secret='';this.message=''})
      TextInput({text:this.secret, placeholder:'Bearer 令牌（可选）'}).type(InputType.Password).enableAutoFill(false)
        .fontColor($r('app.color.ui_text_primary')).placeholderColor($r('app.color.ui_text_muted'))
        .caretColor(this.accent()).backgroundColor($r('app.color.ui_surface_subtle')).enabled(!this.busy)
        .onChange((v:string)=>{this.secret=v;this.message=''})
      Row(){
        Text('使用此服务搜书').fontSize(16).fontColor($r('app.color.ui_text_primary')).layoutWeight(1)
        Toggle({type:ToggleType.Switch,isOn:this.search}).selectedColor(this.tint).enabled(!this.busy)
          .onChange((v:boolean)=>{this.search=v;this.message=''})
      }.width('100%')
      Text('正文：/reading/reader/batch_full/v\n搜索：/api/search（开启后发送搜索词）\n令牌仅保存在本机，不参与 WebDAV 同步。')
        .fontSize(13).lineHeight(20).fontColor($r('app.color.ui_text_secondary')).width('100%')
      if(this.message){
        Text(this.message).fontSize(14).fontColor($r('app.color.ui_text_primary')).width('100%')
      }
      Row({space:12}){
        Button('测试连接').layoutWeight(1).fontColor(this.tint).backgroundColor($r('app.color.ui_surface_button'))
          .onClick(()=>this.apply(true))
        Button('保存').layoutWeight(1).backgroundColor(this.tint).onClick(()=>this.apply(false))
      }.width('100%').enabled(!this.busy)
      Text('清除本机配置').fontColor($r('app.color.ui_text_error')).padding(8).enabled(!this.busy)
        .onClick(()=>{
          try {
            Fanqie.clear()
            this.address='';this.secret='';this.search=false;this.message='已清除本机配置'
            AppStorage.setOrCreate<number>('fanqieRevision', Date.now())
          } catch (_) {this.message='清除失败，请重试'}
        })
    }.width('100%').padding({top:14,bottom:20})
  }
}

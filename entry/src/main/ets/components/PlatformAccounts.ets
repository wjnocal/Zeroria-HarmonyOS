import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { FanqieWeb } from '../data/FanqieWeb';

@Component
export struct PlatformAccountsSheet {
  @Prop tint: ResourceColor = $r('sys.color.brand');
  @StorageLink('fanqieWebEnabled') private fanqieEnabled: boolean = false;
  onOpenFanqieLogin: () => void = () => {};
  onDisabled: () => void = () => {};
  onClose: () => void = () => {};

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.fanqieEnabled = FanqieWeb.enabled(context);
  }

  private disableFanqie(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    AlertDialog.show({
      title: '所有番茄小说切回公开章节？',
      message: '正在下载的授权章节可能会暂停。已下载内容保留，官网账号不会退出。',
      primaryButton: {
        value: '取消',
        action: (): void => {}
      },
      secondaryButton: {
        value: '全部切换',
        fontColor: $r('app.color.ui_text_error'),
        action: (): void => {
          FanqieWeb.setEnabled(context, false);
          this.fanqieEnabled = false;
          promptAction.showToast({ message: '已切换为仅用公开章节' });
          this.onDisabled();
          this.onClose();
        }
      }
    });
  }

  @Builder
  private Badge(glyph: string, active: boolean) {
    Text(glyph)
      .width(40)
      .height(40)
      .fontSize(18)
      .fontWeight(FontWeight.Bold)
      .fontColor(active ? '#FFFFFF' : $r('app.color.ui_text_muted'))
      .textAlign(TextAlign.Center)
      .backgroundColor(active ? '#DC4D2A' : $r('app.color.ui_surface_button'))
      .borderRadius(13)
  }

  @Builder
  private UpcomingRow(glyph: string, title: string) {
    Row({ space: 12 }) {
      this.Badge(glyph, false)
      Text(title)
        .fontSize(16)
        .fontColor($r('app.color.ui_text_primary'))
        .layoutWeight(1)
      Text('开发中')
        .fontSize(14)
        .fontColor($r('app.color.ui_text_muted'))
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .opacity(0.7)
  }

  build() {
    Column({ space: 14 }) {
      Column({ space: 12 }) {
        Row({ space: 12 }) {
          this.Badge('番', true)
          Column({ space: 3 }) {
            Text('番茄小说')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ui_text_primary'))
            Text(this.fanqieEnabled ? '已启用网页登录' : 'SVIP 网页阅读')
              .fontSize(13)
              .fontColor($r('app.color.ui_text_secondary'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button(this.fanqieEnabled ? '管理' : '去登录')
            .height(38)
            .fontSize(14)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(this.tint)
            .borderRadius(10)
            .onClick((): void => {
              this.onClose();
              this.onOpenFanqieLogin();
            })
        }
        .width('100%')

        Text(this.fanqieEnabled
          ? '所有番茄小说共用网页登录状态。切换或退出账号请前往官网。'
          : '在番茄官网登录后点「完成」，所有番茄小说的目录、下载和查更都会使用该账号的阅读权限。')
          .fontSize(14)
          .lineHeight(21)
          .fontColor($r('app.color.ui_text_secondary'))
          .width('100%')

        if (this.fanqieEnabled) {
          Button('仅用公开章节')
            .width('100%')
            .height(42)
            .fontSize(14)
            .fontColor($r('app.color.ui_text_primary'))
            .backgroundColor($r('app.color.ui_surface_button'))
            .borderRadius(10)
            .onClick((): void => this.disableFanqie())
        }
      }
      .width('100%')
      .padding(14)
      .backgroundColor($r('app.color.ui_surface_subtle'))
      .borderRadius(16)

      Column() {
        this.UpcomingRow('起', '起点中文网')
        Divider()
          .color($r('app.color.ui_border'))
          .margin({ left: 66, right: 14 })
        this.UpcomingRow('···', '其他平台')
      }
      .width('100%')
      .backgroundColor($r('app.color.ui_surface_subtle'))
      .borderRadius(16)
    }
    .width('100%')
    .padding({ top: 14, bottom: 18 })
  }
}

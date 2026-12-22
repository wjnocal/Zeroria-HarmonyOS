// SPDX-License-Identifier: AGPL-3.0-only
// Source attribution and brand notices under section 7(c), (e) are in NOTICE.
import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { pasteboard } from '@kit.BasicServicesKit';

@Component
export struct OpenSourcePanel {
  @Prop tint: ResourceColor = $r('sys.color.brand');
  onOpenUrl: (url: string) => void = () => {};
  onClose: () => void = () => {};

  @State private detailTitle: string = '';
  @State private detailBody: string = '';
  private static readonly PROJECT_URL: string = 'https://github.com/wjnocal/Zeroria-HarmonyOS';

  private openLicense(title: string, rawFileName: string): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const bytes = context.resourceManager.getRawFileContentSync(`licenses/${rawFileName}`);
      this.detailTitle = title;
      this.detailBody = util.TextDecoder.create('utf-8').decodeToString(bytes);
    } catch (_) {
      promptAction.showToast({ message: '无法读取许可文件，请前往项目仓库查看' });
    }
  }

  private copyProjectUrl(): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, OpenSourcePanel.PROJECT_URL);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制项目地址' });
    } catch (_) {
      promptAction.showToast({ message: '复制失败' });
    }
  }

  @Builder
  private LicenseRow(title: string, file: string) {
    Row() {
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ui_text_primary'))
        .layoutWeight(1)
      Text('›')
        .fontSize(22)
        .fontColor($r('app.color.ui_text_muted'))
    }
    .width('100%')
    .height(48)
    .padding({ left: 14, right: 14 })
    .backgroundColor($r('app.color.ui_surface_subtle'))
    .borderRadius(12)
    .onClick((): void => this.openLicense(title, file))
  }

  build() {
    if (this.detailTitle.length > 0) {
      Column({ space: 12 }) {
        Text(this.detailTitle)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_primary'))
          .width('100%')
        Scroll() {
          Text(this.detailBody)
            .fontSize(14)
            .lineHeight(22)
            .fontColor($r('app.color.ui_text_body'))
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
        }
        .height(360)
        .width('100%')
        .padding(12)
        .backgroundColor($r('app.color.ui_surface_subtle'))
        .borderRadius(12)

        Button('返回')
          .width('100%')
          .height(44)
          .fontColor($r('app.color.ui_text_primary'))
          .backgroundColor($r('app.color.ui_surface_button'))
          .borderRadius(12)
          .onClick((): void => {
            this.detailTitle = '';
            this.detailBody = '';
          })
      }
      .width('100%')
      .padding({ top: 12, bottom: 12 })
    } else {
      Scroll() {
        Column({ space: 10 }) {
          Text('Zeroria · HarmonyOS\nCopyright © 2026 wjnocal\n\n项目自有代码采用 GNU AGPL 第 3 版（AGPL-3.0-only）。可以按协议使用、修改、分发和商用。分发修改版时请标明修改并提供对应源码。软件在法律允许的范围内不提供担保。')
            .fontSize(14)
            .lineHeight(22)
            .fontColor($r('app.color.ui_text_body'))
            .width('100%')

          Text('项目源码与发布记录（点按打开，长按复制）')
            .fontSize(13)
            .fontColor($r('app.color.ui_text_secondary'))
            .width('100%')
            .margin({ top: 4 })

          Text(OpenSourcePanel.PROJECT_URL)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tint)
            .width('100%')
            .padding({ top: 4, bottom: 6 })
            .onClick((): void => {
              this.onClose();
              this.onOpenUrl(OpenSourcePanel.PROJECT_URL);
            })
            .gesture(
              LongPressGesture({ repeat: false }).onAction((): void => {
                this.copyProjectUrl();
              })
            )

          Divider().color($r('app.color.ui_border')).margin({ top: 2, bottom: 2 })

          this.LicenseRow('GNU AGPL 第 3 版全文', 'LICENSE')
          this.LicenseRow('版权、品牌与素材使用规则', 'NOTICE')

          Divider().color($r('app.color.ui_border')).margin({ top: 2, bottom: 2 })

          this.LicenseRow('第三方组件与书源声明', 'THIRD_PARTY_NOTICES')
          this.LicenseRow('Apache 2.0', 'Apache-2.0.txt')

          Button('关闭')
            .width('100%')
            .height(44)
            .fontColor($r('app.color.ui_text_primary'))
            .backgroundColor($r('app.color.ui_surface_button'))
            .borderRadius(12)
            .margin({ top: 6 })
            .onClick((): void => this.onClose())
        }
        .width('100%')
        .padding({ top: 12, bottom: 12 })
      }
      .constraintSize({ maxHeight: 480 })
      .width('100%')
    }
  }
}

import { OnboardingManager, OnboardingStepInfo } from '../data/OnboardingManager';

@Component
export struct OnboardingOverlay {
  @Prop @Watch('measureTarget') step: OnboardingStepInfo = OnboardingManager.STEPS[0];
  @Prop tint: ResourceColor = $r('sys.color.brand');
  onNext: () => void = () => {};
  onPrev: () => void = () => {};
  onSkip: () => void = () => {};

  @State private hasTargetRect: boolean = false;
  @State private targetX: number = 0;
  @State private targetY: number = 0;
  @State private targetW: number = 0;
  @State private targetH: number = 0;

  aboutToAppear(): void {
    this.measureTarget();
  }

  private measureTarget(): void {
    this.hasTargetRect = false;
    const id = this.step.targetId;
    if (id.length === 0) {
      return;
    }
    setTimeout((): void => {
      try {
        const rect = this.getUIContext().getComponentUtils().getRectangleById(id);
        const w = px2vp(rect.size.width);
        const h = px2vp(rect.size.height);
        const x = px2vp(rect.windowOffset.x);
        const y = px2vp(rect.windowOffset.y);
        if (w > 12 && h > 12 && y >= 0 && y < 1200) {
          this.targetX = Math.max(4, x - 4);
          this.targetY = Math.max(4, y - 4);
          this.targetW = w + 8;
          this.targetH = h + 8;
          this.hasTargetRect = true;
        }
      } catch (_) {
        this.hasTargetRect = false;
      }
    }, 120);
  }

  private counterLabel(): string {
    if (this.step.id === 'EMPTY') {
      return '最后一步';
    }
    return `${this.step.indexInSection} / ${this.step.sectionTotal}`;
  }

  private isLastStep(): boolean {
    return this.step.id === 'SETTINGS' || this.step.id === 'EMPTY';
  }

  private canGoBack(): boolean {
    return this.step.isWelcome && this.step.indexInSection > 1;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Scrim absorbs all touch events so highlighted UI is visual-only during the guide.
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#AA10131C')
        .onClick((): void => {})

      if (this.hasTargetRect) {
        Column()
          .width(this.targetW)
          .height(this.targetH)
          .position({ x: this.targetX, y: this.targetY })
          .borderRadius(16)
          .border({ width: 2, color: '#FFFFFF' })
          .backgroundColor('#18FFFFFF')
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 12 }) {
        Row() {
          Text(this.step.section)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tint)
            .layoutWeight(1)
          Text(this.counterLabel())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ui_text_muted'))
        }
        .width('100%')

        if (this.step.isWelcome) {
          Row({ space: 5 }) {
            ForEach([1, 2, 3, 4, 5, 6], (segment: number) => {
              Blank()
                .layoutWeight(1)
                .height(4)
                .borderRadius(2)
                .backgroundColor(segment <= this.step.indexInSection ? this.tint : $r('app.color.ui_border'))
            }, (segment: number): string => `seg_${segment}`)
          }
          .width('100%')
          .margin({ top: 2, bottom: 2 })
        }

        Text(this.step.title)
          .fontSize(this.step.isWelcome ? 24 : 20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ui_text_primary'))
          .width('100%')

        Text(this.step.body)
          .fontSize(15)
          .lineHeight(23)
          .fontColor($r('app.color.ui_text_body'))
          .width('100%')

        Row({ space: 8 }) {
          Text('跳过')
            .fontSize(14)
            .fontColor($r('app.color.ui_text_muted'))
            .padding({ left: 6, right: 10, top: 10, bottom: 10 })
            .onClick((): void => this.onSkip())

          Blank()

          if (this.canGoBack()) {
            Button('上一步')
              .height(40)
              .fontSize(14)
              .fontColor($r('app.color.ui_text_primary'))
              .backgroundColor($r('app.color.ui_surface_button'))
              .borderRadius(12)
              .onClick((): void => this.onPrev())
          }

          Button(this.isLastStep() ? '完成' : '下一步')
            .height(40)
            .fontSize(14)
            .fontColor($r('app.color.ui_text_on_accent'))
            .backgroundColor(this.tint)
            .borderRadius(12)
            .onClick((): void => this.onNext())
        }
        .width('100%')
        .margin({ top: 6 })
      }
      .width('88%')
      .constraintSize({ maxWidth: 420 })
      .padding({ left: 20, right: 20, top: 18, bottom: 16 })
      .backgroundColor($r('app.color.ui_surface'))
      .borderRadius(22)
      .shadow({ radius: 22, color: '#55000000', offsetY: 8 })
    }
    .width('100%')
    .height('100%')
    .zIndex(999)
  }
}

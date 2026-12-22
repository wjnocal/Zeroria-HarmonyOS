import { ChapterRecord } from '../model/Models';

@Component
export struct ComicReader {
  @Prop chapters: Array<ChapterRecord> = new Array<ChapterRecord>();
  @Link @Watch('onExternalIndexChanged') chapterIndex: number;
  @Prop readMode: number = 0;
  @Prop backgroundColorValue: string = '#121212';
  @Prop textColorValue: string = '#EAEAEA';
  @Prop safeTop: number = 44;
  onToggleControls: () => void = () => {};
  onPageChanged: (index: number) => void = () => {};

  @State private zoomScale: number = 1;
  @State private baseZoomScale: number = 1;
  @State private offsetX: number = 0;
  @State private offsetY: number = 0;
  @State private panStartX: number = 0;
  @State private panStartY: number = 0;
  private swiperController: SwiperController = new SwiperController();
  private listScroller: Scroller = new Scroller();
  private syncingFromInternal: boolean = false;

  private onExternalIndexChanged(): void {
    if (this.syncingFromInternal) {
      this.syncingFromInternal = false;
      return;
    }
    this.resetZoom();
    if (this.readMode === 1) {
      try {
        this.listScroller.scrollToIndex(this.chapterIndex, false, ScrollAlign.START);
      } catch (_) {
        // Scroller may not be attached yet.
      }
    } else {
      try {
        this.swiperController.changeIndex(this.chapterIndex, false);
      } catch (_) {
        // Swiper may not be attached yet.
      }
    }
  }

  private resetZoom(): void {
    this.zoomScale = 1;
    this.baseZoomScale = 1;
    this.offsetX = 0;
    this.offsetY = 0;
    this.panStartX = 0;
    this.panStartY = 0;
  }

  private toggleDoubleTapZoom(): void {
    if (this.zoomScale > 1.05) {
      this.resetZoom();
    } else {
      this.zoomScale = 2.0;
      this.baseZoomScale = 2.0;
      this.offsetX = 0;
      this.offsetY = 0;
    }
  }

  private imageUriOf(chapter: ChapterRecord): string {
    if (!chapter.content.startsWith('image:')) {
      return '';
    }
    const raw = chapter.content.substring(6);
    if (raw.startsWith('file://') || raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }
    return `file://${raw}`;
  }

  private textBodyOf(chapter: ChapterRecord): string {
    if (chapter.content.startsWith('text:')) {
      return chapter.content.substring(5);
    }
    return chapter.content;
  }

  private commitPage(index: number): void {
    if (index < 0 || index >= this.chapters.length || index === this.chapterIndex) {
      return;
    }
    this.syncingFromInternal = true;
    this.chapterIndex = index;
    this.resetZoom();
    this.onPageChanged(index);
  }

  @Builder
  private ComicPageItem(chapter: ChapterRecord, fullHeight: boolean) {
    if (chapter.content.startsWith('image:')) {
      Stack({ alignContent: Alignment.Center }) {
        Image(this.imageUriOf(chapter))
          .width('100%')
          .height(fullHeight ? '100%' : undefined)
          .objectFit(ImageFit.Contain)
          .autoResize(true)
          .scale({ x: fullHeight ? this.zoomScale : 1, y: fullHeight ? this.zoomScale : 1 })
          .translate({ x: fullHeight ? this.offsetX : 0, y: fullHeight ? this.offsetY : 0 })
      }
      .width('100%')
      .height(fullHeight ? '100%' : undefined)
      .clip(true)
      .gesture(
        GestureGroup(GestureMode.Parallel,
          TapGesture({ count: 2 }).onAction((): void => {
            if (fullHeight) {
              this.toggleDoubleTapZoom();
            }
          }),
          TapGesture({ count: 1 }).onAction((): void => {
            this.onToggleControls();
          }),
          PinchGesture({ fingers: 2 })
            .onActionStart((): void => {
              this.baseZoomScale = this.zoomScale;
            })
            .onActionUpdate((event: GestureEvent): void => {
              if (!fullHeight) return;
              const next = Math.max(1, Math.min(3.5, this.baseZoomScale * event.scale));
              this.zoomScale = next;
              if (next <= 1.01) {
                this.offsetX = 0;
                this.offsetY = 0;
              }
            })
            .onActionEnd((): void => {
              this.baseZoomScale = this.zoomScale;
            }),
          PanGesture({ fingers: 1 })
            .onActionStart((): void => {
              this.panStartX = this.offsetX;
              this.panStartY = this.offsetY;
            })
            .onActionUpdate((event: GestureEvent): void => {
              if (!fullHeight || this.zoomScale <= 1.05) return;
              const maxOffset = 220 * (this.zoomScale - 1);
              this.offsetX = Math.max(-maxOffset, Math.min(maxOffset, this.panStartX + event.offsetX));
              this.offsetY = Math.max(-maxOffset, Math.min(maxOffset, this.panStartY + event.offsetY));
            })
        )
      )
    } else {
      Scroll() {
        Column({ space: 14 }) {
          Text(chapter.title)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.textColorValue)
            .width('100%')
            .textAlign(TextAlign.Center)
          Text(this.textBodyOf(chapter))
            .fontSize(17)
            .lineHeight(28)
            .fontColor(this.textColorValue)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: this.safeTop + 20, bottom: 80 })
      }
      .width('100%')
      .height(fullHeight ? '100%' : undefined)
      .onClick((): void => this.onToggleControls())
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.readMode === 1) {
        List({ scroller: this.listScroller, initialIndex: this.chapterIndex, space: 6 }) {
          ForEach(this.chapters, (chapter: ChapterRecord, index: number) => {
            ListItem() {
              this.ComicPageItem(chapter, false)
            }
            .width('100%')
          }, (chapter: ChapterRecord, index: number): string => `comic_v_${index}_${chapter.title}`)
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.safeTop, bottom: 48 })
        .backgroundColor(this.backgroundColorValue)
        .scrollBar(BarState.Off)
        .onScrollIndex((firstIndex: number): void => {
          this.commitPage(firstIndex);
        })
      } else {
        Swiper(this.swiperController) {
          ForEach(this.chapters, (chapter: ChapterRecord, index: number) => {
            this.ComicPageItem(chapter, true)
          }, (chapter: ChapterRecord, index: number): string => `comic_h_${index}_${chapter.title}`)
        }
        .index(this.chapterIndex)
        .loop(false)
        .indicator(false)
        .disableSwipe(this.zoomScale > 1.05)
        .width('100%')
        .height('100%')
        .backgroundColor(this.backgroundColorValue)
        .onChange((index: number): void => {
          this.commitPage(index);
        })
      }

      Text(`${this.chapterIndex + 1} / ${Math.max(1, this.chapters.length)}`)
        .fontSize(12)
        .fontColor('#FFFFFF')
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .backgroundColor('#88000000')
        .borderRadius(12)
        .margin({ right: 16, bottom: 20 })
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.backgroundColorValue)
  }
}

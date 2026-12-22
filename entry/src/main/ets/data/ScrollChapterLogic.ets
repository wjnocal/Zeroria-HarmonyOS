/** Bidirectional scroll-mode chapter transition rules with anti-bounce invariants. */
export class ScrollChapterLogic {
  static readonly RETREAT_OVERSCROLL_VP: number = -48;
  static readonly RETREAT_PULL_VP: number = 56;

  static shouldAdvance(offset: number, nextBoundary: number, deltaY: number,
    chapterIndex: number, totalChapters: number): boolean {
    return nextBoundary > 0 &&
      chapterIndex + 1 < totalChapters &&
      offset >= nextBoundary &&
      deltaY >= 0;
  }

  static shouldRetreatByOverscroll(offset: number, chapterIndex: number): boolean {
    return chapterIndex > 0 && offset <= ScrollChapterLogic.RETREAT_OVERSCROLL_VP;
  }

  static shouldRetreatByPull(startOffset: number, pullDistance: number, chapterIndex: number): boolean {
    return chapterIndex > 0 &&
      startOffset <= 2 &&
      pullDistance >= ScrollChapterLogic.RETREAT_PULL_VP;
  }

  /**
   * Computes a landing scroll offset near the end of the previous chapter while
   * staying strictly above nextBoundary so advanceScroll never immediately bounces forward.
   */
  static retreatTargetOffset(nextBoundary: number, viewportHeight: number): number {
    if (nextBoundary <= 0) {
      return 0;
    }
    const safeViewport = Math.max(120, viewportHeight - 36);
    const ideal = Math.max(0, nextBoundary - safeViewport);
    const ceiling = Math.max(0, nextBoundary - 12);
    return Math.min(ideal, ceiling);
  }
}

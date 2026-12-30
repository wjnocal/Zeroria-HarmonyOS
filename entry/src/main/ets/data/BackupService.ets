import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { DataCodec } from './DataCodec';
import { TextAnchors } from './TextAnchors';
import { CloudLedger } from './CloudLedger';
import {
  BackupBookRecord,
  BackupDocument,
  BookRecord,
  BookmarkRecord,
  ChapterRecord,
  LibrarySnapshot,
  ReaderSettings,
  DailyReadingRecord,
  TextPosition,
  NoteRecord
} from '../model/Models';
import { LibraryStore } from './LibraryStore';
import { StorageIO } from './StorageIO';
import { OnlineDownloadManager } from './OnlineDownloadManager';

class AndroidBookInfo {
  title: string = '';
  bookmarks?: Object[];
  notes?: Object[];
}
class AndroidBackupInfo {
  books: AndroidBookInfo[] = [];
}
export class BackupPreview {
  android: string = '';
  document: BackupDocument = new BackupDocument();
  conflicts: number = 0;
  missing: number = 0;
  revision: number = 0;

  summary(): string {
    if (this.android) return this.android;
    return '共 ' + this.document.books.length + ' 本，冲突 ' + this.conflicts + ' 本，缺正文或图片 ' +
      this.missing + ' 本将跳过。备份含章节、书签和笔记，不含原文件、漫画图片和账号。';
  }
}

export class BackupService {
  static readonly MAX_BYTES: number = 64 * 1024 * 1024;

  static document(snapshot: LibrarySnapshot): BackupDocument {
    const document = new BackupDocument();
    document.exportedAt = Date.now();
    document.settings = BackupService.settings(snapshot.settings);
    document.dailyReading = snapshot.dailyReading.map(BackupService.daily);
    document.readingGoalMinutes = snapshot.readingGoalMinutes;
    document.bookshelfBackgroundOpacity = snapshot.bookshelfBackgroundOpacity;
    document.bookshelfGridMode = snapshot.bookshelfGridMode;
    document.bookshelfSortMode = snapshot.bookshelfSortMode;
    document.userName = snapshot.userName;
    const local = snapshot.books.filter((b: BookRecord): boolean => b.fileType !== 'remote-manga' && !b.subscription);
    const include = new Set<string>(local.map((b: BookRecord): string => b.id));
    document.bookmarks = snapshot.bookmarks.filter((m: BookmarkRecord): boolean => include.has(m.bookId));
    document.notes = snapshot.notes.filter((n: NoteRecord): boolean => include.has(n.bookId));
    local.forEach((book: BookRecord) => {
      const item = new BackupBookRecord();
      item.book = BackupService.copyBook(book);
      item.book.syncId = book.syncId;
      item.book.originalFilePath = '';
      item.book.chapterFilePath = '';
      item.book.downloadKey = '';
      item.chapters = LibraryStore.loadChapters(book).map((c: ChapterRecord): ChapterRecord =>
        new ChapterRecord(c.title, c.content.startsWith('image:') ? 'image:missing' : c.content));
      document.books.push(item);
    });

    return document;
  }

  static async exportBackup(context: common.UIAbilityContext, snapshot: LibrarySnapshot): Promise<string> {
    const document = BackupService.document(snapshot);
    const complete = document.books.filter((entry: BackupBookRecord): boolean => !BackupService.missing(entry));
    if (complete.some((entry: BackupBookRecord): boolean => entry.book.downloadComplete !== false &&
      entry.chapters.length !== entry.book.totalChapters)) throw new Error('本机部分章节不完整，请先检查书籍');
    const bytes = DataCodec.encode(JSON.stringify(document));
    if (bytes.length > BackupService.MAX_BYTES) throw new Error('备份超过 64 MiB，请使用云端书架按书同步');
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [`Zeroria-backup-${BackupService.dateName()}.json`];
    options.fileSuffixChoices = ['JSON 备份|.json'];
    const uris = await new picker.DocumentViewPicker(context).save(options);
    if (uris.length === 0) {
      throw new Error('未选择保存位置');
    }
    await StorageIO.usingAsync<void>(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC, async (file: fs.File): Promise<void> => {
      try {
        const payload = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length);
        if ((await fs.write(file.fd,payload)) !== bytes.length) throw new Error('备份写入不完整，请检查可用空间');
        await fs.fsync(file.fd);
      } catch (e) {
        throw StorageIO.failure('备份保存失败，请检查存储空间后重试',e as Error);
      }
    });
    const omitted = snapshot.books.length - complete.length;
    return '已备份 ' + complete.length + ' 本文字书' + (omitted > 0 ? '，另有 ' + omitted + ' 本漫画或缺正文书籍未包含内容' : '');
  }

  static async preview(context: common.UIAbilityContext): Promise<BackupPreview> {
    if (OnlineDownloadManager.shared().isRunning()) throw new Error('请先完成或暂停下载，再恢复备份');
    const options = new picker.DocumentSelectOptions();
    options.fileSuffixFilters = ['Zeroria 备份|.json'];
    options.maxSelectNumber = 1;
    const uris = await new picker.DocumentViewPicker(context).select(options);
    if (uris.length === 0) throw new Error('Cancel');
    return BackupService.inspect(BackupService.readUriText(uris[0]), LibraryStore.load(context));
  }

  static inspect(text: string, snapshot: LibrarySnapshot): BackupPreview {
    const document = JSON.parse(DataCodec.json(DataCodec.encode(text),BackupService.MAX_BYTES)) as BackupDocument;
    if (!document || !Array.isArray(document.books) || document.books.length > 10000) {
      throw new Error('未找到有效的书库清单');
    }
    if (document.schema || document.kind) throw new Error('这是 WebDAV 同步数据，请使用云端书架');
    if (document.version === 2 || (document.books.length > 0 && document.books[0] && !document.books[0].book &&
      !document.books[0].chapters)) {
      const flat = (JSON.parse(text) as AndroidBackupInfo).books;
      if (document.version !== 2 || !flat.length || flat.some((b):boolean => !b || typeof b.title !== 'string' ||
        (b.notes !== undefined && !Array.isArray(b.notes)) ||
        (b.bookmarks !== undefined && !Array.isArray(b.bookmarks)))) throw new Error('Android 书架备份为空或版本过旧');
      const preview = new BackupPreview();
      preview.revision = snapshot.revision;
      preview.missing = flat.length;
      const notes = flat.reduce((total:number,b):number => total + (b.notes?.length ?? 0),0);
      const marks = flat.reduce((total:number,b):number => total + (b.bookmarks?.length ?? 0),0);
      preview.android = 'Android 书架备份中有 ' + flat.length + ' 本书、' + marks + ' 个书签和 ' + notes +
        ' 条笔记。\n' + flat.slice(0,3).map((b):string => '《' + b.title.slice(0,40) + '》').join('、') +
        (flat.length > 3 ? '等' : '') + '\n不含正文与图片，不能直接恢复。请在安卓端通过 WebDAV 上传原书和笔记，或导入原文件。已有书可在文件管理中重新关联。';
      return preview;
    }
    if (document.version !== 1) throw new Error('暂不支持此备份版本');
    const result = new BackupPreview();
    result.document = document;
    result.revision = snapshot.revision;
    const ids = new Set<string>();
    document.books.forEach((entry: BackupBookRecord): void => {
      const book = entry?.book;
      if (!book || typeof book.id !== 'string' || !book.id || ids.has(book.id) ||
        (book.syncId !== undefined && typeof book.syncId !== 'string') ||
        (book.fileType !== undefined && typeof book.fileType !== 'string') ||
        (book.category !== undefined && typeof book.category !== 'string') ||
        (book.description !== undefined && typeof book.description !== 'string') ||
        (book.downloadComplete !== undefined && typeof book.downloadComplete !== 'boolean') ||
        !BackupService.validCount(book.totalChapters) || !BackupService.validCount(book.currentChapterIndex) ||
        !BackupService.validCount(book.currentPageIndex) || !BackupService.validNumber(book.scrollOffset) ||
        !BackupService.validNumber(book.pinnedAt) || !BackupService.validNumber(book.finishedAt) ||
        !BackupService.validNumber(book.createdAt) || !BackupService.validNumber(book.updatedAt) || book.subscription || typeof book.title !== 'string' || !book.title.trim() ||
        typeof book.author !== 'string' || !Array.isArray(entry.chapters) || entry.chapters.length > 50000) {
        throw new Error('备份中的书籍标识或目录异常');
      }
      LibraryStore.assertId(book.id);
      ids.add(book.id);
      if (entry.chapters.some((c: ChapterRecord): boolean => !c || typeof c.content !== 'string' ||
        typeof c.title !== 'string' || !c.content.trim())) throw new Error('章节损坏，未恢复任何书籍');
      if (BackupService.missing(entry)) {
        result.missing++;
        return;
      }
      if (!/^(?:online-)?(?:epub|txt)$/i.test(book.fileType || 'txt')) throw new Error('备份包含不能恢复的书籍类型');
      if (book.downloadComplete !== false && book.totalChapters > 0 && entry.chapters.length !== book.totalChapters) {
        throw new Error('章节数量不匹配，未恢复任何书籍');
      }
      if (BackupService.candidates(snapshot, book).length > 0) result.conflicts++;
    });
    if (document.notes !== undefined && (!Array.isArray(document.notes) ||
      document.notes.some((n: NoteRecord): boolean => !n || !ids.has(n.bookId) || typeof n.noteText !== 'string' ||
        !BackupService.validCount(n.chapterIndex) || !BackupService.validCount(n.paragraphIndex) ||
        (n.color !== undefined && typeof n.color !== 'string') ||
        (n.selectedText !== undefined && typeof n.selectedText !== 'string') ||
        !Number.isSafeInteger(n.textStartOffset ?? -1) || !Number.isSafeInteger(n.textEndOffset ?? -1)))) {
      throw new Error('备份的笔记记录无效');
    }
    if (document.bookmarks !== undefined && (!Array.isArray(document.bookmarks) ||
      document.bookmarks.some((b: BookmarkRecord): boolean => !b || !ids.has(b.bookId) ||
        !BackupService.validCount(b.chapterIndex) || !BackupService.validCount(b.pageIndex) ||
        !BackupService.validNumber(b.scrollOffset) || (b.summary !== undefined && typeof b.summary !== 'string') ||
        (b.chapterTitle !== undefined && typeof b.chapterTitle !== 'string')))) throw new Error('备份的书签记录无效');
    if (document.settings !== undefined) document.settings = BackupService.settings(document.settings);
    if (document.dailyReading !== undefined) {
      if (!Array.isArray(document.dailyReading)) throw new Error('阅读时长格式无效');
      document.dailyReading = document.dailyReading.map(BackupService.daily);
    }
    if ((document.userName !== undefined && typeof document.userName !== 'string') ||
      !BackupService.validNumber(document.readingGoalMinutes) || !BackupService.validNumber(document.bookshelfBackgroundOpacity) ||
      !BackupService.validCount(document.bookshelfSortMode)) throw new Error('备份中的个人设置格式无效');
    return result;
  }

  private static validCount(n?: number): boolean {
    return n === undefined || (Number.isSafeInteger(n) && n >= 0);
  }

  private static validNumber(n?: number): boolean {
    return n === undefined || (Number.isFinite(n) && n >= 0);
  }

  private static daily(src: DailyReadingRecord): DailyReadingRecord {
    if (!src || typeof src.date !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(src.date) ||
      !Number.isSafeInteger(src.readingMillis) || src.readingMillis < 0 || !BackupService.validNumber(src.createdAt)) {
      throw new Error('备份中的时长记录无效');
    }
    const result = new DailyReadingRecord(src.date,src.readingMillis);
    result.syncId = CloudLedger.validId(src.syncId) ? src.syncId : '';
    result.createdAt = src.createdAt ?? 0;
    return result;
  }

  private static settings(src: ReaderSettings): ReaderSettings {
    if (!src || typeof src !== 'object' || Array.isArray(src)) throw new Error('排版设置无效');
    const clean = new ReaderSettings();
    const incoming = JSON.parse(JSON.stringify(src)) as Record<string,number>;
    const record = JSON.parse(JSON.stringify(clean)) as Record<string,number>;
    for (const k of Object.keys(record)) {
      if (incoming[k] === undefined) continue;
      if (!Number.isFinite(incoming[k])) throw new Error('排版数值无效');
      record[k] = incoming[k];
    }
    clean.fontMode = Math.max(0,Math.min(2,Math.floor(record['fontMode'])));
    clean.themeMode = Math.floor(record['themeMode']);
    clean.firstLineIndent = Math.max(0,Math.min(8,record['firstLineIndent']));
    clean.lineHeight = record['lineHeight'];
    clean.pageMargin = record['pageMargin'];
    clean.paragraphGap = Math.max(0,Math.min(60,record['paragraphGap']));
    clean.textSize = record['textSize'];
    clean.readMode = record['readMode'];
    return clean;
  }

  private static missing(entry: BackupBookRecord): boolean {
    return !entry.chapters.length || entry.chapters.some((c: ChapterRecord): boolean => c.content.startsWith('image:'));
  }

  private static candidates(snapshot: LibrarySnapshot, source: BookRecord): BookRecord[] {
    const exact = snapshot.books.filter((b: BookRecord): boolean =>
      (source.syncId?.length > 0 && b.syncId === source.syncId) || b.restoredFrom === source.id ||
      (b.id === source.id && b.createdAt === source.createdAt));
    if (exact.length) return exact;
    return snapshot.books.filter((b: BookRecord): boolean => b.title === source.title && b.author === source.author);
  }

  static restore(context: common.UIAbilityContext, plan: BackupPreview, mode: string, settings: boolean = false): number {
    if (plan.android) throw new Error('该备份仅供预览，未写入书架');
    if (OnlineDownloadManager.shared().isRunning()) throw new Error('请先暂停下载');
    const base = LibraryStore.load(context);
    if (base.revision !== plan.revision) throw new Error('当前书库已变化，请重新预览');
    const snapshot = LibraryStore.clone(base);
    const document = plan.document;
    const idMap = new Map<string, string>();
    const replaced = new Set<string>();
    let restored = 0;
    document.books.forEach((item: BackupBookRecord): void => {
      if (BackupService.missing(item)) return;
      const matches = BackupService.candidates(base, item.book);
      if (matches.length > 0 && mode === 'skip') return;
      const chosen = mode === 'replace' && matches.length === 1 ? matches[0] : undefined;
      if (matches.length && mode === 'replace' && (!chosen || replaced.has(chosen.id) ||
        (!item.book.syncId || chosen.syncId !== item.book.syncId) &&
        chosen.restoredFrom !== item.book.id && (chosen.id !== item.book.id || chosen.createdAt !== item.book.createdAt))) {
        throw new Error('无法唯一确认同名书，请改用保留两本或跳过冲突');
      }
      if (chosen && (chosen.subscription || !/^(?:online-)?(?:epub|txt)$/i.test(chosen.fileType) ||
        chosen.syncId?.startsWith('private-') || (item.book.downloadComplete === false && chosen.downloadComplete))) {
        throw new Error('无法用此备份替换该书，请选择保留两本或跳过冲突');
      }
      const id = chosen?.id ?? LibraryStore.unique('restore');
      if (chosen) replaced.add(id);
      const book = BackupService.copyBook(item.book);
      book.id = id;
      book.restoredFrom = item.book.id;
      book.originalFilePath = chosen?.originalFilePath ?? '';
      book.coverPath = chosen?.coverPath;
      book.downloadKey = chosen?.downloadKey ?? '';
      const sync = item.book.syncId;
      const reusable = CloudLedger.validId(sync) && sync.length <= 128 && !sync.startsWith('private-') &&
        !snapshot.books.some((b: BookRecord): boolean => b.syncId === sync);
      book.syncId = chosen?.syncId || (reusable ? sync : LibraryStore.unique('local'));
      // Associations can come only from an already matched local copy.
      book.groupId = chosen?.groupId;
      book.favorite = chosen?.favorite;
      book.lastReadAt = chosen?.lastReadAt;
      book.origin = chosen?.origin;
      book.stableSource = chosen?.stableSource;
      book.downloadPreferences = chosen?.downloadPreferences;
      book.downloadSourceVersion = chosen?.downloadSourceVersion;
      book.downloadRevision = (chosen?.downloadRevision ?? 0) + 1;
      book.chapterFilePath = LibraryStore.generation(context, id) + '/chapters.json';
      book.totalChapters = book.downloadComplete ? item.chapters.length : Math.max(item.chapters.length, book.totalChapters);
      book.availableChapters = item.chapters.length;
      book.currentChapterIndex = Math.max(0, Math.min(item.chapters.length - 1, book.currentChapterIndex ?? 0));
      book.updatedAt = Date.now();
      book.syncUpdatedAt = book.updatedAt;
      const chapters = item.chapters.map((c: ChapterRecord): ChapterRecord => new ChapterRecord(c.title, c.content));
      const at = chapters[book.currentChapterIndex];
      const display = item.book.position?.offset ?? 0;
      const offset = display - TextAnchors.prefix(at);
      if (Number.isSafeInteger(display) && display > 0 && offset >= 0 && offset <= TextAnchors.body(at).length) {
        book.position = TextAnchors.capture(at,offset);
      }
      LibraryStore.saveChapters(book.chapterFilePath, chapters);
      if (LibraryStore.loadChapters(book).length !== item.chapters.length) throw new Error('写入章节失败');
      idMap.set(item.book.id, id);
      if (chosen) snapshot.books[snapshot.books.findIndex((b: BookRecord): boolean => b.id === id)] = book;
      else snapshot.books.push(book);
      restored++;
    });


    if (document.bookmarks !== undefined) {
      document.bookmarks.forEach((source: BookmarkRecord) => {
        const newBookId = idMap.get(source.bookId);
        if (newBookId !== undefined) {
          const bookmark = BackupService.copyBookmark(source);
          bookmark.bookId = newBookId;
          const duplicated = snapshot.bookmarks.some((existing: BookmarkRecord): boolean =>
            existing.bookId === newBookId && existing.chapterIndex === bookmark.chapterIndex &&
            existing.pageIndex === bookmark.pageIndex && Math.abs(existing.scrollOffset - bookmark.scrollOffset) < 1 &&
            existing.summary === bookmark.summary);
          if (!duplicated) {
            bookmark.id = `${Date.now()}_bookmark_${snapshot.bookmarks.length}`;
            bookmark.syncId = '';
            bookmark.updatedAt = Date.now();
            snapshot.bookmarks.push(bookmark);
          }
        }
      });
    }
    if (document.notes !== undefined) {
      document.notes.forEach((source: NoteRecord) => {
        const newBookId = idMap.get(source.bookId);
        if (newBookId !== undefined) {
          const note = BackupService.copyNote(source);
          note.bookId = newBookId;
          const duplicated = snapshot.notes.some((existing: NoteRecord): boolean => existing.bookId === newBookId &&
            existing.chapterIndex === note.chapterIndex && existing.paragraphIndex === note.paragraphIndex &&
            existing.selectedText === note.selectedText && existing.noteText === note.noteText);
          if (!duplicated) {
            note.id = `${Date.now()}_note_${snapshot.notes.length}`;
            note.syncId = '';
            note.updatedAt = Date.now();
            snapshot.notes.push(note);
          }
        }
      });
    }
    if (!restored && !settings) return 0;
    if (settings && document.settings !== undefined) {
      snapshot.settings = document.settings;
    }
    if (settings && document.dailyReading !== undefined) {
      snapshot.dailyReading = document.dailyReading;
    }
    if (settings && document.readingGoalMinutes > 0) {
      snapshot.readingGoalMinutes = document.readingGoalMinutes;
    }
    if (settings && document.bookshelfBackgroundOpacity >= 0.15 && document.bookshelfBackgroundOpacity <= 0.95) {
      snapshot.bookshelfBackgroundOpacity = document.bookshelfBackgroundOpacity;
    }
    if (settings && typeof document.bookshelfGridMode === 'boolean') {
      snapshot.bookshelfGridMode = document.bookshelfGridMode;
    }
    if (settings && document.bookshelfSortMode >= 0 && document.bookshelfSortMode <= 2) {
      snapshot.bookshelfSortMode = document.bookshelfSortMode;
    }
    if (settings && document.userName !== undefined && document.userName.trim().length > 0) {
      snapshot.userName = document.userName;
    }
    LibraryStore.normalizeSnapshot(snapshot);
    LibraryStore.commit(context, snapshot, 'restore');
    return restored;
  }

  private static readUriText(uri: string): string {
    return StorageIO.using<string>(uri, fs.OpenMode.READ_ONLY, (file: fs.File): string => {
      try {
        const size = fs.statSync(file.fd).size;
        if (size < 2 || size > BackupService.MAX_BYTES) throw new Error('文件为空或超过 64 MiB，请改用 WebDAV');
        const buffer = new ArrayBuffer(size);
        if (fs.readSync(file.fd, buffer) !== size) throw new Error('备份读取不完整');
        return DataCodec.text(new Uint8Array(buffer));
      } catch (e) {
        throw StorageIO.failure('无法读取备份，请检查文件和访问权限',e as Error);
      }
    });
  }

  private static copyBook(source: BookRecord): BookRecord {
    const book = new BookRecord();
    book.id = source.id;
    book.title = source.title;
    book.author = source.author;
    book.fileType = source.fileType;
    book.category = source.category;
    book.description = source.description;
    book.originalFilePath = source.originalFilePath;
    book.chapterFilePath = source.chapterFilePath;
    book.totalChapters = source.totalChapters;
    book.downloadKey = source.downloadKey ?? '';
    book.downloadComplete = source.downloadComplete ?? true;
    book.availableChapters = source.availableChapters ?? source.totalChapters;
    book.downloadRevision = source.downloadRevision ?? 0;
    book.currentChapterIndex = source.currentChapterIndex;
    book.currentPageIndex = source.currentPageIndex;
    book.scrollOffset = source.scrollOffset;
    if (source.position && Number.isSafeInteger(source.position.offset) && source.position.offset > 0) {
      book.position = new TextPosition();
      book.position.offset = source.position.offset;
    }
    book.pinnedAt = source.pinnedAt;
    book.finishedAt = source.finishedAt;
    book.createdAt = source.createdAt;
    book.updatedAt = source.updatedAt;
    return book;
  }

  private static copyBookmark(source: BookmarkRecord): BookmarkRecord {
    const bookmark = new BookmarkRecord();
    bookmark.id = source.id;
    bookmark.bookId = source.bookId;
    bookmark.chapterIndex = source.chapterIndex;
    bookmark.pageIndex = source.pageIndex;
    bookmark.scrollOffset = source.scrollOffset;
    bookmark.chapterTitle = source.chapterTitle;
    bookmark.summary = source.summary;
    bookmark.createdAt = source.createdAt;
    return bookmark;
  }

  private static copyNote(source: NoteRecord): NoteRecord {
    const note = new NoteRecord();
    note.id = source.id;
    note.bookId = source.bookId;
    note.chapterIndex = source.chapterIndex;
    note.paragraphIndex = source.paragraphIndex;
    note.selectedText = source.selectedText;
    note.noteText = source.noteText;
    note.replyTo = source.replyTo;
    note.color = source.color;
    note.textStartOffset = source.textStartOffset;
    note.textEndOffset = source.textEndOffset;
    note.createdAt = source.createdAt;
    note.updatedAt = source.updatedAt;
    return note;
  }

  private static dateName(): string {
    const date = new Date();
    const month = `${date.getMonth() + 1}`.padStart(2, '0');
    const day = `${date.getDate()}`.padStart(2, '0');
    return `${date.getFullYear()}-${month}-${day}`;
  }
}

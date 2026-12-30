import { StorageIO } from './StorageIO';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { ComicArchive } from '../parser/ComicArchive';
import { LibraryStore } from './LibraryStore';
import { DataCodec } from './DataCodec';
import { ShelfService } from './ShelfService';
import { BookRecord } from '../model/Models';

export class ComicSpace {
  source: string = '';
  bytes: number = 0;
  offline: number = 0;
  pages: number = 0;
}

class CachedPage {
  name: string = '';
  size: number = 0;
  time: number = 0;
}

export class ComicStorage {
  private static checks: Map<string,number> = new Map<string,number>();
  private static readonly BUDGET: number = 256 * 1024 * 1024;
  private cache: string;
  private saved: string;
  private context: common.UIAbilityContext;
  static readonly SOURCES: string[] = ['mangadex','pixiv','xkcd','komga','kavita'];
  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.cache = context.cacheDir + '/comic-pages';
    this.saved = context.filesDir + '/comic-offline';
  }

  private directory(source: string, offline: boolean): string {
    if (!ComicStorage.SOURCES.includes(source)) throw new Error('未知的漫画来源');
    if (offline && !['komga','pixiv'].includes(source)) throw new Error('此来源不支持离线保存');
    return (offline ? this.saved : this.cache) + '/' + source;
  }

  private file(source: string, key: string, offline: boolean): string {
    if (!key || key.length > 8192) throw new Error('页标识无效');
    return this.directory(source,offline) + '/' + DataCodec.digest(key) + '.img';
  }

  find(source: string, key: string, offline: boolean = false): string {
    const path = this.file(source,key,offline);
    try {
      if (!fs.accessSync(path)) return '';
      const stat = fs.lstatSync(path);
      if (!stat.isFile() || stat.size <= 16 || stat.size > ComicArchive.MAX_PAGE) return '';
      return path;
    } catch (e) {
      // Evicted cache entries can be downloaded again. Never replace an
      // explicit offline copy just because its metadata couldn't be read.
      if (offline) throw StorageIO.failure('无法读取离线漫画', e as Error);
      return '';
    }
  }

  async put(source: string,key: string,data: Uint8Array,offline: boolean = false): Promise<string> {
    if (!ComicArchive.checkImage(data) || data.length > ComicArchive.MAX_PAGE) throw new Error('站点未返回有效图片');
    const dir = this.directory(source,offline);
    const file = this.file(source,key,offline);
    LibraryStore.ensureDirectory(dir);
    ComicArchive.space(dir,data.length);
    const temp = file + '.' + LibraryStore.unique('temporary');
    try {
      const mode = fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC;
      await StorageIO.usingAsync<void>(temp, mode, async (f: fs.File): Promise<void> => {
        const b = data.buffer.slice(data.byteOffset,data.byteOffset+data.length);
        if ((await fs.write(f.fd,b)) !== data.length) throw new Error('图片保存不完整');
        await fs.fsync(f.fd);
      });
      await ComicArchive.dimensions(temp);
      fs.renameSync(temp,file);
      if (!offline) this.prune(file,data.length);
      return file;
    } catch (e) {
      StorageIO.discardTemporary(temp);
      throw StorageIO.failure('漫画图片写入失败，请检查存储空间', e as Error);
    }
  }

  // Never count or evict an explicit offline copy or an imported book.
  private prune(current: string,bytes: number): void {
    const pending = (ComicStorage.checks.get(this.cache) ?? ComicStorage.BUDGET) + bytes;
    if (pending < 4 * 1024 * 1024) { ComicStorage.checks.set(this.cache,pending); return; }
    ComicStorage.checks.set(this.cache,0);
    const all: CachedPage[] = [];
    let total = 0;
    for (const site of ComicStorage.SOURCES) {
      const root = this.directory(site,false);
      try {
        if (!fs.accessSync(root) || fs.lstatSync(root).isSymbolicLink()) continue;
        for (const file of fs.listFileSync(root)) {
          if (!/^[0-9a-f]{64}\.img$/.test(file)) continue;
          const info = new CachedPage();
          info.name = root + '/' + file;
          const stat = fs.lstatSync(info.name);
          if (!stat.isFile()) continue;
          info.size = stat.size;
          info.time = stat.mtime;
          total += info.size;
          if (current !== info.name) all.push(info);
        }
      } catch (_) { /* another reader may have just cleared this directory */ }
    }
    if (total <= ComicStorage.BUDGET) return;
    all.sort((a: CachedPage,b: CachedPage): number => a.time - b.time);
    for (const info of all) {
      if (total < ComicStorage.BUDGET * 0.9) return;
      try { fs.unlinkSync(info.name); total -= info.size; } catch (_) { /* clean up on next pass */ }
    }
  }

  private static sum(path: string,level: number = 0): number {
    try {
      const entry = fs.lstatSync(path);
      if (entry.isSymbolicLink()) return 0;
      if (!entry.isDirectory()) return entry.size;
      if (level >= 12) return 0;
      let total = 0;
      for (const name of fs.listFileSync(path)) total += ComicStorage.sum(path + '/' + name,level+1);
      return total;
    } catch (_) { return 0; }
  }

  space(): ComicSpace[] {
    const out: ComicSpace[] = [];
    const local = new ComicSpace();
    local.source = 'local';
    const books = LibraryStore.load(this.context).books.filter((b: BookRecord): boolean =>
      ShelfService.comic(b) && b.fileType !== 'remote-manga');
    for (const b of books) {
      if (!/^[A-Za-z0-9_-]+$/.test(b.id)) continue;
      local.bytes += ComicStorage.sum(LibraryStore.rootDir(this.context) + '/books/' + b.id);
      local.pages += b.totalChapters;
    }
    out.push(local);
    for (const source of ComicStorage.SOURCES) {
      const row = new ComicSpace();
      row.source = source;
      row.bytes = ComicStorage.sum(this.cache + '/' + source);
      row.offline = ComicStorage.sum(this.saved + '/' + source);
      if (row.bytes || row.offline) out.push(row);
    }
    return out;
  }

  clear(source: string): number {
    const path = this.directory(source,false);
    const before = ComicStorage.sum(path);
    if (StorageIO.exists(path)) LibraryStore.deleteRecursively(path);
    return Math.max(0,before-ComicStorage.sum(path));
  }

  removeSaved(source: string,key: string): void {
    const path = this.file(source,key,true);
    StorageIO.remove(path);
  }
}

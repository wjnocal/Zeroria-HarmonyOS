import { OnlineBookResult } from '../model/Models';
import { SimpleHtml } from './SimpleHtml';

export class FanqieDetail {
  bookId: string = '';
  bookName: string = '';
  author: string = '';
  intro: string = '';
  chapterTotal: number = 0;
  coverUrl: string = '';
  lastChapterTitle: string = '';
}

export class FanqieCatalogChapter {
  bookId: string = '';
  title: string = '';
  url: string = '';
}

export class FanqieCatalog {
  chapters: Array<FanqieCatalogChapter> = new Array<FanqieCatalogChapter>();
  locked: number = 0;
  frontMatter: number = 0;
}

export class FanqieSearchPage {
  results: Array<OnlineBookResult> = new Array<OnlineBookResult>();
  hasMore: boolean = false;
  nextOffset: number = 0;
}

interface FanqieApiEnvelope {
  code?: number;
  data?: Object;
}

interface FanqieDirectoryItem {
  itemId?: string;
  title?: string;
  realChapterOrder?: number;
  isChapterLock?: boolean | string | number;
  needPay?: number;
  isPreview?: boolean | string | number | null;
  isTrial?: boolean | string | number | null;
}

interface FanqieDirectoryData {
  allItemIds?: Array<string>;
  chapterListWithVolume?: Array<Array<FanqieDirectoryItem>>;
}

interface FanqiePageState {
  bookId?: string;
  bookName?: string;
  author?: string;
  abstract?: string;
  chapterTotal?: number | string;
  thumbUrl?: string;
  thumbUri?: string;
  lastChapterTitle?: string;
}

interface FanqieChapterData {
  itemId?: string;
  bookId?: string;
  title?: string;
  content?: string | null;
  chapterWordNumber?: number;
  isChapterLock?: boolean | string | number;
  needPay?: number;
  isPreview?: boolean | string | number | null;
  isTrial?: boolean | string | number | null;
}

interface FanqieReaderState {
  chapterData?: FanqieChapterData;
}

interface FanqieInitialState {
  page?: FanqiePageState;
  reader?: FanqieReaderState;
}

interface FanqieSearchBookRow {
  book_id?: string;
  book_name?: string;
  title?: string;
  author?: string;
  category?: string;
  last_chapter_title?: string;
}

interface FanqieSearchContainer {
  book_data?: FanqieSearchBookRow | Array<FanqieSearchBookRow>;
  book_id?: string;
  book_name?: string;
  title?: string;
  author?: string;
  category?: string;
  last_chapter_title?: string;
}

interface FanqieSearchData {
  ret_data?: Array<FanqieSearchContainer>;
  has_more?: boolean;
  offset?: number;
}

/** Native Fanqie public/SVIP web parser, PUA font decoder, and inline glyph restorer. */
export class FanqieNative {
  static readonly ID: string = 'fanqie';
  static readonly SITE: string = 'https://fanqienovel.com';
  static readonly PAGE: string = 'https://fanqienovel.com/page/';
  static readonly DIRECTORY: string = 'https://fanqienovel.com/api/reader/directory/detail?bookId=';
  static readonly READER: string = 'https://fanqienovel.com/reader/';
  static readonly SEARCH_HOST_FALLBACK: string = 'api-lf.fanqiesdk.com';
  private static readonly BOOK_PATTERN: RegExp =
    /^(?:https?:\/\/(?:www\.)?fanqienovel\.com\/page\/)?([0-9]{10,22})\/?(?:[?#].*)?$/i;
  private static readonly ID_PATTERN: RegExp = /^[0-9]{10,22}$/;
  private static readonly FRONT_MATTER_PATTERN: RegExp = /^(?:版权信息页?|书封页|封面|书名页)$/;
  private static readonly ASSET_PATTERN: RegExp = /\/novel-pic\/([0-9a-f]{32})(?:[~.?]|$)/i;

  // Transcribed from the public web font dc027189e0ba4cd, U+E3E8..U+E55B.
  // '_' denotes an unassigned position, not a literal underscore.
  private static readonly GLYPHS: string =
    'D在主特家军然表场4要只v和_6别还g现' +
    '儿岁__此象月3出战工相o男直失世F都平' +
    '文什VO将真T那当_会立些u是十张学气大' +
    '爱两命全后东性通被1它乐接而感车山公了常' +
    '以何可话先pi叫轻M士w着变尔快l个说少' +
    '色里安花远7难师放t报认面道S_克地度I' +
    '好机U民写把万同水新没书电吃像斯5为y白' +
    '几日教看但第加候作上拉住有法r事应位利你' +
    '声身国问马女他Y比父xAHNsX边美对所' +
    '金活回意到z从j知又内因点Q三定8Rb正' +
    '或夫向德听更_得告并本q过记L让打f人就' +
    '者去原满体做经K走如孩cG给使物_最笑部' +
    '_员等受k行一条果动光门头见往自解成处天' +
    '能于名其发总母的死手入路进心来h时力多开' +
    '已许d至由很界n小与Z想代么分生口再妈望' +
    '次西风种带J_实情才这_E我神格长觉间年' +
    '眼无不亲关结0友信下却重己老2音字m呢明' +
    '之前高PB目太e9起稜她也W用方子英每理' +
    '便四数期中C外样a海们任';

  static fromLink(value: string): OnlineBookResult | undefined {
    const trimmed = (value ?? '').trim();
    const match = FanqieNative.BOOK_PATTERN.exec(trimmed);
    if (match === null) {
      return undefined;
    }
    const result = new OnlineBookResult();
    result.sourceId = FanqieNative.ID;
    result.sourceName = '番茄小说';
    result.url = FanqieNative.PAGE + match[1];
    result.bookName = '番茄作品';
    return result;
  }

  static canonical(value: string): string {
    const result = FanqieNative.fromLink(value);
    if (result === undefined) {
      throw new Error('请使用番茄作品链接或书籍 ID');
    }
    return result.url;
  }

  static bookIdFromUrl(url: string): string {
    const canon = FanqieNative.canonical(url);
    return canon.substring(FanqieNative.PAGE.length);
  }

  static glyph(src: string): string | undefined {
    if (!src) {
      return undefined;
    }
    const match = FanqieNative.ASSET_PATTERN.exec(src);
    if (match === null) {
      return undefined;
    }
    switch (match[1].toLowerCase()) {
      case '17545bf43c11185ce69ebb516db74816': return '𡤫';
      case '09a2a4aa965fcc805cdc2f3cb3895267': return '𤝛';
      case 'aff291ed626f9d87a19cf4cccc602569': return '𤟹';
      case 'f0ee8ab796d23e59587ea3d912d833b4': return '𠺗';
      case 'f56414e4440d025413aafad8cfd9db90': return '〔矢及〕';
      case 'aad03521991526745dcdb15505655a0c':
      case 'bf56d0e83e5260d42e7d172e49bafd5c': return '兜';
      case '3679c9a80ef51363c44193863cba8fc1': return '𤜱';
      case 'b2c1bee281970ae0c4e7c3bb52d09831': return '𦩅';
      case '9e5ac554fd5329acdcc4c1afb1c409b7': return '𦪀';
      default: return undefined;
    }
  }

  static decodeUnicode(text: string): string {
    let out = '';
    for (let i = 0; i < text.length; i++) {
      let code = text.charCodeAt(i);
      if (code === 0xe82f) {
        out += '㳠';
        continue;
      }
      if (code >= 0xe000 && code <= 0xf8ff) {
        const index = code - 0xe3e8;
        if (index < 0 || index >= FanqieNative.GLYPHS.length || FanqieNative.GLYPHS.charAt(index) === '_') {
          throw new Error('番茄正文字体包含未知字符，未写入乱码');
        }
        out += FanqieNative.GLYPHS.charAt(index);
        continue;
      }
      if (code === 0xfffd || code === 0) {
        throw new Error('正文编码异常，未保存');
      }
      out += text.charAt(i);
    }
    return out;
  }

  /** Extract the embedded JSON object literal after window.__INITIAL_STATE__ = without running JS. */
  static extractInitialState(html: string): FanqieInitialState {
    const scriptRegex = /<script(?![^>]*\bsrc\s*=)[^>]*>([\s\S]*?)<\/script>/gi;
    let match: RegExpExecArray | null = scriptRegex.exec(html);
    let lastParseError = '';
    while (match !== null) {
      const js = match[1];
      const marker = /window\.__INITIAL_STATE__\s*=\s*/.exec(js);
      if (marker !== null) {
        const jsonSlice = FanqieNative.extractBalancedObject(js, marker.index + marker[0].length);
        if (jsonSlice.length > 0) {
          try {
            return FanqieNative.parseRelaxedJson(jsonSlice);
          } catch (error) {
            lastParseError = error instanceof Error ? error.message : String(error);
          }
        }
      }
      match = scriptRegex.exec(html);
    }
    // Fallback: scan full HTML in case the inline script contained a literal </script> or unusual tag attributes.
    const rawMarker = /window\.__INITIAL_STATE__\s*=\s*/.exec(html);
    if (rawMarker !== null) {
      const jsonSlice = FanqieNative.extractBalancedObject(html, rawMarker.index + rawMarker[0].length);
      if (jsonSlice.length > 0) {
        try {
          return FanqieNative.parseRelaxedJson(jsonSlice);
        } catch (error) {
          lastParseError = error instanceof Error ? error.message : String(error);
        }
      }
    }
    if (lastParseError.length > 0) {
      throw new Error(`番茄状态数据解析失败（${lastParseError}）`);
    }
    throw new Error('番茄网页没有返回作品数据，请稍后重试');
  }

  /** Allow JS-emitted undefined literals (accepted by Android JSONTokener) while staying pure JSON parsing. */
  private static parseRelaxedJson(jsonSlice: string): FanqieInitialState {
    try {
      return JSON.parse(jsonSlice) as FanqieInitialState;
    } catch (_) {
      const sanitized = FanqieNative.replaceJsUndefinedOutsideStrings(jsonSlice);
      return JSON.parse(sanitized) as FanqieInitialState;
    }
  }

  private static replaceJsUndefinedOutsideStrings(source: string): string {
    let out = '';
    let inString = false;
    let escaped = false;
    for (let i = 0; i < source.length; i++) {
      const ch = source.charAt(i);
      if (inString) {
        out += ch;
        if (escaped) {
          escaped = false;
        } else if (ch === '\\') {
          escaped = true;
        } else if (ch === '"') {
          inString = false;
        }
        continue;
      }
      if (ch === '"') {
        inString = true;
        out += ch;
        continue;
      }
      if (ch === 'u' && source.startsWith('undefined', i)) {
        const prev = i > 0 ? source.charAt(i - 1) : '';
        const next = i + 9 < source.length ? source.charAt(i + 9) : '';
        if (!/[A-Za-z0-9_$]/.test(prev) && !/[A-Za-z0-9_$]/.test(next)) {
          out += 'null';
          i += 8;
          continue;
        }
      }
      out += ch;
    }
    return out;
  }

  private static extractBalancedObject(source: string, startOffset: number): string {
    let start = startOffset;
    while (start < source.length && /\s/.test(source.charAt(start))) {
      start++;
    }
    if (start >= source.length || source.charAt(start) !== '{') {
      return '';
    }
    let depth = 0;
    let inString = false;
    let escaped = false;
    for (let i = start; i < source.length; i++) {
      const ch = source.charAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch === '\\') {
          escaped = true;
        } else if (ch === '"') {
          inString = false;
        }
        continue;
      }
      if (ch === '"') {
        inString = true;
      } else if (ch === '{') {
        depth++;
      } else if (ch === '}') {
        depth--;
        if (depth === 0) {
          return source.substring(start, i + 1);
        }
      }
    }
    return '';
  }

  static hasInitialState(html: string): boolean {
    return /window\.__INITIAL_STATE__\s*=\s*\{/.test(html);
  }

  static parseDetail(html: string, url: string): FanqieDetail {
    const state = FanqieNative.extractInitialState(html);
    const page = state.page;
    const bookId = page?.bookId ?? '';
    const bookName = (page?.bookName ?? '').trim();
    if (FanqieNative.PAGE + bookId !== FanqieNative.canonical(url) || bookName.length === 0) {
      throw new Error('番茄作品信息与链接不符');
    }
    const detail = new FanqieDetail();
    detail.bookId = bookId;
    detail.bookName = bookName;
    detail.author = (page?.author ?? '').trim();
    detail.intro = (page?.abstract ?? '').trim();
    detail.chapterTotal = Number(page?.chapterTotal ?? 0) || 0;
    detail.coverUrl = (page?.thumbUrl ?? page?.thumbUri ?? '').trim();
    detail.lastChapterTitle = (page?.lastChapterTitle ?? '').trim();
    return detail;
  }

  static parseSearchResponse(body: string): FanqieSearchPage {
    let root: FanqieApiEnvelope;
    try {
      root = JSON.parse(body) as FanqieApiEnvelope;
    } catch (_) {
      throw new Error('番茄搜索响应异常');
    }
    if (root.code !== 0 || root.data === undefined) {
      throw new Error('番茄接口暂不可用');
    }
    const data = root.data as FanqieSearchData;
    if (!Array.isArray(data.ret_data)) {
      throw new Error('搜索响应异常');
    }
    const output = new FanqieSearchPage();
    const seen = new Set<string>();
    const addRow = (row: FanqieSearchBookRow | undefined): void => {
      if (row === undefined) {
        return;
      }
      const base = FanqieNative.fromLink(row.book_id ?? '');
      if (base === undefined || seen.has(base.url)) {
        return;
      }
      const name = SimpleHtml.cleanText(row.book_name ?? row.title ?? '');
      if (name.length === 0) {
        return;
      }
      base.bookName = name;
      base.author = SimpleHtml.cleanText(row.author ?? '');
      base.category = (row.category ?? '').trim();
      base.latestChapter = (row.last_chapter_title ?? '').trim();
      seen.add(base.url);
      output.results.push(base);
    };
    for (let i = 0; i < data.ret_data.length; i++) {
      const entry = data.ret_data[i];
      if (entry === undefined || entry === null) {
        continue;
      }
      if (Array.isArray(entry.book_data)) {
        for (let j = 0; j < entry.book_data.length; j++) {
          addRow(entry.book_data[j]);
        }
      } else if (entry.book_data !== undefined) {
        addRow(entry.book_data);
      } else {
        addRow(entry as FanqieSearchBookRow);
      }
    }
    output.hasMore = data.has_more === true;
    output.nextOffset = Number(data.offset ?? 0) || 0;
    return output;
  }

  private static isRestricted(value: boolean | string | number | null | undefined): boolean {
    if (value === undefined || value === null) {
      return false;
    }
    const flag = String(value).trim().toLowerCase();
    return flag.length > 0 && flag !== 'false' && flag !== '0';
  }

  static isAvailable(item: FanqieDirectoryItem | FanqieChapterData): boolean {
    const locked = item.isChapterLock !== false;
    const needPay = item.needPay === undefined ? -1 : Number(item.needPay);
    return !locked && needPay === 0 &&
      !FanqieNative.isRestricted(item.isPreview) &&
      !FanqieNative.isRestricted(item.isTrial);
  }

  static parseCatalog(bookId: string, body: string, advertisedCount: number = 0): FanqieCatalog {
    let root: FanqieApiEnvelope;
    try {
      root = JSON.parse(body) as FanqieApiEnvelope;
    } catch (_) {
      throw new Error('未能读取番茄目录，请在官网确认登录状态后重试');
    }
    if (root.code !== 0 || root.data === undefined) {
      throw new Error('番茄接口暂不可用');
    }
    const directory = root.data as FanqieDirectoryData;
    const ids = directory.allItemIds;
    const volumes = directory.chapterListWithVolume;
    if (!Array.isArray(ids) || !Array.isArray(volumes)) {
      throw new Error('未能读取番茄目录，请在官网确认登录状态后重试');
    }
    if (advertisedCount > 0 && advertisedCount > ids.length) {
      throw new Error('番茄目录少于作品标注的章数，请刷新重试');
    }
    const seen = new Set<string>();
    const result = new FanqieCatalog();
    for (let i = 0; i < volumes.length; i++) {
      const volume = volumes[i];
      if (!Array.isArray(volume)) {
        continue;
      }
      for (let j = 0; j < volume.length; j++) {
        const item = volume[j];
        const id = item?.itemId ?? '';
        const title = (item?.title ?? '').trim();
        const orderBad = item?.realChapterOrder !== undefined && Number(item.realChapterOrder) !== seen.size + 1;
        if (title.length === 0 || !FanqieNative.ID_PATTERN.test(id) || orderBad ||
          id !== ids[seen.size] || seen.has(id)) {
          throw new Error('番茄目录重复、乱序或缺章，请刷新重试');
        }
        seen.add(id);
        if (!FanqieNative.isAvailable(item)) {
          result.locked++;
        } else if (result.chapters.length === 0 && FanqieNative.FRONT_MATTER_PATTERN.test(title)) {
          result.frontMatter++;
        } else {
          const ref = new FanqieCatalogChapter();
          ref.bookId = bookId;
          ref.url = FanqieNative.READER + id;
          ref.title = title;
          result.chapters.push(ref);
        }
      }
    }
    if (seen.size !== ids.length) {
      throw new Error('番茄目录不完整，请重试');
    }
    if (result.chapters.length === 0) {
      throw new Error('当前没有可读章节，请在番茄官网确认阅读权限');
    }
    return result;
  }

  static parseChapterHtml(html: string, expectedUrl: string, expectedBookId: string,
    expectedTitle: string, hasSession: boolean): string {
    if (html.trim().length === 0) {
      throw new Error('番茄返回空页面，请检查网络或重新登录');
    }
    if (/(?:verifycenter|TTGCaptcha|byted_acrawler|安全验证|请完成验证|captcha_verify)/i.test(html) &&
      !FanqieNative.hasInitialState(html)) {
      throw new Error('番茄触发网页安全验证，请先在内置浏览器打开番茄官网通过验证后重试');
    }
    let state: FanqieInitialState;
    try {
      state = FanqieNative.extractInitialState(html);
    } catch (error) {
      const titleMatch = /<title[^>]*>([\s\S]*?)<\/title>/i.exec(html);
      const pageTitle = titleMatch !== null ? SimpleHtml.cleanText(titleMatch[1]).slice(0, 32) : '';
      const reason = error instanceof Error && error.message.indexOf('状态数据解析失败') >= 0 ?
        error.message : (pageTitle.length > 0 ? `页面标题：${pageTitle}` : '页面无初始章节数据');
      throw new Error(`番茄未返回有效章节（${reason}），请在官网确认阅读权限后重试`);
    }
    const chapter = state.reader?.chapterData;
    if (chapter === undefined) {
      const readerKeys = state.reader !== undefined ? Object.keys(state.reader).slice(0, 6).join(',') : '无reader';
      throw new Error(`番茄未返回有效章节（${readerKeys}），请在官网确认阅读权限后重试`);
    }
    const itemId = chapter.itemId ?? '';
    const bookId = chapter.bookId ?? '';
    const chapterTitle = (chapter.title ?? '').trim();
    if (FanqieNative.READER + itemId !== expectedUrl ||
      (expectedBookId.length > 0 && bookId !== expectedBookId) ||
      chapterTitle !== expectedTitle.trim()) {
      throw new Error('番茄返回了不同章节，请刷新目录：' + expectedTitle);
    }
    if (!FanqieNative.isAvailable(chapter)) {
      throw new Error('章节已锁定或仅供试读：' + expectedTitle +
        (hasSession ? '，请确认番茄登录状态和阅读权限' : ''));
    }
    const rawContent = typeof chapter.content === 'string' ? chapter.content : '';
    const cleanedHtml = rawContent
      .replace(/<(script|style|noscript)\b[^>]*>[\s\S]*?<\/\1>/gi, '')
      .replace(/<img\b[^>]*>/gi, (tag: string): string => {
        const srcMatch = /\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i.exec(tag);
        const src = srcMatch !== null ? (srcMatch[1] ?? srcMatch[2] ?? srcMatch[3] ?? '') : '';
        const replacement = FanqieNative.glyph(src);
        return replacement !== undefined ? replacement : '';
      })
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<\/(?:p|div|section|h1|h2|h3|li|blockquote)\s*>/gi, '\n')
      .replace(/<[^>]*>/g, '');
    const decodedEntities = SimpleHtml.decodeEntities(cleanedHtml);
    let body = FanqieNative.decodeUnicode(decodedEntities)
      .replace(/\u00a0/g, ' ')
      .replace(/[\t \r]*\n[\s\u3000]*/g, '\n\n')
      .trim();
    const words = Number(chapter.chapterWordNumber ?? 0) || 0;
    let length = body.replace(/[\s\u3000]/g, '').length;
    if (words > 0 && length === words + 3 && body.endsWith('\n\n...')) {
      body = body.substring(0, body.length - 5).trim();
      length -= 3;
    }
    if (length === 0 || (words > 0 && length + Math.max(8, Math.floor(words / 10)) < words) ||
      body.indexOf('打开番茄小说APP') >= 0 || body.indexOf('本章未完，请点击下一页') >= 0) {
      throw new Error('正文为空或疑似截断，未保存：' + expectedTitle);
    }
    return body;
  }
}

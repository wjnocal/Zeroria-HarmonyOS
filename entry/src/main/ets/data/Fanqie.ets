import { asset } from '@kit.AssetStoreKit'
import { util } from '@kit.ArkTS'
import { BusinessError } from '@kit.BasicServicesKit'
import { OnlineBookResult } from '../model/Models'
import { SimpleHtml } from './SimpleHtml'

export class FanqieConfig {
  endpoint: string = ''
  token: string = ''
  search: boolean = false
}

interface ChapterPayload {
  content?: string
  preview?: boolean
  is_preview?: boolean
}

interface ChapterReply {
  data?: Record<string, ChapterPayload>
}

interface SearchEntry {
  book_id: string
  book_name: string
  author?: string
  latest_chapter?: string
}

interface SearchReply {
  items: SearchEntry[]
}

export class Fanqie {
  private static key(): asset.AssetMap {
    const map: asset.AssetMap = new Map()
    map.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto('novelreader.fanqie.v1'))
    return map
  }

  static load(): FanqieConfig {
    const query = Fanqie.key()
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
    try {
      const bytes = asset.querySync(query)[0].get(asset.Tag.SECRET) as Uint8Array
      return JSON.parse(util.TextDecoder.create('utf-8').decodeWithStream(bytes)) as FanqieConfig
    } catch (_) {
      return new FanqieConfig()
    }
  }

  static validate(config: FanqieConfig): void {
    if (!config.endpoint) throw new Error('请先在「我的 → 番茄小说」配置正文接口')
    if (!/^https:\/\/[A-Za-z0-9.-]+(?::\d{1,5})?(?:\/[A-Za-z0-9._~-]+)*\/?$/.test(config.endpoint) ||
        config.endpoint.includes('..') || config.endpoint.length > 500) {
      throw new Error('请输入 HTTPS 服务根地址，不要包含账号、查询参数或片段')
    }
    if (config.token.length > 1000 || /[^\x21-\x7e]/.test(config.token)) {
      throw new Error('令牌不能含空格、换行等字符，最长 1000 位')
    }
  }

  static save(config: FanqieConfig): void {
    Fanqie.validate(config)
    const entry = Fanqie.key()
    entry.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(JSON.stringify(config)))
    entry.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED)
    entry.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
    asset.addSync(entry)
  }

  static clear(): void {
    try { asset.removeSync(Fanqie.key()) } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw new Error('清除配置失败')
    }
  }

  static bookUrl(value: string): string {
    const match = /^https?:\/\/(?:www\.)?fanqienovel\.com\/page\/(\d{1,22})\/?(?:[?#].*)?$/i.exec(value)
    if (!match) throw new Error('请粘贴番茄作品详情页链接，例如 https://fanqienovel.com/page/作品ID')
    return 'https://fanqienovel.com/page/' + match[1]
  }

  static chapterId(value: string): string {
    const match = /^https:\/\/fanqienovel\.com\/reader\/(\d{1,22})\/?(?:[?#].*)?$/.exec(value)
    if (!match) throw new Error('没有识别出番茄章节编号')
    return match[1]
  }

  static text(body: string, id: string): string {
    let reply: ChapterReply
    try { reply = JSON.parse(body) as ChapterReply } catch (_) { throw new Error('正文接口未返回 JSON') }
    const row = reply?.data?.[id] ?? (JSON.parse(body) as Record<string, ChapterPayload>)?.[id]
    if (!row || typeof row.content !== 'string') throw new Error('响应中没有对应章节的正文，请检查接口格式')
    const content = SimpleHtml.cleanText(row.content.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi,'')
      .replace(/<br\s*\/?>|<\/(?:p|div)>/gi,'\n').replace(/<[^>]*>/g,''))
    if (!content || row.preview || row.is_preview || /[\uE000-\uF8FF]|会员登录后，可在网页畅读全文|下载APP阅读全文/.test(content)) {
      throw new Error('接口返回了空白、试读或不可读内容，未写入书架')
    }
    return content
  }

  static results(body: string): OnlineBookResult[] {
    const reply = JSON.parse(body) as SearchReply
    if (!Array.isArray(reply?.items)) throw new Error('不支持的搜索接口格式')
    const books: OnlineBookResult[] = []
    for (const item of reply.items.slice(0, 100)) {
      if (typeof item?.book_id !== 'string' || !/^\d{1,22}$/.test(item.book_id) ||
          typeof item.book_name !== 'string' || !item.book_name.trim()) continue
      const result = new OnlineBookResult()
      result.sourceId = 'fanqie'
      result.sourceName = '番茄小说'
      result.bookName = item.book_name.trim()
      result.author = typeof item.author === 'string' ? item.author : ''
      result.latestChapter = typeof item.latest_chapter === 'string' ? item.latest_chapter : ''
      result.url = 'https://fanqienovel.com/page/' + item.book_id
      books.push(result)
    }
    return books
  }
}

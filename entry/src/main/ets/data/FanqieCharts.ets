import { http } from '@kit.NetworkKit'
import { util } from '@kit.ArkTS'

export class RankBook {
  id: string = ''
  title: string = ''
  author: string = ''
  intro: string = ''
  category: string = ''
  words: string = ''
  votes: string = ''
  rank: number = 0
  cover?: string
}

export interface FqCategory {
  id: string
  name: string
}

interface RawBook {
  bookId: string
  bookName: string
  author: string
  abstract: string
  category: string
  thumbUri: string
  wordNumber: string
  read_count: string
  currentPos: number
  pos_category_id?: number
  curent_category_id?: number
}

interface HomeData {
  boyList: RawBook[]
  girlList: RawBook[]
}

interface Categories {
  male: FqCategory[]
  female: FqCategory[]
}

interface RankData {
  book_list: RawBook[]
  total_num: number
  rankCategoryTypeList: Categories
}

interface SiteData {
  home: HomeData
  rank: RankData
}

export class FqPage {
  books: RankBook[] = []
  categories: FqCategory[] = []
  partial: boolean = false
  time: number = Date.now()
}

export const FQ_SITE = 'https://fanqienovel.com'
export function rankPath(female: boolean, fresh: boolean, category: string): string {
  if (!/^[0-9]{1,9}$/.test(category)) throw new Error('无效分类')
  return '/rank/' + (female ? '0' : '1') + (fresh ? '_1_' : '_2_') + category
}

function clean(s: string): string {
  return !s || s === 'null' || /[\uE000-\uF8FF\uFFFD]/.test(s) ? '' : s.trim()
}

function amount(raw: string, unit: string): string {
  const n = Number(raw)
  return n > 0 ? (n >= 10000 ? (n/10000).toFixed(1)+'万' : String(n)) + unit : ''
}

export function parseChart(html: string, female: boolean, category?: FqCategory): FqPage {
  const marker = 'window.__INITIAL_STATE__='
  const start = html.indexOf(marker)
  const end = html.indexOf('</script>', start)
  const last = html.lastIndexOf('};',end)
  if (start < 0 || end < 0 || last <= start) throw new Error('没有榜单数据')
  const data = JSON.parse(html.slice(start + marker.length,last + 1)) as SiteData
  const rows = category ? data.rank.book_list : (female ? data.home.girlList : data.home.boyList)
  const page = new FqPage()
  if (category) {
    const all = data.rank.rankCategoryTypeList
    page.categories = (female ? all.female : all.male).filter((item:FqCategory)=>/^[0-9]{1,9}$/.test(item.id) && !!item.name)
  }
  if (!rows.length && (!category || data.rank.total_num > 0)) throw new Error('榜单暂不可用')
  const seen = new Set<string>()
  for (let i=0; i<rows.length; i++) {
    const row = rows[i]
    if (typeof row.bookId !== 'string' || !/^\d{10,22}$/.test(row.bookId) || seen.has(row.bookId)) throw new Error('无效作品')
    seen.add(row.bookId)
    if (category && (String(row.pos_category_id ?? row.curent_category_id) !== category.id || row.currentPos !== i+1)) {
      throw new Error('榜单与当前分类不一致')
    }
    const book = new RankBook()
    book.id = row.bookId
    book.title = clean(row.bookName)
    book.author = clean(row.author)
    book.intro = clean(row.abstract)
    book.category = category ? category.name : clean(row.category)
    book.words = amount(row.wordNumber,'字')
    book.votes = amount(row.read_count,' 在读')
    book.rank = i+1
    book.cover = /^https:\/\/[a-z0-9.-]+\.(byteimg|fqnovelpic)\.com\//i.test(row.thumbUri) ? row.thumbUri : ''
    page.books.push(book)
  }
  return page
}

function textOf(html: string, pattern: RegExp): string {
  const match = pattern.exec(html)
  if (!match) return ''
  return clean(match[1].replace(/<\/p>/g,'\n').replace(/<[^>]*>/g,'').replace(/&nbsp;/g,' ')
    .replace(/&quot;/g,'"').replace(/&lt;/g,'<').replace(/&gt;/g,'>').replace(/&amp;/g,'&'))
}

export function fillDetail(book: RankBook, html: string): void {
  book.title = textOf(html, /<h1[^>]*>([\s\S]*?)<\/h1>/)
  book.author = textOf(html, /class="author-name-text"[^>]*>([\s\S]*?)<\//)
  book.intro = textOf(html, /class="page-abstract-content"[^>]*>([\s\S]*?)<\/div>/)
}

async function readPage(path: string): Promise<string> {
  const request = http.createHttp()
  const options: http.HttpRequestOptions = {
    method:http.RequestMethod.GET, usingCache:false, header:{'User-Agent':'NovelReader/4.000'},
    maxRedirects:0, connectTimeout:6000, readTimeout:11000
  }
  try {
    if (!path.startsWith('/page/')) {
      options.maxLimit = 1500000
      options.expectDataType = http.HttpDataType.STRING
      const response = await request.request(FQ_SITE+path,options)
      if (response.responseCode !== 200) throw new Error('官网暂不可用')
      return response.result as string
    }
    // The directory can be several MB. Only read the public metadata above it.
    const bytes = new Uint8Array(65536)
    let length = 0
    await new Promise<void>((resolve,reject)=>{
      request.on('dataReceive',(chunk:ArrayBuffer)=>{
        const count = Math.min(bytes.length-length,chunk.byteLength)
        bytes.set(new Uint8Array(chunk,0,count),length)
        length += count
        if (length === bytes.length) resolve()
      })
      request.on('dataEnd',()=>resolve())
      request.requestInStream(FQ_SITE+path,options).then((status:number)=>{
        if (status !== 200) reject(new Error('作品页暂不可用'))
      }).catch((error:Error)=>reject(error))
    })
    return util.TextDecoder.create('utf-8').decodeWithStream(bytes.subarray(0,length))
  } finally { request.destroy() }
}

export async function fetchChart(female: boolean, fresh: boolean, valid: ()=>boolean, category?: FqCategory): Promise<FqPage> {
  const path = category ? rankPath(female,fresh,category.id) : '/'
  const page = parseChart(await readPage(path),female,category)
  let next = 0
  const worker = async (): Promise<void> => {
    while (valid() && next < page.books.length) {
      const book = page.books[next++]
      if (book.title && book.author) continue
      try { fillDetail(book,await readPage('/page/'+book.id)) } catch (_) { book.title = '' }
    }
  }
  await Promise.all([worker(),worker(),worker(),worker()])
  const complete = page.books.filter((book:RankBook)=>!!book.title)
  if (page.books.length > 0 && !complete.length) throw new Error('没有作品详情')
  page.partial = page.books.length !== complete.length
  page.books = complete
  return page
}

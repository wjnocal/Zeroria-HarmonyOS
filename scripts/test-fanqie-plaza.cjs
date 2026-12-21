// node scripts/test-fanqie-plaza.cjs; add NR_FANQIE_LIVE=1 for public page checks.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const {execFileSync} = require('node:child_process')
const ts = require(process.env.TYPESCRIPT_PATH || '/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript')
const source = fs.readFileSync('entry/src/main/ets/data/FanqieCharts.ets','utf8')
const js = ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2020}}).outputText
const charts = {}
require('node:vm').runInNewContext(js,{exports:charts,require:()=>({})})
const male = {id:'1140',name:'东方仙侠'}
const female = {id:'749',name:'青春甜宠'}
const book = {bookId:'7077516958534470656',currentPos:1,bookName:'凡骨',pos_category_id:1140,author:'壹\ue04a'}
const fixture = 'window.__INITIAL_STATE__='+JSON.stringify({rank:{book_list:[book],rankCategoryTypeList:{male:[male],female:[female]}}})+';</script>'
assert.equal(charts.rankPath(false,false,male.id),'/rank/1_2_1140')
assert.equal(charts.rankPath(true,true,female.id),'/rank/0_1_749')
assert.throws(()=>charts.rankPath(true,true,'../'))
const result = charts.parseChart(fixture,false,male).books[0]
assert.equal(result.id,book.bookId)
assert.equal(result.author,'')
assert.throws(()=>charts.parseChart(fixture,true,female))
assert.throws(()=>charts.parseChart(fixture.replace('currentPos":1','currentPos":2'),false,male))
charts.fillDetail(result,'<h1>凡骨</h1><span class="author-name-text">壹更大师</span>')
assert.equal(result.author,'壹更大师')
console.log('解析与分类校验通过')
if (process.env.NR_FANQIE_LIVE==='1') {
  function get(path) {
    return execFileSync('curl',['--max-time','15','-fsS','-A','NovelReader/4.000',charts.FQ_SITE+path],
      {encoding:'utf8',maxBuffer:16*1024*1024})
  }
  const home = get('/')
  for(const isFemale of [false,true]){
    const picks = charts.parseChart(home,isFemale)
    assert(picks.books.length>=3 && picks.books[0].cover)
    const cat = isFemale ? female : male
    for (const fresh of [false,true]){
      const path = charts.rankPath(isFemale,fresh,cat.id)
      const page = charts.parseChart(get(path),isFemale,cat)
      assert(page.categories.length>10)
      const first = page.books[0]
      charts.fillDetail(first,get('/page/'+first.id).slice(0,65536))
      assert(first.title && first.author && first.cover && first.votes)
      console.log(path,picks.books.length,page.categories.length,page.books.length,first.title,first.author)
    }
  }
}

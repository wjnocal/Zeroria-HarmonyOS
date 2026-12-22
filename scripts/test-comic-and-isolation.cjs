/* Verifies EPUB comic parsing, cover extraction, path traversal safety, avatar metadata, and old-book version isolation. */
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const http = require('node:http');
const crypto = require('node:crypto');
const vm = require('node:vm');
const assert = require('node:assert/strict');

const candidates = [process.env.TYPESCRIPT_PATH, 'typescript'];
let ts;
for (const candidate of candidates.filter(Boolean)) {
  try { ts = require(candidate); break; } catch (_) {}
}
if (!ts) throw new Error('Set TYPESCRIPT_PATH to your TypeScript installation.');

const coreFs = {
  OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4, READ_ONLY: 8 },
  accessSync: (file) => fs.existsSync(file),
  mkdirSync: (file, recursive) => fs.mkdirSync(file, { recursive }),
  readTextSync: (file) => fs.readFileSync(file, 'utf8'),
  openSync: (file, mode) => ({ fd: fs.openSync(file, mode & 8 ? 'r' : 'w') }),
  closeSync: (file) => fs.closeSync(typeof file === 'number' ? file : file.fd),
  writeSync: (fd, value) => fs.writeSync(fd, typeof value === 'string' ? value : Buffer.from(value)),
  readSync: (fd, value) => fs.readSync(fd, Buffer.from(value), 0, value.byteLength, null),
  renameSync: fs.renameSync,
  copyFileSync: fs.copyFileSync,
  listFileSync: fs.readdirSync,
  unlinkSync: fs.unlinkSync,
  rmdirSync: fs.rmdirSync,
  statSync: (file) => {
    const stat = fs.statSync(file);
    return { size: stat.size, mtime: stat.mtimeMs / 1000, isDirectory: () => stat.isDirectory() };
  }
};
const storage = new Map();
global.AppStorage = { get: (k) => storage.get(k), setOrCreate: (k, v) => storage.set(k, v) };
const mockPrefs = new Map();
const kits = {
  '@kit.AssetStoreKit': {
    asset: {
      Tag: { ALIAS: 1, SECRET: 2, RETURN_TYPE: 3, ACCESSIBILITY: 4, CONFLICT_RESOLUTION: 5 },
      ReturnType: { ALL: 0 }, Accessibility: { DEVICE_FIRST_UNLOCKED: 1 }, ConflictResolution: { OVERWRITE: 0 },
      querySync: () => [], addSync: () => {}, removeSync: () => {}
    }
  },
  '@kit.AbilityKit': {},
  '@kit.BasicServicesKit': { zlib: { decompressFile: async () => {} } },
  '@kit.ArkData': {
    preferences: {
      getPreferencesSync: (_ctx, opts) => {
        const name = (opts && opts.name) || 'default';
        if (!mockPrefs.has(name)) mockPrefs.set(name, new Map());
        const map = mockPrefs.get(name);
        return { getSync: (k, d) => (map.has(k) ? map.get(k) : d), putSync: (k, v) => map.set(k, v), flush: () => {} };
      }
    }
  },
  '@kit.ArkWeb': { webview: { WebCookieManager: { fetchCookieSync: () => '', saveCookieAsync: async () => {} } } },
  '@kit.ArkTS': {
    util: {
      TextDecoder: { create: (encoding) => ({ decodeToString: (bytes) => new TextDecoder(encoding).decode(bytes) }) },
      TextEncoder: class { encodeInto(v) { return new TextEncoder().encode(v); } }
    }
  },
  '@kit.CoreFileKit': {
    fileIo: coreFs,
    hash: { hash: async (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex') }
  },
  '@kit.NetworkKit': {
    http: {
      RequestMethod: { GET: 'GET', POST: 'POST' },
      HttpDataType: { ARRAY_BUFFER: 1 },
      createHttp: () => {
        let active;
        return {
          request: (url, options) => new Promise((resolve, reject) => {
            active = http.request(url, { method: options.method, headers: options.header }, (response) => {
              const chunks = [];
              response.on('data', (c) => chunks.push(c));
              response.on('end', () => {
                const bytes = Buffer.concat(chunks);
                resolve({ responseCode: response.statusCode, header: response.headers,
                  result: bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) });
              });
              response.on('error', reject);
            });
            active.on('error', reject);
            active.end(options.extraData);
          }),
          destroy: () => active?.destroy()
        };
      }
    }
  }
};

const cache = new Map();
function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : `${file}.ets`);
  if (cache.has(file)) return cache.get(file).exports;
  const mod = { exports: {} };
  cache.set(file, mod);
  const output = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const localRequire = (id) => id.startsWith('.') ? load(path.resolve(path.dirname(file), id)) : (kits[id] ?? require(id));
  vm.runInThisContext(`(function(require,module,exports){${output}\n})`, { filename: file })(localRequire, mod, mod.exports);
  return mod.exports;
}

const root = path.resolve(__dirname, '..');
const { EpubParser } = load(path.join(root, 'entry/src/main/ets/parser/EpubParser'));
const { LibraryStore } = load(path.join(root, 'entry/src/main/ets/data/LibraryStore'));
const { OnlineBookService } = load(path.join(root, 'entry/src/main/ets/data/OnlineBookService'));
const { BookRecord, ChapterRecord } = load(path.join(root, 'entry/src/main/ets/model/Models'));

let passed = 0;
async function test(name, fn) {
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'zeroria-b2-'));
  try {
    await fn(temp);
    passed++;
    console.log(`PASS ${name}`);
  } finally {
    fs.rmSync(temp, { recursive: true, force: true });
  }
}

(async () => {
  await test('EPUB comic detection, media extraction, cover and path traversal guard', async (temp) => {
    const extract = path.join(temp, 'extract');
    const media = path.join(temp, 'media');
    fs.mkdirSync(path.join(extract, 'META-INF'), { recursive: true });
    fs.mkdirSync(path.join(extract, 'OEBPS/Text'), { recursive: true });
    fs.mkdirSync(path.join(extract, 'OEBPS/Images'), { recursive: true });
    fs.writeFileSync(path.join(extract, 'META-INF/container.xml'),
      '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>');
    fs.writeFileSync(path.join(extract, 'OEBPS/Images/cover.jpg'), Buffer.from([0xFF, 0xD8, 0xFF, 0xE0, 1, 2]));
    fs.writeFileSync(path.join(extract, 'OEBPS/Images/p1.png'), Buffer.from([0x89, 0x50, 0x4E, 0x47, 1, 2]));
    fs.writeFileSync(path.join(extract, 'OEBPS/Images/p2.webp'), Buffer.from('RIFF1234WEBP'));
    fs.writeFileSync(path.join(extract, 'OEBPS/Text/page1.xhtml'),
      '<html><body><img src="../Images/p1.png"/><img src="../../../../etc/passwd.png"/></body></html>');
    fs.writeFileSync(path.join(extract, 'OEBPS/Text/page2.xhtml'),
      '<html><body><svg><image xlink:href="../Images/p2.webp"/></svg></body></html>');
    fs.writeFileSync(path.join(extract, 'OEBPS/content.opf'), `<package>
      <metadata><dc:title>测试漫画</dc:title><dc:creator>画师甲</dc:creator><meta name="cover" content="cov"/></metadata>
      <manifest>
        <item id="cov" href="Images/cover.jpg" media-type="image/jpeg"/>
        <item id="s1" href="Text/page1.xhtml" media-type="application/xhtml+xml"/>
        <item id="s2" href="Text/page2.xhtml" media-type="application/xhtml+xml"/>
      </manifest>
      <spine><itemref idref="s1"/><itemref idref="s2"/></spine>
    </package>`);
    const parsed = EpubParser.parseExtractedDirectory(extract, 'fallback.epub', media);
    assert.equal(parsed.fileType, 'epub-comic');
    assert.equal(parsed.title, '测试漫画');
    assert.equal(parsed.chapters.length, 2);
    assert.ok(parsed.chapters[0].content.startsWith(`image:${media}/page_0001.png`));
    assert.ok(parsed.chapters[1].content.startsWith(`image:${media}/page_0002.webp`));
    assert.ok(fs.existsSync(parsed.coverPath));
    assert.ok(fs.existsSync(parsed.chapters[0].content.slice(6)));
    assert.ok(fs.existsSync(parsed.chapters[1].content.slice(6)));
  });

  await test('Regular text EPUB with single cover illustration stays prose epub', async (temp) => {
    const extract = path.join(temp, 'extract');
    const media = path.join(temp, 'media');
    fs.mkdirSync(path.join(extract, 'META-INF'), { recursive: true });
    fs.mkdirSync(path.join(extract, 'OEBPS'), { recursive: true });
    fs.writeFileSync(path.join(extract, 'META-INF/container.xml'),
      '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>');
    fs.writeFileSync(path.join(extract, 'OEBPS/cover.jpg'), Buffer.from([0xFF, 0xD8, 0xFF, 0xE0, 3, 4]));
    fs.writeFileSync(path.join(extract, 'OEBPS/ch1.xhtml'),
      `<html><body><h1>第一章</h1><img src="cover.jpg"/><p>${'长正文内容。'.repeat(60)}</p></body></html>`);
    fs.writeFileSync(path.join(extract, 'OEBPS/content.opf'), `<package>
      <metadata><dc:title>普通小说</dc:title><dc:creator>作者乙</dc:creator></metadata>
      <manifest>
        <item id="cov" href="cover.jpg" media-type="image/jpeg" properties="cover-image"/>
        <item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
      </manifest>
      <spine><itemref idref="c1"/></spine>
    </package>`);
    const parsed = EpubParser.parseExtractedDirectory(extract, 'novel.epub', media);
    assert.equal(parsed.fileType, 'epub');
    assert.equal(parsed.chapters.length, 1);
    assert.ok(!parsed.chapters[0].content.startsWith('image:'));
    assert.ok(fs.existsSync(parsed.coverPath));
  });

  await test('Old-book version isolation keeps local and different-source books intact', async (temp) => {
    const server = http.createServer((req, res) => {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      if (req.url === '/book') {
        return res.end('<h1>同题小说</h1><meta property="og:novel:author" content="同作者"><div id="toc"><a href="/c1">第一章</a></div>');
      }
      return res.end('<div id="body">来源B正文</div>');
    });
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    const origin = `http://127.0.0.1:${server.address().port}`;
    try {
      const filesDir = path.join(temp, 'files');
      const cacheDir = path.join(temp, 'cache');
      fs.mkdirSync(filesDir, { recursive: true });
      fs.mkdirSync(cacheDir, { recursive: true });
      const sourceB = {
        id: 'source_b', name: '书源B', baseUrl: `${origin}/`, enabled: true,
        search: { url: `${origin}/s`, result: '.r', bookName: 'a' },
        book: { bookName: 'h1', author: 'meta[property="og:novel:author"]' },
        toc: { item: '#toc a' }, chapter: { content: '#body' },
        crawl: { minIntervalMillis: 0, maxIntervalMillis: 0, maxRetries: 0, timeoutMillis: 3000, concurrency: 1 }
      };
      const context = {
        filesDir, cacheDir,
        resourceManager: { getRawFileContent: async () => new TextEncoder().encode(JSON.stringify([sourceB])) }
      };
      // Pre-populate a local imported book with identical title & author
      const snap = LibraryStore.load(context);
      const localBook = new BookRecord();
      localBook.id = 'local_1';
      localBook.title = '同题小说';
      localBook.author = '同作者';
      localBook.fileType = 'txt';
      localBook.downloadComplete = true;
      localBook.chapterFilePath = `${LibraryStore.bookDirectory(context, localBook.id)}/chapters.json`;
      LibraryStore.saveChapters(localBook.chapterFilePath, [new ChapterRecord('第一章', '本地原始正文')]);
      snap.books.push(localBook);
      snap.avatarPath = `${filesDir}/avatars/a.png`;
      snap.avatarHash = 'abc123';
      snap.avatarUpdatedAt = 12345;
      LibraryStore.save(context, snap);

      const service = new OnlineBookService(context);
      const downloaded = await service.downloadToLibrary({
        sourceId: 'source_b', sourceName: '书源B', bookName: '同题小说', author: '同作者', category: '', url: `${origin}/book`
      }, 'txt');
      assert.notEqual(downloaded.id, localBook.id);
      assert.equal(downloaded.title, '同题小说（书源B）');
      const after = LibraryStore.load(context);
      assert.equal(after.books.length, 2);
      assert.equal(LibraryStore.loadChapters(after.books.find((b) => b.id === 'local_1'))[0].content, '本地原始正文');
      assert.equal(after.avatarHash, 'abc123');
      assert.equal(after.avatarUpdatedAt, 12345);
    } finally {
      server.close();
    }
  });

  console.log(`${passed} Batch 2 comic/isolation/avatar checks passed.`);
})();

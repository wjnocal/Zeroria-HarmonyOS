import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { webview } from '@kit.ArkWeb';

export interface FanqieWebSession {
  cookies(url: string): string;
}

class ArkWebFanqieSession implements FanqieWebSession {
  private context?: common.UIAbilityContext;

  constructor(context?: common.UIAbilityContext) {
    this.context = context;
  }

  cookies(url: string): string {
    if (!FanqieWeb.enabled(this.context)) {
      throw new Error('已全局停用番茄网页登录，请刷新目录');
    }
    try {
      return FanqieWeb.fetchWebCookie(url);
    } catch (_) {
      throw new Error('无法读取番茄网页登录状态，请重新登录或切换为公开章节');
    }
  }
}

/** One opt-in for the native Fanqie source. Cookies stay in the ArkWeb cookie store. */
export class FanqieWeb {
  static readonly HOME: string = 'https://fanqienovel.com/';
  static readonly DESKTOP_UA: string =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36';
  private static readonly ENDPOINT: RegExp =
    /^https:\/\/fanqienovel\.com\/(?:reader\/[0-9]{10,22}|api\/reader\/directory\/detail\?bookId=[0-9]{10,22})$/;
  private static readonly PREFS_NAME: string = 'fanqie_web_books';
  private static readonly ENABLED_KEY: string = 'enabled';
  private static memoryEnabled: boolean = false;
  private static customCookieProvider: ((url: string) => string) | undefined = undefined;

  static setCookieProviderForTest(provider: ((url: string) => string) | undefined): void {
    FanqieWeb.customCookieProvider = provider;
  }

  private static openPreferences(context?: common.UIAbilityContext): preferences.Preferences | undefined {
    if (context === undefined) {
      return undefined;
    }
    try {
      return preferences.getPreferencesSync(context, { name: FanqieWeb.PREFS_NAME });
    } catch (_) {
      return undefined;
    }
  }

  static enabled(context?: common.UIAbilityContext): boolean {
    const db = FanqieWeb.openPreferences(context);
    if (db === undefined) {
      return FanqieWeb.memoryEnabled;
    }
    try {
      const value = db.getSync(FanqieWeb.ENABLED_KEY, false) as boolean;
      FanqieWeb.memoryEnabled = value;
      return value;
    } catch (_) {
      return FanqieWeb.memoryEnabled;
    }
  }

  static setEnabled(context: common.UIAbilityContext | undefined, value: boolean): void {
    FanqieWeb.memoryEnabled = value;
    const db = FanqieWeb.openPreferences(context);
    if (db !== undefined) {
      try {
        db.putSync(FanqieWeb.ENABLED_KEY, value);
        db.flush();
      } catch (_) {
        // Keep in-memory state consistent if disk flush fails.
      }
    }
    try {
      AppStorage.setOrCreate<boolean>('fanqieWebEnabled', value);
      AppStorage.setOrCreate<number>('fanqieRevision', Date.now());
    } catch (_) {
      // Ignore outside UI runtime.
    }
  }

  static fetchWebCookie(url: string): string {
    if (FanqieWeb.customCookieProvider !== undefined) {
      return FanqieWeb.customCookieProvider(url);
    }
    return webview.WebCookieManager.fetchCookieSync(url, false);
  }

  static async flushCookies(): Promise<void> {
    if (FanqieWeb.customCookieProvider !== undefined) {
      return;
    }
    try {
      await webview.WebCookieManager.saveCookieAsync();
    } catch (_) {
      // Cookie manager may not be initialized yet.
    }
  }

  static hasSessionCookie(): boolean {
    try {
      const raw = FanqieWeb.fetchWebCookie(FanqieWeb.HOME);
      return raw !== undefined && raw.trim().length > 0;
    } catch (_) {
      return false;
    }
  }

  static session(context?: common.UIAbilityContext): FanqieWebSession | undefined {
    if (!FanqieWeb.enabled(context)) {
      return undefined;
    }
    return new ArkWebFanqieSession(context);
  }

  static isAllowedEndpoint(url: string): boolean {
    return FanqieWeb.ENDPOINT.test(url);
  }

  static cookieHeader(session: FanqieWebSession, sourceId: string, url: string): string {
    if (sourceId !== 'fanqie' || !FanqieWeb.ENDPOINT.test(url)) {
      throw new Error('番茄登录状态仅限官网目录和章节');
    }
    const value = session.cookies(url);
    if (value === undefined || value.trim().length === 0) {
      throw new Error('番茄网页登录状态不可用，请重新登录或切换为公开章节');
    }
    for (let i = 0; i < value.length; i++) {
      const code = value.charCodeAt(i);
      if (code < 32 || code > 126) {
        throw new Error('番茄登录信息无效，请重新登录');
      }
    }
    return value;
  }
}

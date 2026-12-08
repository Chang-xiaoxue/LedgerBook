import { http } from '@kit.NetworkKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { AUTH_BASE_URL } from '../model/AuthModel';

const PREF_NAME: string = 'ledger_auth';
const KEY_TOKEN: string = 'token';
const KEY_EMAIL: string = 'email';

/** 服务端统一响应体 */
export interface AuthData {
  token?: string;
  email?: string;
  phone?: string;
  sent?: boolean;
  delivered?: boolean;
  reset?: boolean;
}

export interface AuthResult {
  ok: boolean;
  message: string;
  data: AuthData;
}

/** 登录态本地缓存（只存 token 和邮箱，用户数据在服务端数据库） */
export class AuthStore {
  static async save(context: common.Context, token: string, email: string): Promise<void> {
    const store: preferences.Preferences = await preferences.getPreferences(context, PREF_NAME);
    await store.put(KEY_TOKEN, token);
    await store.put(KEY_EMAIL, email);
    await store.flush();
  }

  static async token(context: common.Context): Promise<string> {
    const store: preferences.Preferences = await preferences.getPreferences(context, PREF_NAME);
    const value = await store.get(KEY_TOKEN, '');
    return value as string;
  }

  static async email(context: common.Context): Promise<string> {
    const store: preferences.Preferences = await preferences.getPreferences(context, PREF_NAME);
    const value = await store.get(KEY_EMAIL, '');
    return value as string;
  }

  static async clear(context: common.Context): Promise<void> {
    const store: preferences.Preferences = await preferences.getPreferences(context, PREF_NAME);
    await store.delete(KEY_TOKEN);
    await store.delete(KEY_EMAIL);
    await store.flush();
  }
}

export class AuthApi {
  private static async post(path: string, body: string): Promise<AuthResult> {
    const client: http.HttpRequest = http.createHttp();
    let text: string = '';
    try {
      const response: http.HttpResponse = await client.request(`${AUTH_BASE_URL}${path}`, {
        method: http.RequestMethod.POST,
        header: { 'Content-Type': 'application/json' },
        extraData: body,
        connectTimeout: 8000,
        readTimeout: 8000
      });
      text = typeof response.result === 'string' ? response.result : JSON.stringify(response.result);
    } catch (err) {
      client.destroy();
      throw new Error('连不上服务器，请确认后端已启动且地址可达');
    }
    client.destroy();
    const parsed: AuthResult = JSON.parse(text) as AuthResult;
    return {
      ok: parsed.ok,
      message: parsed.message === undefined ? '' : parsed.message,
      data: parsed.data === undefined ? {} : parsed.data
    };
  }

  /** purpose: register 注册验证码；reset 忘记密码验证码 */
  static async sendCode(email: string, purpose: string = 'register'): Promise<AuthResult> {
    return AuthApi.post('/api/auth/send-code',
      JSON.stringify({ 'email': email, 'purpose': purpose }));
  }

  static async register(email: string, phone: string, code: string, password: string): Promise<AuthResult> {
    return AuthApi.post('/api/auth/register',
      JSON.stringify({ 'email': email, 'phone': phone, 'code': code, 'password': password }));
  }

  /** 账号支持邮箱或手机号 */
  static async login(account: string, password: string): Promise<AuthResult> {
    return AuthApi.post('/api/auth/login', JSON.stringify({ 'account': account, 'password': password }));
  }

  static async resetPassword(email: string, code: string, password: string): Promise<AuthResult> {
    return AuthApi.post('/api/auth/reset-password',
      JSON.stringify({ 'email': email, 'code': code, 'password': password }));
  }
}

import { http } from '@kit.NetworkKit';
import { common } from '@kit.AbilityKit';
import { AUTH_BASE_URL } from '../model/AuthModel';
import { AuthStore } from './AuthApi';

/** 服务端返回的用户资料 */
export interface UserProfile {
  email: string;
  phone: string;
  nickname: string;
  avatar: string;
  signature: string;
  gender: string;
  birthday: string;
  createdAt: number;
}

interface EnvelopeState {
  ok: boolean;
  message?: string;
}

interface ProfileEnvelope {
  ok: boolean;
  data: UserProfile;
}

/** 月度报告发送结果 */
export interface ReportResult {
  month: string;
  label: string;
  sent: boolean;
  delivered: boolean;
  expense?: number;
  income?: number;
  count?: number;
}

interface ReportEnvelope {
  ok: boolean;
  data: ReportResult;
}

/** 个人资料读写：数据存在服务端 users 表，token 从本地登录态取出 */
export class ProfileApi {
  private static async send(context: common.Context | undefined, method: http.RequestMethod,
    path: string, body: string): Promise<string> {
    if (context === undefined) {
      throw new Error('当前环境无法连接服务端');
    }
    const token: string = await AuthStore.token(context);
    if (token.length === 0) {
      throw new Error('登录状态已失效，请重新登录');
    }
    const options: http.HttpRequestOptions = {
      method: method,
      header: {
        'Content-Type': 'application/json',
        'Authorization': `Bearer ${token}`
      },
      connectTimeout: 8000,
      readTimeout: 8000
    };
    if (method !== http.RequestMethod.GET) {
      options.extraData = body;
    }
    const client: http.HttpRequest = http.createHttp();
    let text: string = '';
    try {
      const response: http.HttpResponse = await client.request(`${AUTH_BASE_URL}${path}`, options);
      text = typeof response.result === 'string' ? response.result : JSON.stringify(response.result);
    } catch (err) {
      client.destroy();
      throw new Error('连不上服务器，请确认后端已启动且地址可达');
    }
    client.destroy();
    const envelope: EnvelopeState = JSON.parse(text) as EnvelopeState;
    if (!envelope.ok) {
      const message: string = envelope.message === undefined ? '' : envelope.message;
      throw new Error(message.length > 0 ? message : '请求失败');
    }
    return text;
  }

  static async get(context: common.Context | undefined): Promise<UserProfile> {
    const text: string = await ProfileApi.send(context, http.RequestMethod.GET, '/api/auth/profile', '');
    const parsed: ProfileEnvelope = JSON.parse(text) as ProfileEnvelope;
    return parsed.data;
  }

  static async update(context: common.Context | undefined, nickname: string, avatar: string,
    signature: string, gender: string, birthday: string): Promise<void> {
    const body: string = JSON.stringify({
      'nickname': nickname,
      'avatar': avatar,
      'signature': signature,
      'gender': gender,
      'birthday': birthday
    });
    await ProfileApi.send(context, http.RequestMethod.PUT, '/api/auth/profile', body);
  }

  /** 请求服务端把指定月份的收支报告发送到注册邮箱 */
  static async sendReport(context: common.Context | undefined, month: string): Promise<ReportResult> {
    const body: string = JSON.stringify({ 'month': month });
    const text: string =
      await ProfileApi.send(context, http.RequestMethod.POST, '/api/ledger/report/send', body);
    const parsed: ReportEnvelope = JSON.parse(text) as ReportEnvelope;
    return parsed.data;
  }
}

import { http } from '@kit.NetworkKit';
import { common } from '@kit.AbilityKit';
import { AUTH_BASE_URL } from '../model/AuthModel';
import { AuthStore } from './AuthApi';
import { BillItem, BudgetInfo, BudgetItem, CategoryItem, CategoryShare, MonthSummary, TrendPoint } from '../model/LedgerModel';

interface Envelope<T> {
  ok: boolean;
  message?: string;
  data: T;
}

/** 只用于判断成功与否，避免泛型参与 JSON 解析 */
interface EnvelopeState {
  ok: boolean;
  message?: string;
}

interface BillListData {
  bills: BillItem[];
}

interface CategoryListData {
  categories: CategoryItem[];
}

interface ShareListData {
  shares: CategoryShare[];
}

interface IdData {
  id: number;
}

interface CountData {
  count: number;
}

interface ImageData {
  image: string;
}

interface TrendData {
  points: TrendPoint[];
}

/**
 * 账本接口客户端：所有账单、分类、预算都通过服务端数据库读写，
 * token 从本地登录态取出，服务端据此隔离不同用户的数据。
 */
export class LedgerApi {
  private static async send(context: common.Context | undefined, method: http.RequestMethod,
    path: string, body: string): Promise<string> {
    if (context === undefined) {
      throw new Error('当前环境无法连接服务端');
    }
    const token: string = await AuthStore.token(context);
    if (token.length === 0) {
      throw new Error('登录状态已失效，请重新登录');
    }
    const header: Record<string, string> = {
      'Content-Type': 'application/json',
      'Authorization': `Bearer ${token}`
    };
    const options: http.HttpRequestOptions = {
      method: method,
      header: header,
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

  static async bills(context: common.Context | undefined, start: number, end: number): Promise<BillItem[]> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.GET,
      `/api/ledger/bills?start=${start}&end=${end}`, '');
    const parsed: Envelope<BillListData> = JSON.parse(text) as Envelope<BillListData>;
    return parsed.data.bills;
  }

  static async addBill(context: common.Context | undefined, body: string): Promise<number> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.POST, '/api/ledger/bills', body);
    const parsed: Envelope<IdData> = JSON.parse(text) as Envelope<IdData>;
    return parsed.data.id;
  }

  static async updateBill(context: common.Context | undefined, id: number, body: string): Promise<void> {
    await LedgerApi.send(context, http.RequestMethod.PUT, `/api/ledger/bills/${id}`, body);
  }

  static async deleteBill(context: common.Context | undefined, id: number): Promise<void> {
    await LedgerApi.send(context, http.RequestMethod.DELETE, `/api/ledger/bills/${id}`, '');
  }

  /** 单笔账单的照片（data URL），没有照片时为空串 */
  static async billImage(context: common.Context | undefined, id: number): Promise<string> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.GET,
      `/api/ledger/bills/${id}/image`, '');
    const parsed: Envelope<ImageData> = JSON.parse(text) as Envelope<ImageData>;
    return parsed.data.image;
  }

  static async summary(context: common.Context | undefined, start: number, end: number): Promise<MonthSummary> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.GET,
      `/api/ledger/summary?start=${start}&end=${end}`, '');
    const parsed: Envelope<MonthSummary> = JSON.parse(text) as Envelope<MonthSummary>;
    return parsed.data;
  }

  static async shares(context: common.Context | undefined, start: number, end: number): Promise<CategoryShare[]> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.GET,
      `/api/ledger/share?start=${start}&end=${end}`, '');
    const parsed: Envelope<ShareListData> = JSON.parse(text) as Envelope<ShareListData>;
    return parsed.data.shares;
  }

  /** 近 N 个月收支趋势，末尾为 month 指定月 */
  static async trend(context: common.Context | undefined, month: string,
    months: number): Promise<TrendPoint[]> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.GET,
      `/api/ledger/trend?month=${month}&months=${months}`, '');
    const parsed: Envelope<TrendData> = JSON.parse(text) as Envelope<TrendData>;
    return parsed.data.points;
  }

  static async categories(context: common.Context | undefined, type: number): Promise<CategoryItem[]> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.GET,
      `/api/ledger/categories?type=${type}`, '');
    const parsed: Envelope<CategoryListData> = JSON.parse(text) as Envelope<CategoryListData>;
    return parsed.data.categories;
  }

  static async addCategory(context: common.Context | undefined, name: string, icon: string,
    type: number): Promise<number> {
    const body: string = JSON.stringify({ 'name': name, 'icon': icon, 'type': type });
    const text: string = await LedgerApi.send(context, http.RequestMethod.POST, '/api/ledger/categories', body);
    const parsed: Envelope<IdData> = JSON.parse(text) as Envelope<IdData>;
    return parsed.data.id;
  }

  static async updateCategory(context: common.Context | undefined, id: number, name: string,
    icon: string): Promise<void> {
    const body: string = JSON.stringify({ 'name': name, 'icon': icon });
    await LedgerApi.send(context, http.RequestMethod.PUT, `/api/ledger/categories/${id}`, body);
  }

  static async deleteCategory(context: common.Context | undefined, id: number): Promise<void> {
    await LedgerApi.send(context, http.RequestMethod.DELETE, `/api/ledger/categories/${id}`, '');
  }

  static async countBillsByCategory(context: common.Context | undefined, categoryId: number): Promise<number> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.GET,
      `/api/ledger/categories/${categoryId}/count`, '');
    const parsed: Envelope<CountData> = JSON.parse(text) as Envelope<CountData>;
    return parsed.data.count;
  }

  static async budget(context: common.Context | undefined, month: string): Promise<BudgetInfo> {
    const text: string = await LedgerApi.send(context, http.RequestMethod.GET,
      `/api/ledger/budget?month=${month}`, '');
    const parsed: Envelope<BudgetInfo> = JSON.parse(text) as Envelope<BudgetInfo>;
    return parsed.data;
  }

  /** 保存预算：items 为 undefined 时只改整月总预算，不传分类部分 */
  static async saveBudget(context: common.Context | undefined, month: string, amount: number,
    items: BudgetItem[] | undefined): Promise<void> {
    const body: Record<string, Object> = {
      'month': month,
      'amount': amount
    };
    if (items !== undefined) {
      body['items'] = items;
    }
    await LedgerApi.send(context, http.RequestMethod.PUT, '/api/ledger/budget', JSON.stringify(body));
  }
}

import { common } from '@kit.AbilityKit';
import {
  AccountItem,
  BillDraft,
  BillItem,
  BudgetInfo,
  BudgetItem,
  CategoryItem,
  CategoryShare,
  CUSTOM_CATEGORY_ID_BASE,
  MonthSummary,
  TrendPoint,
  ACCOUNT_SEEDS
} from '../model/LedgerModel';
import { LedgerApi } from '../service/LedgerApi';

/**
 * 账本数据入口。
 *
 * 账单、自定义分类、月度预算全部保存在服务端数据库，按登录用户隔离；
 * 这里只做请求转发与入参校验，界面层调用方式与本地存储时完全一致。
 * 账户仍是内置常量（现金/微信/支付宝/银行卡），账单只引用其 id。
 */
export class LedgerDb {
  /** 新增自定义分类，返回服务端分配的 id（从 100 起，与内置分类不冲突） */
  static async insertCategory(context: common.Context | undefined, name: string, icon: string,
    type: number): Promise<number> {
    return await LedgerApi.addCategory(context, name, icon, type);
  }

  /** 修改自定义分类的名称和图标 */
  static async updateCategory(context: common.Context | undefined, id: number, name: string,
    icon: string): Promise<void> {
    if (id < CUSTOM_CATEGORY_ID_BASE) {
      throw new Error('内置分类不可修改');
    }
    await LedgerApi.updateCategory(context, id, name, icon);
  }

  /** 删除自定义分类；内置分类由服务端一并拒绝 */
  static async deleteCategory(context: common.Context | undefined, id: number): Promise<void> {
    if (id < CUSTOM_CATEGORY_ID_BASE) {
      throw new Error('内置分类不可删除');
    }
    await LedgerApi.deleteCategory(context, id);
  }

  /** 统计某个分类下已有多少条账单，用于删除前校验 */
  static async countBillsByCategory(context: common.Context | undefined, categoryId: number): Promise<number> {
    return await LedgerApi.countBillsByCategory(context, categoryId);
  }

  /** 查询某个月的预算，包含整月总预算与分类预算 */
  static async queryBudget(context: common.Context | undefined, month: string): Promise<BudgetInfo> {
    return await LedgerApi.budget(context, month);
  }

  /** 保存月度预算；amount 为 0 表示清除总预算，items 传入时整体替换分类预算 */
  static async saveBudget(context: common.Context | undefined, month: string, amount: number,
    items: BudgetItem[] | undefined): Promise<void> {
    await LedgerApi.saveBudget(context, month, amount, items);
  }

  static async queryCategories(context: common.Context | undefined, type: number): Promise<CategoryItem[]> {
    return await LedgerApi.categories(context, type);
  }

  /** 账户为内置常量，不参与服务端存储 */
  static async queryAccounts(context: common.Context | undefined): Promise<AccountItem[]> {
    const list: AccountItem[] = [];
    for (let i = 0; i < ACCOUNT_SEEDS.length; i++) {
      list.push({ id: i + 1, name: ACCOUNT_SEEDS[i].name });
    }
    return list;
  }

  /** 查询某个月区间内的全部账单，按时间倒序 */
  static async queryBills(context: common.Context | undefined, start: number,
    end: number): Promise<BillItem[]> {
    return await LedgerApi.bills(context, start, end);
  }

  /** 月度汇总 */
  static async queryMonthSummary(context: common.Context | undefined, start: number,
    end: number): Promise<MonthSummary> {
    return await LedgerApi.summary(context, start, end);
  }

  /** 统计页：某月各分类支出合计，按金额倒序 */
  static async queryCategoryShare(context: common.Context | undefined, start: number,
    end: number): Promise<CategoryShare[]> {
    return await LedgerApi.shares(context, start, end);
  }

  /** 统计页：近 N 个月收支趋势，month 是末尾月份（YYYY-MM） */
  static async queryTrend(context: common.Context | undefined, month: string,
    months: number): Promise<TrendPoint[]> {
    return await LedgerApi.trend(context, month, months);
  }

  static async addBill(context: common.Context | undefined, bill: BillDraft): Promise<number> {
    return await LedgerApi.addBill(context, JSON.stringify({
      'amount': bill.amount,
      'type': bill.type,
      'categoryId': bill.categoryId,
      'accountId': bill.accountId,
      'date': bill.date,
      'remark': bill.remark,
      'image': bill.image
    }));
  }

  static async updateBill(context: common.Context | undefined, id: number, bill: BillDraft): Promise<void> {
    await LedgerApi.updateBill(context, id, JSON.stringify({
      'amount': bill.amount,
      'type': bill.type,
      'categoryId': bill.categoryId,
      'accountId': bill.accountId,
      'date': bill.date,
      'remark': bill.remark,
      'image': bill.image
    }));
  }

  /** 读取单笔账单的照片，编辑页回填用 */
  static async queryBillImage(context: common.Context | undefined, id: number): Promise<string> {
    return await LedgerApi.billImage(context, id);
  }

  static async deleteBill(context: common.Context | undefined, id: number): Promise<void> {
    await LedgerApi.deleteBill(context, id);
  }
}

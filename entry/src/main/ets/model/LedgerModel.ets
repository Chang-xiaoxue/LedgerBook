/**
 * 记账本数据模型与通用工具
 */

/** 账单类型：0 支出，1 收入 */
export const TYPE_EXPENSE: number = 0;
export const TYPE_INCOME: number = 1;

/** 新增/编辑账单时提交的数据 */
export interface BillDraft {
  amount: number;
  type: number;
  categoryId: number;
  accountId: number;
  date: number;
  remark: string;
  /** 账单照片，data URL；空串表示没有照片 */
  image: string;
}

/** 明细列表展示用的账单（已关联分类与账户名称） */
export interface BillItem {
  id: number;
  amount: number;
  type: number;
  categoryId: number;
  categoryName: string;
  icon: string;
  accountId: number;
  accountName: string;
  date: number;
  remark: string;
  /** 是否带照片：列表不返回图片本体，进详情再单独取 */
  hasImage: boolean;
}

/** 月度汇总 */
export interface MonthSummary {
  expense: number;
  income: number;
  balance: number;
}

/** 统计页趋势图的一个月 */
export interface TrendPoint {
  month: string;
  label: string;
  expense: number;
  income: number;
}

/** 按日分组后的列表数据 */
export interface DayGroup {
  key: string;
  dateLabel: string;
  totalText: string;
  items: BillItem[];
}

export interface CategoryItem {
  id: number;
  name: string;
  icon: string;
}

export interface AccountItem {
  id: number;
  name: string;
}

/** 统计页：某分类在一段时间内的支出合计 */
export interface CategoryShare {
  categoryId: number;
  name: string;
  icon: string;
  amount: number;
}

/** 单个分类的月度预算 */
export interface BudgetItem {
  categoryId: number;
  name: string;
  icon: string;
  amount: number;
}

/** 某月预算：amount 是整月总预算，items 是各分类预算 */
export interface BudgetInfo {
  amount: number;
  items: BudgetItem[];
}

/** 分类行，带收支类型；id 小于 100 的是内置分类 */
export interface CategoryRow {
  id: number;
  name: string;
  icon: string;
  type: number;
}

/** 内置分类的 id 上界，自定义分类从 100 起 */
export const CUSTOM_CATEGORY_ID_BASE: number = 100;

/** 环形图配色，按占比从大到小依次取用 */
export const RING_COLORS: string[] = [
  '#3B6EF6', '#F2994A', '#27AE60', '#9B51E0', '#EB5757',
  '#2D9CDB', '#F2C94C', '#56CCF2', '#BDBDBD'
];

/** 预置分类，首次建库时写入 */
export interface CategorySeed {
  name: string;
  type: number;
  icon: string;
}

export const CATEGORY_SEEDS: CategorySeed[] = [
  { name: '餐饮', type: TYPE_EXPENSE, icon: '🍜' },
  { name: '交通', type: TYPE_EXPENSE, icon: '🚌' },
  { name: '购物', type: TYPE_EXPENSE, icon: '🛍️' },
  { name: '居住', type: TYPE_EXPENSE, icon: '🏠' },
  { name: '娱乐', type: TYPE_EXPENSE, icon: '🎮' },
  { name: '医疗', type: TYPE_EXPENSE, icon: '💊' },
  { name: '学习', type: TYPE_EXPENSE, icon: '📚' },
  { name: '人情', type: TYPE_EXPENSE, icon: '🎁' },
  { name: '其他', type: TYPE_EXPENSE, icon: '📦' },
  { name: '工资', type: TYPE_INCOME, icon: '💰' },
  { name: '兼职', type: TYPE_INCOME, icon: '💼' },
  { name: '理财', type: TYPE_INCOME, icon: '📈' },
  { name: '红包', type: TYPE_INCOME, icon: '🧧' },
  { name: '其他', type: TYPE_INCOME, icon: '📦' }
];

export interface AccountSeed {
  name: string;
  icon: string;
}

/** 常用金额：预览器里没有输入法，点一下即可填好金额 */
export const QUICK_AMOUNTS: number[] = [10, 20, 50, 100, 200];

/** 常用备注：点选即填入，再点取消 */
export const QUICK_REMARKS: string[] = ['早餐', '午饭', '晚饭', '地铁', '打车', '超市', '奶茶', '房租'];

export const ACCOUNT_SEEDS: AccountSeed[] = [
  { name: '现金', icon: '💵' },
  { name: '微信', icon: '💬' },
  { name: '支付宝', icon: '🔷' },
  { name: '银行卡', icon: '💳' }
];

const WEEK_NAMES: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];

/** 日期与月份工具 */
export class DateUtil {
  static pad(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  /** 以「今天」为基准偏移 offset 个月，返回该月 1 日 00:00 的时间戳 */
  static monthStart(offset: number): number {
    const now = new Date();
    return new Date(now.getFullYear(), now.getMonth() + offset, 1).getTime();
  }

  /** 返回该月下个月 1 日 00:00 的时间戳（查询区间右开界） */
  static monthEnd(offset: number): number {
    const now = new Date();
    return new Date(now.getFullYear(), now.getMonth() + offset + 1, 1).getTime();
  }

  static monthLabel(offset: number): string {
    const now = new Date();
    const target = new Date(now.getFullYear(), now.getMonth() + offset, 1);
    return `${target.getFullYear()}年${target.getMonth() + 1}月`;
  }

  /** 形如 2026-12-07，用于分组去重 */
  static dayKey(ms: number): string {
    const d = new Date(ms);
    return `${d.getFullYear()}-${DateUtil.pad(d.getMonth() + 1)}-${DateUtil.pad(d.getDate())}`;
  }

  static isSameDay(a: Date, b: Date): boolean {
    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
  }

  /** 形如 12月7日 周日；今天/昨天做特殊标注 */
  static dayLabel(ms: number): string {
    const d = new Date(ms);
    const today = new Date();
    const yesterday = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1);
    let prefix = '';
    if (DateUtil.isSameDay(d, today)) {
      prefix = '今天 · ';
    } else if (DateUtil.isSameDay(d, yesterday)) {
      prefix = '昨天 · ';
    }
    return `${prefix}${d.getMonth() + 1}月${d.getDate()}日 ${WEEK_NAMES[d.getDay()]}`;
  }

  /** 形如 2026年12月7日 */
  static fullDate(ms: number): string {
    const d = new Date(ms);
    return `${d.getFullYear()}年${d.getMonth() + 1}月${d.getDate()}日`;
  }

  /** 形如 2026-12，预算表按月存储用 */
  static monthKey(ms: number): string {
    const d = new Date(ms);
    return `${d.getFullYear()}-${DateUtil.pad(d.getMonth() + 1)}`;
  }
}

/** 金额格式化 */
export class Money {
  static format(value: number): string {
    return value.toFixed(2);
  }

  /** 带正负号，用于分组小计 */
  static signed(value: number): string {
    if (value > 0) {
      return `+${value.toFixed(2)}`;
    }
    if (value < 0) {
      return `-${Math.abs(value).toFixed(2)}`;
    }
    return '0.00';
  }
}

/** 主题色 */
export const COLOR_PRIMARY: string = '#3B6EF6';
export const COLOR_TEXT: string = '#1B1D22';
export const COLOR_SUB: string = '#9AA0AA';
export const COLOR_BG: string = '#F5F6F8';
export const COLOR_CARD: string = '#FFFFFF';
export const COLOR_DANGER: string = '#E5484D';
export const COLOR_INCOME: string = '#E8901F';

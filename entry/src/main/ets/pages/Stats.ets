import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import {
  BillItem,
  CategoryShare,
  MonthSummary,
  TrendPoint,
  DateUtil,
  Money,
  TYPE_EXPENSE,
  RING_COLORS,
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_DANGER,
  COLOR_INCOME
} from '../model/LedgerModel';
import { LedgerDb } from '../db/LedgerDb';

/** 近 7 天柱状图的一根柱子 */
interface BarItem {
  label: string;
  amount: number;
  text: string;
}

const RING_SIZE: number = 180;
const RING_RADIUS: number = 76;
const RING_WIDTH: number = 20;
const BAR_MAX_HEIGHT: number = 96;
const TREND_MAX_HEIGHT: number = 100;

@Entry
@Component
struct Stats {
  @State monthOffset: number = 0;
  @State summary: MonthSummary = { expense: 0, income: 0, balance: 0 };
  @State shares: CategoryShare[] = [];
  @State bars: BarItem[] = [];
  @State trend: TrendPoint[] = [];
  @State loaded: boolean = false;
  /** Canvas 2D 绘制环形图，避免 Path 命令被组件自动缩放导致形状失真 */
  private canvasSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.canvasSettings);
  private ringReady: boolean = false;

  aboutToAppear(): void {
    this.loadData();
  }

  onPageShow(): void {
    this.loadData();
  }

  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  async loadData(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.obtainContext();
    const start: number = DateUtil.monthStart(this.monthOffset);
    const end: number = DateUtil.monthEnd(this.monthOffset);

    let bills: BillItem[] = [];
    try {
      bills = await LedgerDb.queryBills(context, start, end);
    } catch (err) {
      console.error(`[LedgerBook] queryBills failed: ${(err as Error).message}`);
    }

    // 汇总、占比、柱状各自独立兜底，任一步失败都不影响其余部分渲染。
    // 用语句级 try/catch：方法不存在时异常是同步抛出的，.catch() 挂不上去。
    try {
      this.summary = await LedgerDb.queryMonthSummary(context, start, end);
    } catch (err) {
      console.error(`[LedgerBook] queryMonthSummary failed: ${(err as Error).message}`);
      this.summary = Stats.summaryFromBills(bills);
    }

    try {
      this.shares = await LedgerDb.queryCategoryShare(context, start, end);
    } catch (err) {
      // 预览器里数据层可能还是旧模块，没有这个方法，退化为内存聚合
      console.error(`[LedgerBook] queryCategoryShare failed: ${(err as Error).message}`);
      this.shares = Stats.sharesFromBills(bills);
    }
    if (this.shares.length === 0 && bills.length > 0) {
      this.shares = Stats.sharesFromBills(bills);
    }

    // 近 7 天可能跨月，单独按 7 天窗口取数
    const today: Date = new Date();
    const weekStart: number = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 6).getTime();
    const weekEnd: number = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1).getTime();
    let weekBills: BillItem[] = bills;
    try {
      weekBills = await LedgerDb.queryBills(context, weekStart, weekEnd);
    } catch (err) {
      console.error(`[LedgerBook] queryBills(week) failed: ${(err as Error).message}`);
    }
    this.bars = this.buildWeekBars(weekBills);

    // 趋势以当前查看的月份为末尾，往前取 6 个月
    try {
      this.trend = await LedgerDb.queryTrend(context, DateUtil.monthKey(start), 6);
    } catch (err) {
      console.error(`[LedgerBook] queryTrend failed: ${(err as Error).message}`);
      this.trend = [];
    }
    this.loaded = true;
    if (this.ringReady) {
      this.drawRing();
    }
  }

  static summaryFromBills(bills: BillItem[]): MonthSummary {
    let expense: number = 0;
    let income: number = 0;
    for (let i = 0; i < bills.length; i++) {
      if (bills[i].type === TYPE_EXPENSE) {
        expense += bills[i].amount;
      } else {
        income += bills[i].amount;
      }
    }
    return { expense: expense, income: income, balance: income - expense };
  }

  static sharesFromBills(bills: BillItem[]): CategoryShare[] {
    const list: CategoryShare[] = [];
    for (let i = 0; i < bills.length; i++) {
      const bill: BillItem = bills[i];
      if (bill.type !== TYPE_EXPENSE) {
        continue;
      }
      let hit: CategoryShare | undefined = undefined;
      for (let j = 0; j < list.length; j++) {
        if (list[j].categoryId === bill.categoryId) {
          hit = list[j];
          break;
        }
      }
      if (hit === undefined) {
        list.push({ categoryId: bill.categoryId, name: bill.categoryName,
          icon: bill.icon, amount: bill.amount });
      } else {
        hit.amount += bill.amount;
      }
    }
    list.sort((a: CategoryShare, b: CategoryShare) => b.amount - a.amount);
    return list;
  }

  /** 近 7 天支出：数据量很小，取回后在内存里按天归并即可 */
  buildWeekBars(bills: BillItem[]): BarItem[] {
    const today: Date = new Date();
    const days: Date[] = [];
    for (let i = 6; i >= 0; i--) {
      days.push(new Date(today.getFullYear(), today.getMonth(), today.getDate() - i));
    }

    const totals: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < bills.length; i++) {
      const bill: BillItem = bills[i];
      if (bill.type !== TYPE_EXPENSE) {
        continue;
      }
      const key: string = DateUtil.dayKey(bill.date);
      const old: number | undefined = totals.get(key);
      totals.set(key, old === undefined ? bill.amount : old + bill.amount);
    }

    const bars: BarItem[] = [];
    for (let i = 0; i < days.length; i++) {
      const day: Date = days[i];
      const key: string = DateUtil.dayKey(day.getTime());
      const value: number | undefined = totals.get(key);
      const amount: number = value === undefined ? 0 : value;
      bars.push({
        label: `${day.getMonth() + 1}/${day.getDate()}`,
        amount: amount,
        text: Stats.shortAmount(amount)
      });
    }
    return bars;
  }

  static shortAmount(value: number): string {
    if (value <= 0) {
      return '';
    }
    if (value >= 1000) {
      return `${(value / 1000).toFixed(1)}k`;
    }
    return value.toFixed(0);
  }

  barHeight(amount: number): number {
    let max: number = 0;
    for (let i = 0; i < this.bars.length; i++) {
      if (this.bars[i].amount > max) {
        max = this.bars[i].amount;
      }
    }
    if (amount <= 0 || max <= 0) {
      return 3;
    }
    return Math.max(8, amount / max * BAR_MAX_HEIGHT);
  }

  /** 趋势图两种柱子共用最大值，保证支出/收入可比 */
  trendMax(): number {
    let max: number = 0;
    for (let i = 0; i < this.trend.length; i++) {
      if (this.trend[i].expense > max) {
        max = this.trend[i].expense;
      }
      if (this.trend[i].income > max) {
        max = this.trend[i].income;
      }
    }
    return max;
  }

  trendBarHeight(amount: number): number {
    const max: number = this.trendMax();
    if (amount <= 0 || max <= 0) {
      return 3;
    }
    return Math.max(6, amount / max * TREND_MAX_HEIGHT);
  }

  /** 趋势末尾两个月的数值，income 为 true 取收入 */
  lastValue(income: boolean): number {
    if (this.trend.length === 0) {
      return 0;
    }
    const point: TrendPoint = this.trend[this.trend.length - 1];
    return income ? point.income : point.expense;
  }

  prevValue(income: boolean): number {
    if (this.trend.length < 2) {
      return 0;
    }
    const point: TrendPoint = this.trend[this.trend.length - 2];
    return income ? point.income : point.expense;
  }

  /** 环比文案：上月为 0 时没有可比基准 */
  momText(current: number, previous: number): string {
    if (previous <= 0) {
      return '—';
    }
    const change: number = (current - previous) / previous * 100;
    return `${change >= 0 ? '+' : '-'}${Math.abs(change).toFixed(1)}%`;
  }

  /** higherIsGood：收入涨了是绿色，支出涨了是红色 */
  momColor(current: number, previous: number, higherIsGood: boolean): string {
    if (previous <= 0 || current === previous) {
      return COLOR_SUB;
    }
    const up: boolean = current > previous;
    if (higherIsGood) {
      return up ? '#27AE60' : COLOR_DANGER;
    }
    return up ? COLOR_DANGER : '#27AE60';
  }

  percent(amount: number): string {
    const total: number = this.summary.expense;
    if (total <= 0) {
      return '0%';
    }
    const value: number = amount / total * 100;
    if (value > 0 && value < 1) {
      return '<1%';
    }
    return `${value.toFixed(0)}%`;
  }

  /** 用 Canvas 2D 画环形图：占比换算成弧度，从 12 点方向顺时针排布 */
  drawRing(): void {
    const ctx: CanvasRenderingContext2D = this.canvasCtx;
    ctx.clearRect(0, 0, RING_SIZE, RING_SIZE);
    const total: number = this.summary.expense;
    if (total <= 0 || this.shares.length === 0) {
      return;
    }
    const cx: number = RING_SIZE / 2;
    const cy: number = RING_SIZE / 2;
    ctx.lineWidth = RING_WIDTH;
    let start: number = -Math.PI / 2;
    for (let i = 0; i < this.shares.length; i++) {
      const sweep: number = this.shares[i].amount / total * Math.PI * 2;
      if (sweep <= 0) {
        continue;
      }
      ctx.beginPath();
      ctx.arc(cx, cy, RING_RADIUS, start, start + sweep);
      ctx.strokeStyle = RING_COLORS[i % RING_COLORS.length];
      ctx.stroke();
      start += sweep;
    }
  }

  changeMonth(delta: number): void {
    this.monthOffset += delta;
    this.loadData();
  }

  @Builder
  topBar() {
    Row() {
      Text('‹')
        .fontSize(26)
        .fontColor(COLOR_TEXT)
        .padding({ left: 8, right: 8 })
        .onClick(() => {
          router.back();
        })
      Blank()
      Row({ space: 6 }) {
        Text('‹')
          .fontSize(22)
          .fontColor(COLOR_SUB)
          .padding({ left: 8, right: 8 })
          .onClick(() => {
            this.changeMonth(-1);
          })
        Text(`${DateUtil.monthLabel(this.monthOffset)}收支统计`)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
        Text('›')
          .fontSize(22)
          .fontColor(COLOR_SUB)
          .padding({ left: 8, right: 8 })
          .onClick(() => {
            this.changeMonth(1);
          })
      }
      Blank()
      // 与左侧返回箭头对称占位，保证月份居中
      Text('‹')
        .fontSize(26)
        .fontColor('#00000000')
        .padding({ left: 8, right: 8 })
    }
    .width('100%')
    .height(56)
    .padding({ left: 8, right: 8 })
  }

  @Builder
  summaryRow() {
    Row() {
      Column({ space: 4 }) {
        Text('支出')
          .fontSize(11)
          .fontColor(COLOR_SUB)
        Text(`¥${Money.format(this.summary.expense)}`)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column({ space: 4 }) {
        Text('收入')
          .fontSize(11)
          .fontColor(COLOR_SUB)
        Text(`¥${Money.format(this.summary.income)}`)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_INCOME)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column({ space: 4 }) {
        Text('结余')
          .fontSize(11)
          .fontColor(COLOR_SUB)
        Text(`¥${Money.format(this.summary.balance)}`)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 16, bottom: 16 })
  }

  @Builder
  ringChart() {
    Stack() {
      Canvas(this.canvasCtx)
        .width(RING_SIZE)
        .height(RING_SIZE)
        .onReady(() => {
          this.ringReady = true;
          this.drawRing();
        })

      Column({ space: 2 }) {
        Text('总支出')
          .fontSize(11)
          .fontColor(COLOR_SUB)
        Text(`¥${Money.format(this.summary.expense)}`)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(COLOR_TEXT)
      }
    }
    .width(RING_SIZE)
    .height(RING_SIZE)
  }

  @Builder
  legendRow(share: CategoryShare, index: number) {
    Row({ space: 8 }) {
      Circle()
        .width(8)
        .height(8)
        .fill(RING_COLORS[index % RING_COLORS.length])
      Text(share.icon)
        .fontSize(14)
      Text(share.name)
        .fontSize(13)
        .fontColor(COLOR_TEXT)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.percent(share.amount))
        .fontSize(11)
        .fontColor(COLOR_SUB)
        .width(42)
        .textAlign(TextAlign.End)
      Text(`¥${Money.format(share.amount)}`)
        .fontSize(13)
        .fontColor(COLOR_TEXT)
        .width(78)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .height(30)
  }

  @Builder
  shareCard() {
    Column({ space: 14 }) {
      Text('支出构成')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(COLOR_TEXT)
        .width('100%')

      if (this.shares.length === 0) {
        Column({ space: 6 }) {
          Text('📊')
            .fontSize(34)
          Text('本月还没有支出记录')
            .fontSize(13)
            .fontColor(COLOR_SUB)
        }
        .width('100%')
        .height(150)
        .justifyContent(FlexAlign.Center)
      } else {
        this.ringChart()
        Column() {
          ForEach(this.shares, (share: CategoryShare, index: number) => {
            this.legendRow(share, index)
          }, (share: CategoryShare) => `${share.categoryId}-${share.amount}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  weekCard() {
    Column({ space: 14 }) {
      Row() {
        Text('近 7 天支出')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
        Blank()
        Text('今天在右侧')
          .fontSize(11)
          .fontColor(COLOR_SUB)
      }
      .width('100%')

      Row() {
        ForEach(this.bars, (bar: BarItem) => {
          Column() {
            Text(bar.text)
              .fontSize(9)
              .fontColor(COLOR_SUB)
              .height(14)
            Column() {
            }
            .width(16)
            .height(this.barHeight(bar.amount))
            .backgroundColor(bar.amount > 0 ? COLOR_PRIMARY : '#E6E9EF')
            .borderRadius(8)
            .margin({ top: 4 })
            Text(bar.label)
              .fontSize(9)
              .fontColor(COLOR_SUB)
              .margin({ top: 6 })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.End)
          .alignItems(HorizontalAlign.Center)
        }, (bar: BarItem) => `${bar.label}-${bar.amount}`)
      }
      .width('100%')
      .height(150)
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  @Builder
  trendCard() {
    Column({ space: 12 }) {
      Row() {
        Text('近 6 个月收支')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
        Blank()
        Row({ space: 4 }) {
          Circle()
            .width(6)
            .height(6)
            .fill(COLOR_PRIMARY)
          Text('支出')
            .fontSize(10)
            .fontColor(COLOR_SUB)
          Circle()
            .width(6)
            .height(6)
            .fill(COLOR_INCOME)
            .margin({ left: 8 })
          Text('收入')
            .fontSize(10)
            .fontColor(COLOR_SUB)
        }
      }
      .width('100%')

      if (this.trend.length === 0) {
        Text('暂无趋势数据')
          .fontSize(12)
          .fontColor(COLOR_SUB)
          .width('100%')
          .height(90)
          .textAlign(TextAlign.Center)
      } else {
        Row() {
          ForEach(this.trend, (point: TrendPoint) => {
            Column() {
              Row({ space: 3 }) {
                Column() {
                }
                .width(10)
                .height(this.trendBarHeight(point.expense))
                .backgroundColor(COLOR_PRIMARY)
                .borderRadius(5)
                Column() {
                }
                .width(10)
                .height(this.trendBarHeight(point.income))
                .backgroundColor(COLOR_INCOME)
                .borderRadius(5)
              }
              .height(TREND_MAX_HEIGHT)
              .alignItems(VerticalAlign.Bottom)

              Text(point.label)
                .fontSize(9)
                .fontColor(COLOR_SUB)
                .margin({ top: 6 })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
            .justifyContent(FlexAlign.End)
          }, (point: TrendPoint) => `${point.month}-${point.expense}-${point.income}`)
        }
        .width('100%')
        .height(TREND_MAX_HEIGHT + 24)
        .alignItems(VerticalAlign.Bottom)

        Row({ space: 14 }) {
          Text(`支出环比 ${this.momText(this.lastValue(false), this.prevValue(false))}`)
            .fontSize(11)
            .fontColor(this.momColor(this.lastValue(false), this.prevValue(false), false))
          Text(`收入环比 ${this.momText(this.lastValue(true), this.prevValue(true))}`)
            .fontSize(11)
            .fontColor(this.momColor(this.lastValue(true), this.prevValue(true), true))
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  build() {
    Column() {
      this.topBar()
      Scroll() {
        Column({ space: 12 }) {
          Column() {
            this.summaryRow()
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
          .backgroundColor(COLOR_CARD)
          .borderRadius(16)

          this.shareCard()
          this.trendCard()
          this.weekCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}

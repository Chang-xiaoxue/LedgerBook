import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import {
  BillItem,
  CategoryShare,
  MonthSummary,
  DateUtil,
  Money,
  TYPE_EXPENSE,
  RING_COLORS,
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_INCOME
} from '../model/LedgerModel';
import { LedgerDb } from '../db/LedgerDb';

/** 环形图的一段弧线 */
interface SegmentPath {
  commands: string;
  color: string;
}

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

@Entry
@Component
struct Stats {
  @State monthOffset: number = 0;
  @State summary: MonthSummary = { expense: 0, income: 0, balance: 0 };
  @State shares: CategoryShare[] = [];
  @State bars: BarItem[] = [];
  @State loaded: boolean = false;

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
    this.loaded = true;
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

  /** 把各分类占比换算成环形图的弧线路径，从 12 点方向顺时针排布 */
  buildRing(): SegmentPath[] {
    const segments: SegmentPath[] = [];
    const total: number = this.summary.expense;
    if (total <= 0 || this.shares.length === 0) {
      return segments;
    }
    const cx: number = RING_SIZE / 2;
    const cy: number = RING_SIZE / 2;
    let angle: number = -90;
    for (let i = 0; i < this.shares.length; i++) {
      const sweep: number = this.shares[i].amount / total * 360;
      const color: string = RING_COLORS[i % RING_COLORS.length];
      if (sweep >= 359) {
        // 只有一个分类占满整圈，用两段半圆拼出完整圆环
        segments.push({
          commands: `M ${cx} ${cy - RING_RADIUS} A ${RING_RADIUS} ${RING_RADIUS} 0 1 1 ${cx} ${cy + RING_RADIUS}` +
            ` A ${RING_RADIUS} ${RING_RADIUS} 0 1 1 ${cx} ${cy - RING_RADIUS}`,
          color: color
        });
        angle += sweep;
        continue;
      }
      const a1: number = angle * Math.PI / 180;
      const a2: number = (angle + sweep) * Math.PI / 180;
      const x1: number = cx + RING_RADIUS * Math.cos(a1);
      const y1: number = cy + RING_RADIUS * Math.sin(a1);
      const x2: number = cx + RING_RADIUS * Math.cos(a2);
      const y2: number = cy + RING_RADIUS * Math.sin(a2);
      segments.push({
        commands: `M ${x1.toFixed(2)} ${y1.toFixed(2)} A ${RING_RADIUS} ${RING_RADIUS} 0 0 1 ${x2.toFixed(2)} ${y2.toFixed(2)}`,
        color: color
      });
      angle += sweep;
    }
    return segments;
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
      Shape() {
        ForEach(this.buildRing(), (segment: SegmentPath) => {
          Path()
            .commands(segment.commands)
            .stroke(segment.color)
            .strokeWidth(RING_WIDTH)
            .strokeLineCap(LineCapStyle.Butt)
            .fillOpacity(0)
        }, (segment: SegmentPath) => segment.commands)
      }
      // 关键：显式指定 viewPort，让所有弧线共用同一套 0~180 坐标系。
      // 不给 viewPort 时，Path 会把自己的小弧线拉伸铺满整个组件，形状就乱了
      .viewPort({ x: 0, y: 0, width: RING_SIZE, height: RING_SIZE })
      .width(RING_SIZE)
      .height(RING_SIZE)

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

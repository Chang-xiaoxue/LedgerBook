import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import {
  AccountItem,
  BillDraft,
  CategoryItem,
  DateUtil,
  TYPE_EXPENSE,
  TYPE_INCOME,
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD
} from '../model/LedgerModel';
import { LedgerDb } from '../db/LedgerDb';

@Entry
@Component
struct AddBill {
  @State billType: number = TYPE_EXPENSE;
  @State amountText: string = '';
  @State categories: CategoryItem[] = [];
  @State accounts: AccountItem[] = [];
  @State categoryId: number = -1;
  @State accountId: number = -1;
  @State billDate: number = Date.now();
  @State remark: string = '';
  @State submitting: boolean = false;

  aboutToAppear(): void {
    this.loadCategories();
    this.loadAccounts();
  }

  async loadCategories(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      this.categories = await LedgerDb.queryCategories(context, this.billType);
      this.categoryId = this.categories.length > 0 ? this.categories[0].id : -1;
    } catch (err) {
      promptAction.showToast({ message: '分类加载失败' });
    }
  }

  async loadAccounts(): Promise<void> {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      this.accounts = await LedgerDb.queryAccounts(context);
      if (this.accountId < 0 && this.accounts.length > 0) {
        this.accountId = this.accounts[0].id;
      }
    } catch (err) {
      promptAction.showToast({ message: '账户加载失败' });
    }
  }

  switchType(type: number): void {
    if (this.billType === type) {
      return;
    }
    this.billType = type;
    this.categoryId = -1;
    this.loadCategories();
  }

  pickDate(): void {
    DatePickerDialog.show({
      start: new Date(2020, 0, 1),
      end: new Date(2099, 11, 31),
      selected: new Date(this.billDate),
      onDateAccept: (value: Date) => {
        this.billDate = value.getTime();
      }
    });
  }

  async save(): Promise<void> {
    if (this.submitting) {
      return;
    }
    const amount: number = Number(this.amountText);
    if (isNaN(amount) || amount <= 0) {
      promptAction.showToast({ message: '请输入大于 0 的金额' });
      return;
    }
    if (this.categoryId < 0) {
      promptAction.showToast({ message: '请选择分类' });
      return;
    }
    if (this.accountId < 0) {
      promptAction.showToast({ message: '请选择账户' });
      return;
    }
    this.submitting = true;
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const draft: BillDraft = {
        amount: amount,
        type: this.billType,
        categoryId: this.categoryId,
        accountId: this.accountId,
        date: this.billDate,
        remark: this.remark.trim()
      };
      await LedgerDb.addBill(context, draft);
      promptAction.showToast({ message: '已保存' });
      router.back();
    } catch (err) {
      promptAction.showToast({ message: '保存失败，请重试' });
      this.submitting = false;
      return;
    }
  }

  @Builder
  topBar() {
    Row() {
      Text('取消')
        .fontSize(15)
        .fontColor(COLOR_SUB)
        .onClick(() => {
          router.back();
        })
      Blank()
      Text(this.billType === TYPE_EXPENSE ? '记支出' : '记收入')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(COLOR_TEXT)
      Blank()
      Text('保存')
        .fontSize(15)
        .fontColor(COLOR_PRIMARY)
        .fontWeight(FontWeight.Medium)
        .onClick(() => {
          this.save();
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
  }

  @Builder
  typeSwitch() {
    Row() {
      Text('支出')
        .fontSize(14)
        .layoutWeight(1)
        .height(34)
        .textAlign(TextAlign.Center)
        .borderRadius(8)
        .backgroundColor(this.billType === TYPE_EXPENSE ? COLOR_CARD : Color.Transparent)
        .fontColor(this.billType === TYPE_EXPENSE ? COLOR_TEXT : COLOR_SUB)
        .fontWeight(this.billType === TYPE_EXPENSE ? FontWeight.Medium : FontWeight.Normal)
        .onClick(() => {
          this.switchType(TYPE_EXPENSE);
        })
      Text('收入')
        .fontSize(14)
        .layoutWeight(1)
        .height(34)
        .textAlign(TextAlign.Center)
        .borderRadius(8)
        .backgroundColor(this.billType === TYPE_INCOME ? COLOR_CARD : Color.Transparent)
        .fontColor(this.billType === TYPE_INCOME ? COLOR_TEXT : COLOR_SUB)
        .fontWeight(this.billType === TYPE_INCOME ? FontWeight.Medium : FontWeight.Normal)
        .onClick(() => {
          this.switchType(TYPE_INCOME);
        })
    }
    .width('100%')
    .padding(3)
    .backgroundColor('#E9ECF2')
    .borderRadius(10)
  }

  @Builder
  amountInput() {
    Row({ space: 6 }) {
      Text('¥')
        .fontSize(24)
        .fontColor(COLOR_TEXT)
        .fontWeight(FontWeight.Medium)
      TextInput({ text: this.amountText, placeholder: '0.00' })
        .id('amount_field')
        .type(InputType.NUMBER_DECIMAL)
        .placeholderColor('#C4C9D2')
        .placeholderFont({ size: 24 })
        .fontSize(30)
        .fontWeight(FontWeight.Bold)
        .fontColor(COLOR_TEXT)
        .backgroundColor(Color.Transparent)
        .padding({ left: 0 })
        .layoutWeight(1)
        .height(56)
        // 进页面即聚焦，键盘直接弹出
        .defaultFocus(true)
        // 点击输入框本身立刻获焦并拉起键盘
        .focusOnTouch(true)
        .enableKeyboardOnFocus(true)
        .onChange((value: string) => {
          this.amountText = value;
        })
    }
    .width('100%')
    .padding({ left: 4 })
    // 点「¥」或空白区域也能聚焦到金额输入框
    .onClick(() => {
      this.getUIContext().getFocusController().requestFocus('amount_field');
    })
  }

  @Builder
  sectionTitle(title: string) {
    Text(title)
      .fontSize(12)
      .fontColor(COLOR_SUB)
      .margin({ top: 18, bottom: 8 })
  }

  @Builder
  categoryGrid() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
      ForEach(this.categories, (item: CategoryItem) => {
        Column({ space: 4 }) {
          Text(item.icon)
            .fontSize(20)
          Text(item.name)
            .fontSize(12)
            .fontColor(this.categoryId === item.id ? COLOR_PRIMARY : COLOR_TEXT)
        }
        .width(72)
        .height(66)
        .justifyContent(FlexAlign.Center)
        .margin({ right: 8, bottom: 8 })
        .borderRadius(12)
        .backgroundColor(this.categoryId === item.id ? '#E8EFFF' : '#F2F4F8')
        .border({ width: this.categoryId === item.id ? 1.5 : 0, color: COLOR_PRIMARY })
        .onClick(() => {
          this.categoryId = item.id;
        })
      }, (item: CategoryItem) => `${item.id}`)
    }
    .width('100%')
  }

  @Builder
  accountRow() {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(this.accounts, (item: AccountItem) => {
        Text(item.name)
          .fontSize(13)
          .fontColor(this.accountId === item.id ? Color.White : COLOR_TEXT)
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .margin({ right: 8, bottom: 8 })
          .borderRadius(16)
          .backgroundColor(this.accountId === item.id ? COLOR_PRIMARY : '#F2F4F8')
          .onClick(() => {
            this.accountId = item.id;
          })
      }, (item: AccountItem) => `${item.id}`)
    }
    .width('100%')
  }

  @Builder
  dateRow() {
    Row() {
      Text('日期')
        .fontSize(14)
        .fontColor(COLOR_TEXT)
      Blank()
      Text(DateUtil.fullDate(this.billDate))
        .fontSize(14)
        .fontColor(COLOR_SUB)
      Text('›')
        .fontSize(18)
        .fontColor('#C4C9D2')
        .margin({ left: 6 })
    }
    .width('100%')
    .height(50)
    .onClick(() => {
      this.pickDate();
    })
  }

  build() {
    Column() {
      this.topBar()
      Scroll() {
        Column() {
          this.typeSwitch()
          this.amountInput()
          this.sectionTitle('分类')
          this.categoryGrid()
          this.sectionTitle('账户')
          this.accountRow()
          this.sectionTitle('备注')
          TextInput({ text: this.remark, placeholder: '选填，比如「和同事吃午饭」' })
            .fontSize(14)
            .placeholderColor('#C4C9D2')
            .backgroundColor('#F2F4F8')
            .borderRadius(10)
            .height(46)
            .padding({ left: 12, right: 12 })
            .focusOnTouch(true)
            .enableKeyboardOnFocus(true)
            .onChange((value: string) => {
              this.remark = value;
            })
          this.dateRow()
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 24 })
        .backgroundColor(COLOR_CARD)
        .borderRadius(16)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: 12 })
      .scrollBar(BarState.Off)

      Button(this.submitting ? '保存中…' : '保存')
        .width('100%')
        .height(48)
        .borderRadius(24)
        .backgroundColor(COLOR_PRIMARY)
        .fontSize(16)
        .fontColor(Color.White)
        .enabled(!this.submitting)
        .margin({ left: 16, right: 16, bottom: 20 })
        .onClick(() => {
          this.save();
        })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 0, right: 0 })
    .backgroundColor(COLOR_BG)
  }
}

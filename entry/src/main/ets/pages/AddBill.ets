import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { buffer as BufferUtil } from '@kit.ArkTS';
import {
  AccountItem,
  BillDraft,
  CategoryItem,
  DateUtil,
  ACCOUNT_SEEDS,
  CATEGORY_SEEDS,
  QUICK_AMOUNTS,
  QUICK_REMARKS,
  TYPE_EXPENSE,
  TYPE_INCOME,
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_DANGER
} from '../model/LedgerModel';
import { LedgerDb } from '../db/LedgerDb';

/** 从首页明细传入的编辑参数，editId 存在即表示编辑已有账单 */
interface EditParams {
  editId?: number;
  amount?: number;
  type?: number;
  categoryId?: number;
  accountId?: number;
  date?: number;
  remark?: string;
}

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
  /** 账单照片 data URL，空串表示没有照片 */
  @State photo: string = '';
  @State submitting: boolean = false;
  /** -1 表示新增，其余为正在编辑的账单 id */
  @State editId: number = -1;

  aboutToAppear(): void {
    console.info('[LedgerBook] add page appear');
    this.applyEditParams();
    // 先用预置数据把分类/账户铺出来，保证任何时候都有可点的选项，
    // 数据库可用时再异步刷新覆盖，界面不依赖数据库是否就绪
    this.applySeedCategories();
    this.applySeedAccounts();
    this.loadCategories();
    this.loadAccounts();
  }

  /** 从分类管理返回时刷新分类，新增/删除的分类立即生效 */
  onPageShow(): void {
    this.loadCategories();
  }

  /** 编辑模式：直接用首页传过来的账单字段回填表单，不再查库 */
  applyEditParams(): void {
    let params: EditParams | undefined = undefined;
    try {
      params = router.getParams() as EditParams;
    } catch (err) {
      params = undefined;
    }
    if (params === undefined || params.editId === undefined) {
      return;
    }
    this.editId = params.editId;
    this.billType = params.type === undefined ? TYPE_EXPENSE : params.type;
    this.amountText = params.amount === undefined ? '' : params.amount.toFixed(2);
    this.categoryId = params.categoryId === undefined ? -1 : params.categoryId;
    this.accountId = params.accountId === undefined ? -1 : params.accountId;
    this.billDate = params.date === undefined ? Date.now() : params.date;
    this.remark = params.remark === undefined ? '' : params.remark;
    this.loadPhoto();
    console.info(`[LedgerBook] edit mode id=${this.editId} categoryId=${this.categoryId}`);
  }

  /** 编辑模式：照片不进列表接口，这里再按 id 单独取一次 */
  async loadPhoto(): Promise<void> {
    if (this.editId < 0) {
      return;
    }
    try {
      const context = this.obtainContext();
      const data: string = await LedgerDb.queryBillImage(context, this.editId);
      this.photo = data;
    } catch (err) {
      // 没有照片或取图失败时不打扰用户，按无照片处理
    }
  }

  /** 从相册选一张照片，长边压到 720 存为 JPEG，再转 base64 */
  async pickPhoto(): Promise<void> {
    try {
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const result: photoAccessHelper.PhotoSelectResult = await picker.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      });
      if (result.photoUris.length === 0) {
        return;
      }
      const file: fs.File = fs.openSync(result.photoUris[0], fs.OpenMode.READ_ONLY);
      const source: image.ImageSource = image.createImageSource(file.fd);
      const info: image.ImageInfo = await source.getImageInfo();
      const maxSide: number = 720;
      const longSide: number = Math.max(info.size.width, info.size.height);
      const scale: number = longSide > maxSide ? maxSide / longSide : 1;
      const pixelMap: image.PixelMap = await source.createPixelMap({
        desiredSize: {
          width: Math.max(1, Math.round(info.size.width * scale)),
          height: Math.max(1, Math.round(info.size.height * scale))
        }
      });
      const packer: image.ImagePacker = image.createImagePacker();
      const buffer: ArrayBuffer = await packer.packing(pixelMap, { format: 'image/jpeg', quality: 60 });
      fs.closeSync(file);
      await pixelMap.release();
      await source.release();
      await packer.release();
      const base64: string = BufferUtil.from(buffer).toString('base64');
      this.photo = `data:image/jpeg;base64,${base64}`;
      console.info(`[LedgerBook] bill photo picked length=${base64.length}`);
    } catch (err) {
      console.error(`[LedgerBook] pick photo failed: ${(err as Error).message}`);
      promptAction.showToast({ message: '选择照片失败，请重试' });
    }
  }

  /** 用预置分类填充当前收支类型的可选项 */
  applySeedCategories(): void {
    const list: CategoryItem[] = [];
    for (let i = 0; i < CATEGORY_SEEDS.length; i++) {
      if (CATEGORY_SEEDS[i].type === this.billType) {
        list.push({ id: i + 1, name: CATEGORY_SEEDS[i].name, icon: CATEGORY_SEEDS[i].icon });
      }
    }
    this.categories = list;
    if (this.categoryId < 0 && list.length > 0) {
      this.categoryId = list[0].id;
    }
    console.info(`[LedgerBook] seed categories=${list.length} categoryId=${this.categoryId}`);
  }

  applySeedAccounts(): void {
    const list: AccountItem[] = [];
    for (let i = 0; i < ACCOUNT_SEEDS.length; i++) {
      list.push({ id: i + 1, name: ACCOUNT_SEEDS[i].name });
    }
    this.accounts = list;
    if (this.accountId < 0 && list.length > 0) {
      this.accountId = list[0].id;
    }
  }

  /** 预览器里可能拿不到 AbilityContext，此时数据层会自动走内存模式 */
  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  async loadCategories(): Promise<void> {
    try {
      const context = this.obtainContext();
      const list: CategoryItem[] = await LedgerDb.queryCategories(context, this.billType);
      console.info(`[LedgerBook] db categories=${list.length}`);
      if (list.length > 0) {
        this.categories = list;
        let exists: boolean = false;
        for (let i = 0; i < list.length; i++) {
          if (list[i].id === this.categoryId) {
            exists = true;
          }
        }
        if (!exists) {
          this.categoryId = list[0].id;
        }
      }
    } catch (err) {
      // 已用预置数据兜底，这里不再打扰用户
    }
  }

  goCategoryMgr(): void {
    router.pushUrl({ url: 'pages/CategoryMgr', params: { type: this.billType } });
  }

  async loadAccounts(): Promise<void> {
    try {
      const context = this.obtainContext();
      const list: AccountItem[] = await LedgerDb.queryAccounts(context);
      if (list.length > 0) {
        this.accounts = list;
        if (this.accountId < 0) {
          this.accountId = list[0].id;
        }
      }
    } catch (err) {
      // 已用预置数据兜底，这里不再打扰用户
    }
  }

  switchType(type: number): void {
    if (this.billType === type) {
      return;
    }
    this.billType = type;
    this.categoryId = -1;
    this.applySeedCategories();
    this.loadCategories();
  }

  /** 按固定列数切行，避免 Flex 换行在预览器里高度塌陷导致点不到 */
  chunkCategories(list: CategoryItem[], size: number): CategoryItem[][] {
    const rows: CategoryItem[][] = [];
    let row: CategoryItem[] = [];
    for (let i = 0; i < list.length; i++) {
      row.push(list[i]);
      if (row.length === size) {
        rows.push(row);
        row = [];
      }
    }
    if (row.length > 0) {
      rows.push(row);
    }
    return rows;
  }

  chunkStrings(list: string[], size: number): string[][] {
    const rows: string[][] = [];
    let row: string[] = [];
    for (let i = 0; i < list.length; i++) {
      row.push(list[i]);
      if (row.length === size) {
        rows.push(row);
        row = [];
      }
    }
    if (row.length > 0) {
      rows.push(row);
    }
    return rows;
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
    console.info(`[LedgerBook] save hit amount=${this.amountText} categoryId=${this.categoryId} accountId=${this.accountId}`);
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
      const context = this.obtainContext();
      const draft: BillDraft = {
        amount: amount,
        type: this.billType,
        categoryId: this.categoryId,
        accountId: this.accountId,
        date: this.billDate,
        remark: this.remark.trim(),
        image: this.photo
      };
      if (this.editId >= 0) {
        await LedgerDb.updateBill(context, this.editId, draft);
        promptAction.showToast({ message: '已修改' });
      } else {
        await LedgerDb.addBill(context, draft);
        promptAction.showToast({ message: '已保存' });
      }
      router.back();
    } catch (err) {
      promptAction.showToast({ message: `保存失败：${(err as Error).message}` });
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
      Text(this.editId >= 0 ? '编辑账单' : (this.billType === TYPE_EXPENSE ? '记支出' : '记收入'))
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

  /** 常用金额，点一下直接填入（预览器无输入法时也能记账） */
  @Builder
  quickAmounts() {
    Row({ space: 8 }) {
      ForEach(QUICK_AMOUNTS, (value: number) => {
        Button(`${value}`, { type: ButtonType.Normal })
          .fontSize(13)
          .fontColor('#4A5160')
          .height(32)
          .padding({ left: 14, right: 14 })
          .backgroundColor('#F2F4F8')
          .borderRadius(16)
          .stateEffect(true)
          .onClick(() => {
            this.amountText = `${value}`;
          })
      }, (value: number) => `${value}`)
    }
    .width('100%')
    .margin({ top: 10 })
  }

  /** 常用备注，点选填入，再点取消 */
  @Builder
  quickRemarks() {
    Column({ space: 8 }) {
      ForEach(this.chunkStrings(QUICK_REMARKS, 4), (row: string[], rowIndex: number) => {
        Row({ space: 8 }) {
          ForEach(row, (tag: string) => {
            Button(tag, { type: ButtonType.Normal })
              .fontSize(12)
              .fontColor(this.remark === tag ? Color.White : COLOR_SUB)
              .height(28)
              .padding({ left: 12, right: 12 })
              .borderRadius(14)
              .backgroundColor(this.remark === tag ? COLOR_PRIMARY : '#F2F4F8')
              .stateEffect(true)
              .onClick(() => {
                this.remark = this.remark === tag ? '' : tag;
              })
          }, (tag: string) => tag)
        }
        .width('100%')
      }, (row: string[], rowIndex: number) => `remark-row-${rowIndex}`)
    }
    .width('100%')
    .margin({ top: 8 })
    .alignItems(HorizontalAlign.Start)
  }

  /** 账单照片：一张，点图更换，下方可删除 */
  @Builder
  photoSection() {
    Column({ space: 8 }) {
      if (this.photo.length > 0) {
        Image(this.photo)
          .width('100%')
          .height(150)
          .objectFit(ImageFit.Cover)
          .borderRadius(10)
          .onClick(() => {
            this.pickPhoto();
          })

        Row({ space: 18 }) {
          Text('更换照片')
            .fontSize(12)
            .fontColor(COLOR_PRIMARY)
            .onClick(() => {
              this.pickPhoto();
            })
          Text('删除照片')
            .fontSize(12)
            .fontColor(COLOR_DANGER)
            .onClick(() => {
              this.photo = '';
            })
        }
        .width('100%')
      } else {
        Column({ space: 4 }) {
          Text('＋')
            .fontSize(22)
            .fontColor(COLOR_SUB)
          Text('添加照片（选填）')
            .fontSize(12)
            .fontColor(COLOR_SUB)
        }
        .width('100%')
        .height(96)
        .justifyContent(FlexAlign.Center)
        .backgroundColor('#F2F4F8')
        .borderRadius(10)
        .onClick(() => {
          this.pickPhoto();
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 当前选中的分类名，用于确认点击是否真的生效 */
  selectedCategoryName(): string {
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].id === this.categoryId) {
        return this.categories[i].name;
      }
    }
    return this.categories.length === 0 ? '无数据' : '未选择';
  }

  @Builder
  categoryHeader() {
    Row() {
      Text('分类')
        .fontSize(12)
        .fontColor(COLOR_SUB)
      Button('管理')
        .fontSize(11)
        .fontColor(COLOR_PRIMARY)
        .backgroundColor('#EEF3FF')
        .height(24)
        .width(46)
        .padding({ left: 0, right: 0 })
        .borderRadius(12)
        .margin({ left: 8 })
        .onClick(() => {
          this.goCategoryMgr();
        })
      Blank()
      Text(`已选 ${this.selectedCategoryName()}`)
        .fontSize(12)
        .fontColor(COLOR_PRIMARY)
    }
    .width('100%')
    .margin({ top: 18, bottom: 8 })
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
    Column({ space: 8 }) {
      ForEach(this.chunkCategories(this.categories, 4), (row: CategoryItem[], rowIndex: number) => {
        Row({ space: 8 }) {
          ForEach(row, (item: CategoryItem) => {
            Button({ type: ButtonType.Normal }) {
              Column({ space: 4 }) {
                Text(item.icon)
                  .fontSize(20)
                Text(item.name)
                  .fontSize(12)
                  .fontColor(this.categoryId === item.id ? Color.White : COLOR_TEXT)
              }
              .justifyContent(FlexAlign.Center)
            }
            .width(68)
            .height(64)
            .padding(0)
            .borderRadius(12)
            .backgroundColor(this.categoryId === item.id ? COLOR_PRIMARY : '#F2F4F8')
            .stateEffect(true)
            .onClick(() => {
              this.categoryId = item.id;
              console.info(`[LedgerBook] pick category id=${item.id} name=${item.name}`);
              promptAction.showToast({ message: `已选择 ${item.name}` });
            })
          }, (item: CategoryItem) => `${item.id}`)
        }
        .width('100%')
      }, (row: CategoryItem[], rowIndex: number) => {
        // 行 key 必须包含该行分类 id：只按行号做 key 时，新增分类不会触发该行重建
        let ids: string = '';
        for (let i = 0; i < row.length; i++) {
          ids += `${row[i].id}-`;
        }
        return `category-row-${rowIndex}-${ids}`;
      })

      if (this.categories.length === 0) {
        Text('分类数据未加载成功')
          .fontSize(12)
          .fontColor('#E5484D')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  accountRow() {
    Row({ space: 8 }) {
      ForEach(this.accounts, (item: AccountItem) => {
        Button(item.name, { type: ButtonType.Normal })
          .fontSize(13)
          .fontColor(this.accountId === item.id ? Color.White : COLOR_TEXT)
          .height(30)
          .padding({ left: 14, right: 14 })
          .borderRadius(15)
          .backgroundColor(this.accountId === item.id ? COLOR_PRIMARY : '#F2F4F8')
          .stateEffect(true)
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

      // 内容区统一用外层 padding 控制左右留白，避免依赖 calc() 宽度
      Column() {
        // 金额与分类放在固定区域，不进 Scroll：
        // 预览器里滚动容器可能拦截点击，分类必须在任何环境下都能点
        Column() {
          this.typeSwitch()
          this.amountInput()
          this.quickAmounts()
          this.categoryHeader()
          this.categoryGrid()
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 14 })
        .backgroundColor(COLOR_CARD)
        .borderRadius(16)

        Scroll() {
          Column() {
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
            this.quickRemarks()
            this.sectionTitle('照片')
            this.photoSection()
            this.dateRow()
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 20 })
          .backgroundColor(COLOR_CARD)
          .borderRadius(16)
        }
        .layoutWeight(1)
        .width('100%')
        .margin({ top: 12 })
        .scrollBar(BarState.Off)

        Button(this.submitting ? '保存中…' : '保存')
          .width('100%')
          .height(48)
          .borderRadius(24)
          .backgroundColor(COLOR_PRIMARY)
          .fontSize(16)
          .fontColor(Color.White)
          .enabled(!this.submitting)
          .margin({ top: 12, bottom: 16 })
          .onClick(() => {
            this.save();
          })
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 12, right: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}

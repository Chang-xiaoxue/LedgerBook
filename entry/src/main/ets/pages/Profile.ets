import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { buffer as BufferUtil } from '@kit.ArkTS';
import { ProfileApi, UserProfile, ReportResult } from '../service/ProfileApi';
import { AuthStore } from '../service/AuthApi';
import {
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_DANGER
} from '../model/LedgerModel';

@Entry
@Component
struct ProfilePage {
  @State nickname: string = '';
  @State avatar: string = '';
  @State signature: string = '';
  @State gender: string = '';
  @State birthday: string = '';
  @State accountEmail: string = '';
  @State loaded: boolean = false;
  @State saving: boolean = false;
  @State reporting: boolean = false;

  aboutToAppear(): void {
    this.loadProfile();
  }

  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  async loadProfile(): Promise<void> {
    try {
      const profile: UserProfile = await ProfileApi.get(this.obtainContext());
      this.nickname = profile.nickname;
      this.avatar = profile.avatar;
      this.signature = profile.signature;
      this.gender = profile.gender;
      this.birthday = profile.birthday;
      this.accountEmail = profile.email;
    } catch (err) {
      promptAction.showToast({ message: (err as Error).message });
    }
    this.loaded = true;
  }

  pad2(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  /** 头像占位文字：昵称首字，没有昵称就用邮箱首字母 */
  avatarText(): string {
    if (this.nickname.length > 0) {
      return this.nickname.substring(0, 1).toUpperCase();
    }
    if (this.accountEmail.length > 0) {
      return this.accountEmail.substring(0, 1).toUpperCase();
    }
    return '记';
  }

  displayName(): string {
    return this.nickname.length > 0 ? this.nickname : '未设置昵称';
  }

  /** 从相册选图，居中裁成正方形并压缩为 256×256 的 JPEG，再转 base64 */
  async pickAvatar(): Promise<void> {
    try {
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const result: photoAccessHelper.PhotoSelectResult = await picker.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      });
      if (result.photoUris.length === 0) {
        return;
      }
      const uri: string = result.photoUris[0];
      const file: fs.File = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      const source: image.ImageSource = image.createImageSource(file.fd);
      const info: image.ImageInfo = await source.getImageInfo();
      const side: number = Math.min(info.size.width, info.size.height);
      const pixelMap: image.PixelMap = await source.createPixelMap({
        desiredRegion: {
          size: { width: side, height: side },
          x: Math.floor((info.size.width - side) / 2),
          y: Math.floor((info.size.height - side) / 2)
        },
        desiredSize: { width: 256, height: 256 }
      });
      const packer: image.ImagePacker = image.createImagePacker();
      const buffer: ArrayBuffer = await packer.packing(pixelMap, { format: 'image/jpeg', quality: 70 });
      fs.closeSync(file);
      await pixelMap.release();
      await source.release();
      await packer.release();
      const base64: string = BufferUtil.from(buffer).toString('base64');
      this.avatar = `data:image/jpeg;base64,${base64}`;
    } catch (err) {
      console.error(`[LedgerBook] pick avatar failed: ${(err as Error).message}`);
      promptAction.showToast({ message: '选择头像失败，请重试' });
    }
  }

  birthdayDate(): Date {
    if (/^\d{4}-\d{2}-\d{2}$/.test(this.birthday)) {
      const parts: string[] = this.birthday.split('-');
      return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
    }
    return new Date(2000, 0, 1);
  }

  openBirthday(): void {
    DatePickerDialog.show({
      start: new Date(1950, 0, 1),
      end: new Date(),
      selected: this.birthdayDate(),
      onDateAccept: (value: Date) => {
        this.birthday = `${value.getFullYear()}-${this.pad2(value.getMonth() + 1)}-${this.pad2(value.getDate())}`;
      }
    });
  }

  async save(): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    try {
      await ProfileApi.update(this.obtainContext(), this.nickname, this.avatar,
        this.signature, this.gender, this.birthday);
      promptAction.showToast({ message: '资料已保存' });
    } catch (err) {
      promptAction.showToast({ message: (err as Error).message });
    }
    this.saving = false;
  }

  /** 上一个自然月的 YYYY-MM */
  lastMonthKey(): string {
    const now: Date = new Date();
    let year: number = now.getFullYear();
    let index: number = now.getMonth() - 1;
    if (index < 0) {
      index = 11;
      year -= 1;
    }
    const mon: number = index + 1;
    return `${year}-${this.pad2(mon)}`;
  }

  /** 请服务端把上月收支报告发到注册邮箱 */
  async sendReport(): Promise<void> {
    if (this.reporting) {
      return;
    }
    this.reporting = true;
    try {
      const month: string = this.lastMonthKey();
      const result: ReportResult = await ProfileApi.sendReport(this.obtainContext(), month);
      const tip: string = result.delivered ?
        `${result.label}报告已发送，请查收邮箱` : `${result.label}报告已生成（邮件未投递）`;
      promptAction.showToast({ message: tip });
    } catch (err) {
      promptAction.showToast({ message: (err as Error).message });
    }
    this.reporting = false;
  }

  async logout(): Promise<void> {
    const context = this.obtainContext();
    if (context !== undefined) {
      await AuthStore.clear(context);
    }
    console.info('[LedgerBook] logout');
    router.replaceUrl({ url: 'pages/Login' });
  }

  confirmLogout(): void {
    AlertDialog.show({
      title: '退出登录',
      message: '退出后需要重新输入账号和密码',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '退出',
        fontColor: COLOR_DANGER,
        action: () => {
          this.logout();
        }
      }
    });
  }

  @Builder
  genderChip(label: string, value: string) {
    Text(label)
      .fontSize(13)
      .fontColor(this.gender === value ? Color.White : COLOR_TEXT)
      .backgroundColor(this.gender === value ? COLOR_PRIMARY : '#F2F3F5')
      .padding({ left: 20, right: 20, top: 8, bottom: 8 })
      .borderRadius(16)
      .onClick(() => {
        this.gender = value;
      })
  }

  @Builder
  avatarBlock() {
    Column({ space: 10 }) {
      Stack() {
        if (this.avatar.length > 0) {
          Image(this.avatar)
            .width(88)
            .height(88)
            .borderRadius(44)
            .objectFit(ImageFit.Cover)
        } else {
          Text(this.avatarText())
            .fontSize(32)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
        }
      }
      .width(88)
      .height(88)
      .borderRadius(44)
      .backgroundColor(COLOR_PRIMARY)
      .onClick(() => {
        this.pickAvatar();
      })

      Text('点击更换头像')
        .fontSize(12)
        .fontColor(COLOR_PRIMARY)
        .onClick(() => {
          this.pickAvatar();
        })
      Text(this.accountEmail)
        .fontSize(11)
        .fontColor(COLOR_SUB)
    }
    .width('100%')
    .padding({ top: 22, bottom: 20 })
  }

  @Builder
  formCard() {
    Column({ space: 18 }) {
      Column({ space: 8 }) {
        Text('昵称')
          .fontSize(12)
          .fontColor(COLOR_SUB)
          .width('100%')
        TextInput({ text: this.nickname, placeholder: '给自己起个名字（最多 20 字）' })
          .maxLength(20)
          .height(42)
          .backgroundColor('#F2F3F5')
          .borderRadius(10)
          .fontSize(14)
          .onChange((value: string) => {
            this.nickname = value;
          })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Column({ space: 8 }) {
        Text('性别')
          .fontSize(12)
          .fontColor(COLOR_SUB)
          .width('100%')
        Row({ space: 10 }) {
          this.genderChip('男', 'male')
          this.genderChip('女', 'female')
          this.genderChip('保密', 'secret')
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Column({ space: 8 }) {
        Text('生日')
          .fontSize(12)
          .fontColor(COLOR_SUB)
          .width('100%')
        Row() {
          Text(this.birthday.length > 0 ? this.birthday : '未设置')
            .fontSize(14)
            .fontColor(this.birthday.length > 0 ? COLOR_TEXT : COLOR_SUB)
          Blank()
          Text('选择')
            .fontSize(13)
            .fontColor(COLOR_PRIMARY)
        }
        .width('100%')
        .height(42)
        .padding({ left: 12, right: 12 })
        .backgroundColor('#F2F3F5')
        .borderRadius(10)
        .onClick(() => {
          this.openBirthday();
        })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Column({ space: 8 }) {
        Row() {
          Text('个性签名')
            .fontSize(12)
            .fontColor(COLOR_SUB)
          Blank()
          Text(`${this.signature.length}/50`)
            .fontSize(11)
            .fontColor(COLOR_SUB)
        }
        .width('100%')
        TextArea({ text: this.signature, placeholder: '写一句介绍自己（最多 50 字）' })
          .maxLength(50)
          .height(80)
          .backgroundColor('#F2F3F5')
          .borderRadius(10)
          .fontSize(14)
          .onChange((value: string) => {
            this.signature = value;
          })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(26)
          .fontColor(COLOR_TEXT)
          .padding({ left: 12, right: 12 })
          .onClick(() => {
            router.back();
          })
        Text('个人信息')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
        Blank()
        Text(this.saving ? '保存中' : '保存')
          .fontSize(14)
          .fontColor(this.saving ? COLOR_SUB : COLOR_PRIMARY)
          .padding({ left: 12, right: 16 })
          .onClick(() => {
            this.save();
          })
      }
      .width('100%')
      .height(52)

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 6 }) {
            this.avatarBlock()
          }
          .width('100%')
          .backgroundColor(COLOR_CARD)
          .borderRadius(16)

          this.formCard()

          Button(this.saving ? '保存中…' : '保存资料')
            .width('100%')
            .height(44)
            .fontSize(15)
            .backgroundColor(this.saving ? '#9DB7F5' : COLOR_PRIMARY)
            .borderRadius(22)
            .enabled(!this.saving)
            .onClick(() => {
              this.save();
            })

          Button(this.reporting ? '发送中…' : '发送上月收支报告')
            .width('100%')
            .height(44)
            .fontSize(15)
            .fontColor(COLOR_PRIMARY)
            .backgroundColor(COLOR_CARD)
            .borderRadius(22)
            .enabled(!this.reporting)
            .onClick(() => {
              this.sendReport();
            })

          Button('退出登录')
            .width('100%')
            .height(44)
            .fontSize(15)
            .fontColor(COLOR_DANGER)
            .backgroundColor(COLOR_CARD)
            .borderRadius(22)
            .onClick(() => {
              this.confirmLogout();
            })

          Text('昵称、头像、性别、生日和个性签名都保存在服务端数据库')
            .fontSize(11)
            .fontColor(COLOR_SUB)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 4, bottom: 20 })
        }
        .padding({ left: 14, right: 14, top: 4 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}

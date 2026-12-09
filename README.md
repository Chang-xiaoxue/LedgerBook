# 记账本 LedgerBook

基于 HarmonyOS NEXT（ArkTS / ArkUI）的个人记账应用，配套 Node.js 后端负责账号、账本数据与邮件报告。App 端只负责交互与渲染，账单、分类、预算全部保存在服务端 SQLite，按登录账号隔离。

<p>
  <img src="docs/screenshots/图5-5-首页.jpeg" width="230" alt="首页：收支汇总、预算提醒、按日账单" />
  <img src="docs/screenshots/图5-10-支出构成.jpeg" width="230" alt="统计：支出构成环形图、6 个月趋势、环比" />
  <img src="docs/screenshots/图5-12-预算设置.jpeg" width="230" alt="预算：整月总预算与分类预算" />
</p>

> 截图来自模拟器，测试账号在 2026-12 的示例数据：支出 ¥204.50、收入 ¥1000.00，分类预算 餐饮 50 / 购物 100 / 医疗 10。

## 功能特性

### 账号与安全

- 邮箱验证码注册：真实 SMTP 发信，验证码 10 分钟有效，同一邮箱 60 秒内不可重复发送
- 邮箱或手机号 + 密码登录，会话 token 7 天有效，过期后自动清理
- 忘记密码：邮箱验证码重置，重置成功后作废该用户全部登录态
- 密码强度实时分级（简单 / 中级 / 高级），低于中级不允许注册；服务端用 scrypt 加盐哈希，不存明文
- 个人资料：昵称、头像、个性签名、性别、生日

### 记账

- 收支新增 / 编辑 / 删除：金额、类型、分类、账户、日期、备注
- 每笔账单可附一张照片，列表用相机图标标注，编辑时可替换或删除
- 14 个内置分类 + 自定义分类（可选图标、可改名、可删除；分类下还有账单时禁止删除）
- 首页按月浏览，按日分组并显示当日净额小计，左滑删除、按钮进入编辑

### 统计

- 月度支出 / 收入 / 结余汇总
- 支出构成环形图（Canvas 2D 自绘，不依赖第三方图表库）
- 近 7 天支出柱状图（窗口可跨月）
- 近 6 个月收支趋势图 + 支出 / 收入环比

### 预算与报告

- 整月总预算 + 分类预算，首页显示使用进度、剩余额度或超支金额
- 分类用量达到 80% 橙色提醒，达到或超过 100% 红色显示超支金额
- 月度收支报告邮件（HTML）：收支汇总、分类 Top 5、预算使用、环比变化
- 每月 1 日 8 点后自动补发上月报告，也可在接口层手动触发；`report_log` 保证同一用户同一月份只发一次

### 数据隔离

- 账单、分类、预算、报告记录都带 `user_id`，所有查询强制按当前登录用户过滤
- App 本地只用 preferences 保存 `token` 和 `email`，不缓存账单数据

## 技术栈

| 端 | 技术 |
|---|---|
| App | HarmonyOS 6.0.2(22)、ArkTS、ArkUI、`@kit.NetworkKit`(http)、`@kit.ArkData`(preferences)、Canvas 2D |
| 后端 | Node.js 22+、Express 4、`node:sqlite`、nodemailer、dotenv |

> 后端使用 Node 22 内置的 `node:sqlite`（实验特性），启动时必须带 `--experimental-sqlite`，`npm start` 已经写好。

## 系统架构

```
┌───────────────────────── HarmonyOS App (ArkTS / ArkUI) ─────────────────────────┐
│ pages/     Login·Register·ResetPassword·Index(明细)·AddBill·Stats·Search         │
│            Budget·CategoryMgr·Profile                                           │
│ db/        LedgerDb.ets        账本数据入口（入参校验 + 转发）                    │
│ service/   AuthApi·LedgerApi·ProfileApi   HTTP 封装、Bearer token 注入            │
│ model/     LedgerModel·AuthModel  数据模型、日期/金额工具、密码强度规则            │
└───────────────────────────────────────┬─────────────────────────────────────────┘
                                        │ HTTP + JSON（Authorization: Bearer <token>）
┌───────────────────────────────────────▼─────────────────────────────────────────┐
│                        Node.js + Express（server/src）                           │
│ server.js    账号接口、鉴权中间件、健康检查                                        │
│ ledger.js    账单·分类·预算接口，建表与老库迁移                                     │
│ report.js    月报构建 / HTML 渲染 / 发送 / 每月调度                                 │
│ password.js  scrypt 加盐哈希与密码强度                                             │
│ mailer.js    nodemailer 封装（验证码、月报共用）                                    │
└───────────────────────────────────────┬─────────────────────────────────────────┘
                                        │ node:sqlite（单文件）
                                        ▼
                      server/data/auth.db（7 张表，业务表按 user_id 隔离）
```

| 层 | 职责 | 说明 |
|---|---|---|
| 页面层 `pages/` | 布局、交互、状态 | 不直接拼 SQL / URL，统一走数据层 |
| 数据入口 `db/LedgerDb.ets` | 参数校验 + 接口转发 | 界面层调用方式与服务端实现解耦 |
| 接口层 `service/` | HTTP、超时、错误映射 | 统一解析 `{ok, data, message}` 信封 |
| 服务端路由 | 参数校验、鉴权、聚合计算 | 分类名称与图标由服务端补齐，避免两端定义漂移 |
| 存储层 | SQLite 单文件 | 启动时自动建表与迁移 |

## 目录结构

```
LedgerBook/
├── AppScope/                       # 应用级配置
├── docs/                           # 项目报告、架构图与界面截图
├── entry/                          # 主模块
│   └── src/main/ets/
│       ├── pages/                  # Login / Register / ResetPassword / Index / AddBill
│       │                           # Stats / Search / Budget / CategoryMgr / Profile
│       ├── model/                  # LedgerModel（模型与工具）、AuthModel（地址与校验规则）
│       ├── db/LedgerDb.ets         # 账本数据入口
│       ├── service/                # AuthApi / LedgerApi / ProfileApi
│       └── entryability/           # 入口，启动页为登录页
└── server/                         # 后端
    ├── src/
    │   ├── server.js               # 账号路由、鉴权中间件、启动
    │   ├── ledger.js               # 账单/分类/预算接口与建表、迁移
    │   ├── db.js                   # 用户、验证码、会话表
    │   ├── report.js               # 月报构建、发送与调度
    │   ├── password.js             # scrypt 加盐哈希、强度分级
    │   └── mailer.js               # 邮件发送
    ├── test/                       # node:test 自动化测试（18 个用例）
    ├── .env.example                # 环境变量模板
    └── package.json
```

## 数据库设计

数据库文件为 `server/data/auth.db`，共 7 张表：

| 表 | 关键字段 | 说明 |
|---|---|---|
| `users` | `email`(唯一)、`phone`(唯一)、`password_hash`、`salt`、`nickname`、`avatar`、`signature`、`gender`、`birthday` | 账号与资料，无明文密码 |
| `verify_codes` | `email`、`purpose`(register/reset)、`code`、`expires_at`、`used` | 邮箱验证码，一次性使用 |
| `sessions` | `token`(主键)、`user_id`、`expires_at` | 登录会话，7 天有效 |
| `bills` | `user_id`、`amount`、`type`(0 支出/1 收入)、`category_id`、`account_id`、`date`、`remark`、`image` | 账单，照片以 data URL 存储 |
| `categories` | `id`、`user_id`、`name`、`type`、`icon`、`sort` | 自定义分类，id 从 100 起，避开内置 1-14 |
| `budgets` | `user_id`、`month`、`category_id`、`amount` | `UNIQUE(user_id, month, category_id)`；`category_id=0` 表示整月总预算 |
| `report_log` | `user_id`、`month`、`sent_at` | 月报发送记录，`UNIQUE(user_id, month)` 用于去重 |

内置分类与账户不落库：分类固定 1-14（9 个支出、5 个收入），账户固定 4 个，客户端只传 id，名称与图标由服务端补齐。

## 接口一览

统一响应格式：`{ "ok": true, "data": ... }` 或 `{ "ok": false, "message": "..." }`。

### 账号

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/api/auth/send-code` | 发送验证码，`purpose` 取 `register` / `reset`，同邮箱 60 秒限频 |
| POST | `/api/auth/register` | 邮箱 + 手机号 + 验证码 + 密码注册 |
| POST | `/api/auth/login` | `account` 支持邮箱或手机号，返回 token |
| POST | `/api/auth/reset-password` | 邮箱验证码重置密码 |
| GET | `/api/auth/profile` | 查询当前账号资料 |
| PUT | `/api/auth/profile` | 更新昵称、头像、签名、性别、生日 |
| POST | `/api/auth/logout` | 退出登录，删除 token |
| GET | `/api/health` | 健康检查 |

### 账本（需要 `Authorization: Bearer <token>`）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/ledger/bills?start=&end=` | 区间账单列表（右开区间），不返回照片本体 |
| POST | `/api/ledger/bills` | 新增账单，可带照片 data URL |
| PUT | `/api/ledger/bills/:id` | 修改账单；不传 `image` 表示保留原照片 |
| DELETE | `/api/ledger/bills/:id` | 删除账单 |
| GET | `/api/ledger/bills/:id/image` | 单笔账单照片 |
| GET | `/api/ledger/summary?start=&end=` | 收支汇总（支出 / 收入 / 结余） |
| GET | `/api/ledger/share?start=&end=` | 各分类支出合计，按金额倒序 |
| GET | `/api/ledger/trend?month=YYYY-MM&months=N` | 近 N 个月收支趋势（N 取 1-12） |
| GET | `/api/ledger/categories?type=` | 分类列表（内置 + 自定义） |
| POST | `/api/ledger/categories` | 新增自定义分类 |
| PUT | `/api/ledger/categories/:id` | 修改自定义分类 |
| DELETE | `/api/ledger/categories/:id` | 删除自定义分类（内置分类拒绝） |
| GET | `/api/ledger/categories/:id/count` | 分类下账单条数，删除前校验 |
| GET | `/api/ledger/budget?month=` | 查询预算，返回 `{amount, items[]}` |
| PUT | `/api/ledger/budget` | 保存预算：`amount` 为整月总预算，`items` 传入时整体替换分类预算 |
| POST | `/api/ledger/report/send` | 手动发送月报，`month` 省略时默认上月 |

## 快速开始

### 1. 启动后端

```bash
cd server
npm install
cp .env.example .env      # Windows: copy .env.example .env
```

编辑 `.env`，填入发信邮箱的 SMTP 信息（QQ 邮箱示例）：

```ini
SMTP_HOST=smtp.qq.com
SMTP_PORT=465
SMTP_USER=你的邮箱@qq.com
SMTP_PASS=邮箱授权码        # 不是登录密码，需在邮箱设置里开启 SMTP 后生成
```

启动：

```bash
npm start
```

看到 `[auth] 服务已启动 http://0.0.0.0:3000` 即成功。首次启动会在 `server/data/` 下自动创建 `auth.db` 并建表，老版本的预算表也会自动迁移。

> 暂不配置 SMTP 也能联调：保持 `DEV_PRINT_CODE=true`，验证码会打印到后端控制台。

### 2. 运行 App

用 DevEco Studio 打开项目根目录，选择模拟器（或真机）运行 `entry` 模块。

服务端地址在 `entry/src/main/ets/model/AuthModel.ets` 的 `AUTH_BASE_URL`：

| 运行环境 | 地址 |
|---|---|
| 模拟器 | `http://10.0.2.2:3000`（`10.0.2.2` 是宿主机别名，固定不变） |
| 真机 | `http://电脑局域网IP:3000`，手机与电脑需在同一 Wi-Fi |

## 测试

后端使用 Node.js 内置 test runner，共 18 个用例，覆盖预算读写与旧表迁移、汇总/占比/趋势、跨用户隔离、分类保护、账单照片、密码强度与哈希、月报汇总与渲染。

```bash
cd server
npm test
```

测试基于 node:sqlite 内存数据库，启动临时 Express 服务后以 fetch 发起请求，不会读写 `server/data/` 中的正式数据。

## 设计要点

1. **鉴权与数据隔离**：`/api/ledger` 下所有路由先经过鉴权中间件，从 token 解析出 `user_id` 挂到请求上；后续每条 SQL 都带 `user_id` 条件，杜绝跨账号读改。
2. **密码与会话**：`scrypt` 随机盐哈希 + `timingSafeEqual` 定长比较；token 由 24 字节随机数生成，7 天过期，访问时发现过期立即删除并要求重新登录。
3. **验证码**：10 分钟有效期、一次性使用、同邮箱同用途 60 秒限频，超限返回 429 并提示剩余秒数。
4. **预算表结构升级**：旧版 `budgets` 只有 `UNIQUE(user_id, month)`，无法直接加列。启动时检测 `category_id` 是否存在，缺失则重命名旧表、建新表、把老数据以 `category_id=0` 迁入再删旧表；月报查询固定过滤 `category_id=0`，避免把分类预算当成总预算。
5. **照片传输**：账单列表只返回 `hasImage` 布尔值，照片在进入编辑/详情时单独请求，避免列表接口带上数百 KB 的 base64；服务端限制照片文本约 700KB。
6. **月报调度与去重**：调度器每 30 分钟检查一次，仅在每月 1 日 8 点后触发，按 `report_log` 的 `UNIQUE(user_id, month)` 保证同一用户同一月份只发一封。
7. **图表自绘**：环形图用 Canvas 2D 按占比换算弧度绘制，柱状图与趋势图用 ArkUI 基础组件按最大值归一化计算高度，不引入第三方图表库。
8. **两端规则一致**：密码强度、邮箱/手机号正则、内置分类与账户在 App 与服务端各有一份，注释中互相标注，改动时需同步。

## 已知限制与后续计划

- 后端目前运行在本机，走 HTTP 明文，App 端 token 明文存在 preferences；面向课程演示环境，真实上线需要 HTTPS、密钥库加密与独立部署。
- 账单数据不做本地缓存，断网时无法浏览历史记录。
- 后端已有 18 个自动化用例；前端尚未接入 Hypium 测试。
- 单机 SQLite，不支持多实例并发写入。
- 验证码仅按邮箱限频，未做 IP 级限流；已在模拟器与少量真机验证，未覆盖多机型适配矩阵。

> `server/.env`（含邮箱授权码）与 `server/data/`（含用户数据）已在 `.gitignore` 中排除，不会被提交。

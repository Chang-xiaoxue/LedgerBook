# 记账本 LedgerBook

基于 HarmonyOS NEXT（ArkTS / ArkUI）的个人记账应用，配套一个 Node.js 本机后端，负责邮箱注册登录与账本数据存储。

## 功能

- **邮箱注册登录**：真实邮箱验证码注册，密码强度分简单/中级/高级，低于中级不允许注册
- **收支记账**：金额、类型、分类、账户、日期、备注，支持编辑与删除
- **分类管理**：内置 14 个分类，可自定义并选择图标，内置分类不可删除
- **月度统计**：收支汇总、支出构成环形图、近 7 天支出柱状图
- **预算管理**：按月设置总预算，显示使用进度与超支提示
- **搜索筛选**：按关键字、类型、分类、月份组合筛选
- **多账号隔离**：账单、分类、预算按登录邮箱归属，互不可见

## 技术栈

| 端 | 技术 |
|---|---|
| App | HarmonyOS 6.0.2(22)、ArkTS、ArkUI、`@kit.NetworkKit`、`@kit.ArkData`(preferences) |
| 后端 | Node.js 22+、Express 4、`node:sqlite`、nodemailer、dotenv |

> 后端使用 Node 22 内置的 `node:sqlite`（实验特性），启动时必须带 `--experimental-sqlite`，这也是 `npm start` 里已经写好的。

## 目录结构

```
LedgerBook/
├── AppScope/                     # 应用级配置
├── entry/                        # 主模块
│   └── src/main/ets/
│       ├── pages/                # Login / Register / Index / AddBill / Stats / Search / Budget / CategoryMgr
│       ├── model/                # 数据模型与工具（LedgerModel、AuthModel）
│       ├── db/LedgerDb.ets       # 账本数据访问入口（转发到服务端接口）
│       ├── service/              # AuthApi（登录）、LedgerApi（账本接口）
│       └── entryability/         # 入口，启动页为登录页
└── server/                       # 本机后端
    ├── src/
    │   ├── server.js             # 路由入口与鉴权
    │   ├── ledger.js             # 账单/分类/预算接口与建表
    │   ├── db.js                 # 用户、验证码、会话表
    │   ├── password.js           # scrypt 加盐哈希与强度校验
    │   └── mailer.js             # 验证码邮件发送
    ├── .env.example              # 环境变量模板
    └── package.json
```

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

看到 `[auth] 服务已启动 http://0.0.0.0:3000` 即成功。首次启动会在 `server/data/` 下自动创建 `auth.db`，无需手工建表。

> 暂不配置 SMTP 也能联调：把 `DEV_PRINT_CODE=true` 保持开启，验证码会打印到后端控制台。

### 2. 运行 App

用 DevEco Studio 打开项目根目录，选择模拟器（或真机）运行 `entry` 模块。

App 内的服务端地址在 `entry/src/main/ets/model/AuthModel.ets` 的 `AUTH_BASE_URL`：

| 运行环境 | 地址 |
|---|---|
| 模拟器 | `http://10.0.2.2:3000`（`10.0.2.2` 是宿主机别名，固定不变） |
| 真机 | `http://电脑局域网IP:3000`，手机与电脑需在同一 Wi-Fi |

## 接口一览

所有账本接口都需要请求头 `Authorization: Bearer <token>`。

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/api/auth/send-code` | 发送注册验证码（60 秒限频） |
| POST | `/api/auth/register` | 注册，校验验证码与密码强度 |
| POST | `/api/auth/login` | 登录，返回 token |
| GET | `/api/auth/profile` | 查询当前登录邮箱 |
| POST | `/api/auth/logout` | 退出登录，作废 token |
| GET | `/api/ledger/bills?start=&end=` | 区间账单列表 |
| POST / PUT / DELETE | `/api/ledger/bills[/:id]` | 新增 / 修改 / 删除账单 |
| GET | `/api/ledger/summary?start=&end=` | 月度收支汇总 |
| GET | `/api/ledger/share?start=&end=` | 分类支出占比 |
| GET | `/api/ledger/categories?type=` | 分类列表（内置 + 自定义） |
| POST / PUT / DELETE | `/api/ledger/categories[/:id]` | 新增 / 修改 / 删除自定义分类 |
| GET | `/api/ledger/categories/:id/count` | 分类下的账单条数 |
| GET / PUT | `/api/ledger/budget` | 查询 / 保存月度预算 |

## 数据存储

- **账号数据**：`server/data/auth.db`，`users` 存邮箱与 scrypt 加盐哈希（无明文密码），`verify_codes` 存验证码，`sessions` 存 token（7 天有效）
- **账本数据**：同一数据库中的 `bills`、`categories`、`budgets`，均带 `user_id` 做隔离
- **App 本地**：仅用 preferences 保存 `token` 与 `email`，账单不再存本地

> `server/.env`（含邮箱授权码）与 `server/data/`（含用户数据）已在 `.gitignore` 中排除，不会被提交。

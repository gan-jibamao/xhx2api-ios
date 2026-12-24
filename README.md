# XHX2API iOS

[xhx2api](https://github.com/xingluoyuankong/xhx2api) 面板的原生 iOS 客户端（SwiftUI，Swift 6）。
在手机上完成账号池运维：状态巡检、单号操作、批量任务、积分体检与补领、用量与错误看板、模型目录与重定向、配置与日志。

应用不直接访问上游服务，全部读写经由面板的 `/panel/api/*` 完成，鉴权使用面板的 `api_key`。

## 功能范围

| 模块 | 能力 |
|---|---|
| 账号池 | 6 项统计条（总数/可用/健康/冷却/禁用/在途）、搜索与筛选、状态标签、积分与付费标记、冷却/签到/绑设备状态；单号详情（用量/到期/续期方式/最近错误/积分流水）；单号操作 11 个（签到、刷新余额、暂停、恢复、启用、禁用、复活、移除、补绑设备、设优先级、设密码）；批量 5 个（全部签到、冬季打卡、保活续期、刷新余额、补绑设备）；调度器最近结果与「需手动过验证」提示 |
| 用量 | 累计 KPI（请求/失败/输入输出 token/总 token/缓存命中率）+ 按账号 / 按日 / 按模型明细；重置用量 |
| 积分 | 逐号积分体检（余额、今日消耗、近 7 天、每日 300 领取态、任务面板、邀请码、来源）；一键补领 |
| 模型 | 上游目录（倍率、上下文、输出、别名、默认、目录外、隐藏、实测耗时）；一键从上游刷新；模型重定向编辑器（保存热生效） |
| 错误分布 | 失败总数 / 模板数 / 主要类型 / 5xx 占比 + 类型占比条 + 高频错误模板（含涉及模型与原文样本） |
| 运行日志 | 请求记录（指标 + 事件，可按模型/账号/IP/错误搜索、只看失败）+ 进程日志 |
| 配置 | 整份 config.json 的 JSON 编辑、语法校验、格式化、合并保存 / 全量替换（mode=replace）、需重启键提示 |
| 添加账号 | 粘贴凭证（账号 JSON / 裸 token / office-raccoon:// 回调链接）、扫码登录（二维码 PNG + 轮询）、手机号密码登录与自动授权、网关本机客户端目录扫描导入 |
| 系统 | 服务器地址与 api_key（Keychain）、测试连接、退出登录、关于 |

**v1 不提供**（依赖网页控件，请用浏览器打开面板 `/panel/`）：

- 手机号短信验证码登录（需要阿里云滑块控件产生 `captcha_param`）
- 内嵌远程浏览器（CDP WebSocket + canvas 画面），含「过验证」手动滑块

## 架构

```
XHX2API/
├─ App/          入口、Tab、首启配置、设置、关于
├─ Core/         网络层、模型、会话与凭据、格式化
├─ Design/       间距、圆角、动效参数
├─ Components/   通用视图（卡片、状态标签、错误条、Toast、骨架屏）
└─ Features/     账号池 / 用量 / 积分 / 模型 / 错误 / 日志 / 配置 / 添加账号
XHX2APITests/    模型解码（真实响应脱敏夹具）+ APIClient + 格式化
```

- **网络**：`APIClient` 是唯一出口，统一拼 `/panel/api/*`、注入 `Authorization: Bearer <api_key>`、把 401 映射为「密钥失效」。
- **超时**：逐接口照抄面板前端的 timeoutMs 表——单号签到 200s、冬季打卡 1300s、批量 300s、积分体检 60s、补领 90s、自动授权 200s、默认 8–15s。
- **配置**：`config` 的 `JSONValue` 键名原样保留后回写（实测 `JSONValue` 走字典解码，不受 keyDecodingStrategy 影响；`getPlain` 只是双保险）。
- **状态**：`@Observable` + 通用 `Loader`，统一 `isLoading / error / value` 三态；取消不视为错误。
- **凭据**：`api_key` 存 Keychain，服务器地址存 UserDefaults；不落日志、不上报。

## 后端契约

客户端依赖 xhx2api 面板的路由（`internal/panel/panel.go`），路径前缀 `/panel/api`，鉴权头 `Authorization: Bearer <api_key>`。

| 方法 | 路径 | 用途 |
|---|---|---|
| GET | `overview` | 账号池 + counts + 调度器 + 请求摘要 |
| GET | `models` · POST `models/refresh` | 模型目录 / 刷新 |
| GET | `logs?limit=` · `requests?limit=` · `errors?top=` | 进程日志 / 请求记录 / 错误分布 |
| GET | `usage` · POST `usage/reset` | 用量快照 / 重置 |
| GET · POST | `config`（POST 可带 `?mode=replace`） | 配置读写 |
| GET | `accounts/{uid}/bills?limit=` · `points` | 积分流水 / 积分体检（60s） |
| POST | `accounts/{uid}/{checkin,balance,pause,resume,enable,disable,revive,remove,bind-device,priority,set-password}` | 单号操作 |
| POST | `accounts/{uid}/points/claim` | 补领（90s） |
| POST | `checkin_all` · `winter_all` · `keepalive_all` · `balance_all` · `accounts/bind-device-all` | 批量任务 |
| POST | `accounts/import` · `accounts/scan/import` · GET `accounts/scan` | 添加账号 |
| POST | `login/qr/start` · GET `login/qr/poll` · `login/qr/png` | 扫码登录 |
| POST | `login/device/start` · `login/device/auto` · GET `login/device/poll` | 设备授权 |
| POST | `login/code` · `login/password` | 授权码 / 密码登录 |

## 构建

工程文件由 XcodeGen 生成，仓库不提交 `.xcodeproj`：

```bash
brew install xcodegen
xcodegen generate
xcodebuild test -project XHX2API.xcodeproj -scheme XHX2API \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

需要 macOS + Xcode 26（iOS 26 SDK）。**部署目标 iOS 16.0，Swift 5**（真机 iPhone 14 Pro / iOS 16.2）。

iOS 26 专属 API 全部走 `XHX2API/Compat/`：`glassSurface`（iOS 26 用 Liquid Glass，16–25 用扁平卡片 + 发丝描边）、`gcGlass` / `gcGlassProminent` 按钮、`GCContentUnavailableView`、`gcSymbolEffect` / `gcNumericText` / `gcSensoryFeedback`；状态类用 `ObservableObject` + `@Published` + `@StateObject` / `@EnvironmentObject`（不用 iOS 17 的 Observation 宏）。CI 编译后门禁校验 `minos 16.0` 且不得强链 `libswiftObservation`。

## CI 与分发

- 每次推送触发三条流水线：模拟器单元测试 → 无签名 IPA（iOS 16 门禁）→ deb 打包（ubuntu runner，`dpkg-deb`）。
- 产物在 Actions 页面：`XHX2API-unsigned-ipa`（重签后安装）与 `XHX2API-deb`（越狱机 Sileo/Filza 直接装）。
- deb 模板在 `deb/DEBIAN/`：`control.in`（`__VERSION__` 由 CI 从 IPA 的 Info.plist 填）、`postinst`（`ldid -S` 补 ad-hoc 签名 + `uicache -a`）、`prerm`（`uicache -a`）。
- Bundle ID：`org.example.xhx2api`。

## 测试

- `ModelDecodingTests`：7 份真实响应脱敏夹具（overview / models / usage / errors / requests / config / points）逐字段解码；含用例验证 `JSONValue` 键名不受 snake 策略影响。
- `APIClientTests`：Authorization 头、路径编码、401 映射、错误体透传、逐接口超时（checkin 200s / winter 1300s）、plain config 解码、`mode=replace`。
- `FormatterTests`：时间解析（纳秒截断）、token 格式化、倒计时、筛选匹配。

## 安全与隐私

- 凭据只存本机 Keychain；仓库、测试夹具、CI 日志均不含明文 key。
- 应用仅与你自行部署的面板通信，不包含统计、埋点或第三方 SDK。
- 移除 / 禁用账号等危险操作需二次确认。

## 许可

MIT。App 图标为本仓库生成（`tools/make_icon.py`）。

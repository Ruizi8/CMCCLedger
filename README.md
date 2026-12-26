# CMCCLedger

中国移动话费券 / 流量领取账本。越狱 iOS（Dopamine rootless，iOS 15+）原生 App，Theos 构建。

## 功能

- 内嵌中国移动 H5，短信验证码登录一次
- 自动截获卡券 / 权益接口的真实返回（不解析短信、不估算）
- 累计话费券金额与流量，按月汇总，带领取明细
- 持久化 Cookie 静默刷新；越狱 launchd 定时后台刷新
- CSV 导出、清空数据

## 构建

GitHub Actions 自动构建（push 到 main 或手动触发）：

1. Actions 标签页 → `Build CMCCLedger` → `Run workflow`
2. 构建完成后在 Artifacts 下载 `CMCCLedger-deb`

本地构建（需 Theos + iOS SDK）：

```bash
make package
make install
```

## 安装

```bash
dpkg -i com.dsh.cmcc-ledger_1.0.0_iphoneos-arm64.deb
uicache -a
```

## 使用

1. 打开 App → 右上角「采集」
2. 在内嵌页面完成中国移动登录，进入卡券 / 权益页
3. 返回 App，数据自动出现
4. 之后打开即看；下拉刷新用持久 Cookie 静默重放

## 数据位置

`/var/mobile/Library/CMCCLedger/`

| 文件 | 说明 |
|---|---|
| `ledger.plist` | 账本记录 |
| `captures/*.json` | 原始接口响应（处理完改名为 `.done`） |
| `sources.plist` | 已登记的接口 URL / 请求信息 |
| `cookies.plist` / `cookie.txt` | 持久化 Cookie |
| `ledger-export.csv` | 导出的明细 |

## 限制

- 卡券接口结构因入口而异，`CaptureParser` 按关键字识别，识别不到的字段保留原始值供核对
- 若 H5 在 WKWebView 中加载受限，需改用 tweak 注入中国移动 App 的采集路线

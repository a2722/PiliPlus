# CHANGELOG

> 自 2026-12-04 起，每次构建成功的版本在此记录（版本号 + 改动摘要）。
> 注：GitHub Actions 的 artifact 只保留 90 天，更早的版本仅剩代码历史。

## 2026-12-04

### 2.2.1+5708
- 极验回传改为纯 `console.log('GTMSG:...')`（不再依赖 `callHandler`；text/plain 页面上 `callHandler` 会静默失效）
- 修复：极验点选成功但 success 无法回传、`safeCenterSmsCode` 不执行的问题
- 载体 `robots.txt`（origin=passport.bilibili.com，保证极验 token 有效）

### 2.2.1+5704
- 密码登录风控（status=1 / scene=secLogin）改走原生 safecenter 流程：
  `safeCenterGetInfo -> preCapture -> 极验 -> safeCenterSmsCode(sms_type=secLogin) -> safeCenterSecVerify -> exchange_cookie`
- 极验 v4 载体改用 `https://passport.bilibili.com/robots.txt`（真实 origin，保证极验 token 被服务端认可）
- webview `callHandler` 失败时用 console 兜底（`GTMSG:` 协议），确保极验 success 能回传
- 极验 webview 全量诊断日志（生命周期 + JS 注入每一步 + fetch 探测）
- CI：默认 `macos-26`（arm64）；容量拥堵时临时 `macos-26-intel`
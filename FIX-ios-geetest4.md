# 修复：iOS 密码登录风控（`status=1` / 极验 v4）

> **状态**：代码已完成，并在 iPhone 真机上验证通过（极验 v4 → 短信 → 登录成功）。
> 上游 `bggRGjQaUbCoE/PiliPlus` 目前限制了非 collaborator 的交互（不能开 issue / PR / 评论），所以先存放在本 fork。

关键词：极验 v4、geetest4、secLogin、`-105 验证码错误`、短信验证码、密码登录白屏、CAPTCHA 无法通过。

---

## 问题

2026-11 起，B 站密码登录会返回：

```json
{"status": 1, "message": "存在安全隐患,本次登录需要身份验证~",
 "url": "https://passport.bilibili.com/h5-app/passport/risk/verify?scene=secLogin&tmp_token=..."}
```

需要先通过极验（`recaptcha_type = geetest4`）才能发送短信验证码。上游当前实现有三个缺口：

1. 登录结果只处理 `data.status == 2`，`status == 1` 会落到「登录失败」；
2. 极验只实现了 v3（fullpage + `geetest_validate`），没有 gt4；
3. `/x/safecenter/common/sms/send` 只发送 v3 的 `gee_challenge / gee_seccode / gee_validate`。

---

## 根因（四个坑）

1. **字段名**：`sms/send` 的 geetest4 参数必须带 `gee_` 前缀 ——
   `gee_lot_number` / `gee_captcha_output` / `gee_pass_token` / `gee_gen_time`。
   发成无前缀的 `lot_number` 等会被服务端忽略，返回 `-105 验证码错误`。
   （依据 B 站 `passport-h5` 风控页源码）

2. **origin**：极验 token 与页面 origin 绑定。`initialData` / `loadHTMLString` 的 `baseUrl`
   **不会**改变文档 origin，实际 `location.host` 是 `about:blank`，token 无效。

3. **导航被取消**：iOS 插件在 `useShouldOverrideUrlLoading = true` 且没有注册
   `shouldOverrideUrlLoading` 回调时，会把 Dart 返回的 `null` 解析成
   `WKNavigationActionPolicy.cancel` —— 所有导航被取消，文档永远停在 `about:blank`。

4. **回传通道**：在 `text/plain` 页面上 `window.flutter_inappwebview.callHandler`
   （甚至 `console.log`）会静默失效。结果必须由 Dart 主动轮询 JS 全局变量。

---

## 修复内容（6 个文件）

- 分支：`feat/ios-geetest4-login`（基于上游 `main`）
- 完整 diff：
  https://github.com/bggRGjQaUbCoE/PiliPlus/compare/main...a2722:PiliPlus:feat/ios-geetest4-login

| 文件 | 改动 |
|---|---|
| `lib/http/api.dart` | 新增 `/x/safecenter/sec/verify`、`/x/passport-login/web/exchange_cookie` |
| `lib/http/login.dart` | v4 字段（`gee_` 前缀）、`safeCenterSecVerify`、`webExchangeCookie` |
| `lib/models/login/model.dart` | `CaptchaDataModel` 增加 v4 字段 |
| `lib/pages/login/controller.dart` | `status=1` 原生流程 + v4/v3 分流 |
| `lib/pages/login/geetest/geetest_webview_dialog.dart` | v3/v4 双支持、真实 origin、轮询回传 |
| `lib/scripts/geetest_ios.patch` | 删除「把弹窗改成原生 v3 SDK」的 hunk |

流程：

```
safeCenterGetInfo → preCapture → 极验(v3/v4)
  → safeCenterSmsCode(sms_type=scene)
  → safeCenterSecVerify(/x/safecenter/sec/verify)
  → exchange_cookie(Set-Cookie: SESSDATA / DedeUserID) → 建立账号
```

极验弹窗（iOS）：

- 真实加载 `https://passport.bilibili.com/robots.txt`（28 字节），保证 origin 正确；
- Dart 每 250ms 读 `location.host`，确认是 `passport.bilibili.com` 后才注入 gt4；
- 结果由 Dart 轮询 `window.__piliGt`（`step` / `result` / `error`），不依赖任何 JS→Dart 回调。

## 验证

- iPhone 真机侧载：上游 `main` + 上述改动，`flutter build ios` 通过；
- 密码登录 → 触发 `status=1` → 极验 v4 正常弹出、可点选 → 收到短信 → 输入验证码 → 登录成功；
- v3 路径逻辑未改。

## 其他

- 不含调试日志代码；带完整日志的版本在同仓库分支 `backup/login-debug`。
- 修复说明与上游提交步骤：`pr-notes` 分支的 `PR.md`。
- 本 fork 的 release：`v2.2.1+5718`（带日志的验证包）。

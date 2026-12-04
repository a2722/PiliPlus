# 上游无法直接开 PR：改用 issue 评论提交方案

## 现状

上游仓库限制了**所有写操作**：

- compare 页：`An owner of this repository has limited the ability to open a pull request to users that are collaborators on this repository.`（没有 Create pull request 按钮）
- issue 评论框：`An owner of this repository has limited the ability to comment to users that are collaborators on this repository.`（评论框被锁）

这是 GitHub 的 **interaction limit（交互限制）**，属于临时设置，到期自动解除（常见 24 小时 / 3 天 / 7 天 / 1 个月）。11-20 还有普通用户成功开 issue 和 PR，说明是最近才开启的，**过几天再来试**。

## 解锁后再操作：在相关 issue 下评论（附改动 diff）

评论位置（任选一个，建议主发 #3408，其余可复制同一段）：

- #3408 iOS 短信验证码前的 CAPTCHA 无法接收
  https://github.com/bggRGjQaUbCoE/PiliPlus/issues/3408
- #3505 最新版无法登录
  https://github.com/bggRGjQaUbCoE/PiliPlus/issues/3505
- #3550 Android 无法通过人机验证
  https://github.com/bggRGjQaUbCoE/PiliPlus/issues/3550
- #3616 短信登录白屏
  https://github.com/bggRGjQaUbCoE/PiliPlus/issues/3616

## 评论内容（复制下面代码框整段）

```markdown
这个问题的根因已经定位，并在 iPhone 真机上验证通过。

上游目前只处理 `data.status == 2`，极验也只实现了 v3；2026-11 起密码登录会返回 `status=1` + `recaptcha_type=geetest4`。

已实现并可运行的改动（6 个文件）：

1. `status=1` 走 safecenter：`safeCenterGetInfo → preCapture → 极验 → safeCenterSmsCode(sms_type=scene) → safeCenterSecVerify → exchange_cookie`
2. 极验 v4：`isV4` 时跳过 `gettype.php`（v3 接口对 v4 的 gt 返回 `error_34`）；v4 回传 `{lot_number,captcha_output,pass_token,gen_time}`，v3 路径不变
3. `sms/send` 的 v4 字段必须带 `gee_` 前缀：`gee_lot_number / gee_captcha_output / gee_pass_token / gee_gen_time`（无前缀会被忽略 → `-105`）
4. iOS：`initialData` 的 `baseUrl` 不改变 origin（实际 `about:blank`）；`useShouldOverrideUrlLoading=true` 且未注册回调时，插件把 Dart 返回的 `null` 解析成 `.cancel`，所有导航被取消。改为真实加载 `passport.bilibili.com/robots.txt`，轮询确认 `location.host` 后再注入 gt4；结果由 Dart 轮询 `window.__piliGt` 读取
5. `lib/scripts/geetest_ios.patch`：删掉“把弹窗改成原生 v3 SDK”的 hunk（会绕过 v4 实现，且上下文已不匹配导致构建失败）

完整 diff（可直接 cherry-pick / 对比）：

https://github.com/bggRGjQaUbCoE/PiliPlus/compare/main...a2722:PiliPlus:feat/ios-geetest4-login

验证：iPhone 真机侧载，上游 `main` + 上述改动编译通过；密码登录 → 极验 v4 可点选 → 收到短信 → 输入验证码 → 登录成功。

另外，仓库设置了“只有 collaborator 能开 PR”，所以先在这里同步方案。
```

## 说明

- 只改 6 个登录相关文件，不含首页推荐/设置等功能
- 不含调试日志代码；带日志的版本备份在 `backup/login-debug` 分支
- 本地备份目录：`C:\Users\Dina\Desktop\---0.99.1---\login-debug-backup-2.2.1+5718`
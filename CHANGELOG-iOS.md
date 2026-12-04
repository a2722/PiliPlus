# iOS 构建记录（永久）

> GitHub Actions 的 run 日志与 artifact 默认仅保留 90 天，过期后不可恢复。
> 本文件永久记录每次 iOS 构建的版本、代码 commit、日期与改动摘要，便于追溯迭代。
> IPA 本地保留于 `C:\Users\Dina\Desktop\---0.99.1---\`。

## 2026-12-04

| 版本 | 代码 commit | 说明 |
| --- | --- | --- |
| 2.2.1+5703 | 0dade8e2 | 极验 v4 载体改回 robots.txt（真实 origin passport.bilibili.com，修复 safeCenterSmsCode -105）；保留 console 兜底回传；Timer 兜底 4s |
| 2.2.1+5702 | 2df92962 | 载体 about:blank（极验可显示，但 origin=null 导致发短信 -105）；新增 console 兜底回传 |
| 2.2.1+5700 | 5f63f50b | 定时兜底注入（4s），极验 v4 首次成功显示（robots.txt 载体） |
| 2.2.1+5699 | a46b0294 | 极验 webview 全量诊断日志（生命周期 + JS 注入每一步） |

## 2026-12-01

| 版本 | 说明 |
| --- | --- |
| 2.2.1+5697 | robots.txt 载体 + 关闭 incognito（loadRequest 需默认 data store） |
| 2.2.1+5695 | loadRequest + evaluateJavascript 注入，针对 loadHTMLString 的 UTF-16 子资源 bug |
| 2.2.1+5693 | initialData 加 baseUrl + 加载诊断 |
| 2.2.1+5691 | v4 跳过 v3 的 resolveLoginCaptcha（v3 gettype.php 误判 v4 gt 为 error_34） |
| 2.2.1+5690 | status=1/scene=secLogin 改走原生 safecenter 流程（sec/verify + exchange_cookie） |
| 2.2.1+5683 | 风控 secLogin 内嵌 webview + 极验 v4 迁移 |

## 说明

- 之后每次 iOS 构建成功并下载后，自动在本文件追加一行。
- 早期版本（5683 之前）的 artifact 已过或即将过 90 天保留期，无法再下载，仅代码 commit 永久保留。
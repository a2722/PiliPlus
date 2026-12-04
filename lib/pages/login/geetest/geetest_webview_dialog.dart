import 'dart:async' show Timer;
import 'dart:convert' show jsonDecode;
import 'dart:io' show Platform;

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/main.dart';
import 'package:PiliPlus/plugin/linux_webview.dart';
import 'package:PiliPlus/utils/login_debug.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 极验验证码弹窗，同时支持 v3（fullpage）与 v4（gcaptcha4）。
///
/// 历史坑：
/// - v4 的 gt4.js 含中文，iOS WKWebView 的 loadHTMLString 会被当 UTF-16，
///   子资源继承 UTF-16 导致脚本静默不加载（WebKit bug 137756）。
/// - 因此 iOS 改用 loadRequest 加载真实 UTF-8 页面（robots.txt），
///   再 evaluateJavascript 注入极验，保证 gt4.js 以 UTF-8 解析。
/// - incognito:false，否则 loadRequest 在 nonPersistent data store 下不发起请求。
class GeetestWebviewDialog extends StatefulWidget {
  const GeetestWebviewDialog(
    this.gt,
    this.challenge, {
    super.key,
    this.isV4 = true,
  });

  final String gt;
  final String challenge;
  final bool isV4;

  @override
  State<GeetestWebviewDialog> createState() => _GeetestWebviewDialogState();

  static Future<Map<String, dynamic>?> geetest(
    String gt,
    String challenge, {
    bool isV4 = true,
  }) {
    return showDialog<Map<String, dynamic>>(
      context: Get.context!,
      builder: (context) =>
          GeetestWebviewDialog(gt, challenge, isV4: isV4),
    );
  }
}

class _GeetestWebviewDialogState extends State<GeetestWebviewDialog> {
  bool _injected = false;

  static const _v4JsUri = 'https://static.geetest.com/v4/gt4.js';
  static const _v3JsUri =
      'https://static.geetest.com/static/js/fullpage.0.0.0.js';
  static const _v3ConfigUri = 'https://api.geetest.com/gettype.php';

  // ---------- 注入脚本（iOS：loadRequest 后 evaluateJavascript 执行） ----------

  String _injectV4() => '''
(function(){
  function R(n,o){ var s=false; try{ if(window.flutter_inappwebview&&window.flutter_inappwebview.callHandler){ window.flutter_inappwebview.callHandler(n,o); s=true; } }catch(e){} if(!s){ try{ console.log('GTMSG:'+n+':'+JSON.stringify(o)); }catch(_){} } }
  R('log','v4-inject-start, loc='+location.href+', charset='+document.characterSet);
  try{
    document.documentElement.innerHTML =
      '<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no"><style>html,body{margin:0;padding:0;background:#fff}#cap{width:100%;min-height:340px;display:flex;align-items:center;justify-content:center}#E{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;color:#e63946;font-size:14px;padding:16px;text-align:center}</style></head>'
      + '<body><div id="cap"></div><div id="E"></div></body>';
    R('log','v4-doc-rebuilt, charset='+document.characterSet+', head='+(document.head?'yes':'no'));
  }catch(e){ R('error','v4-doc-rebuild-fail '+e); }
  window.onerror=function(m,s,l,c,e){ R('jserror', String(m)+' @ '+l+':'+c); return false; };
  window.onunhandledrejection=function(e){ R('jserror','promise-reject '+e.reason); };
  // 探测器 1：fetch 能否拿到 gt4.js
  try {
    fetch('$_v4JsUri', {mode:'cors'}).then(function(r){ R('log','v4-fetch-gt4-status-'+r.status); return r.text(); })
      .then(function(t){ R('log','v4-fetch-gt4-len-'+t.length); })
      .catch(function(e){ R('error','v4-fetch-gt4-fail-'+e); });
  } catch(e){ R('error','v4-fetch-throw '+e); }
  // 探测器 2：用 script 标签加载 gt4.js
  var s=document.createElement('script');
  s.charset='UTF-8';
  s.src='$_v4JsUri';
  s.onload=function(){
    R('log','v4-script-onload, typeof-initGeetest4='+(typeof initGeetest4));
    if(typeof initGeetest4!=='function'){ var el=document.getElementById('E'); if(el)el.textContent='验证码脚本加载失败(init missing)'; R('jserror','initGeetest4 missing after load'); return; }
    R('log','v4-initGeetest4-calling, captchaId=${widget.gt}');
    try {
      initGeetest4({captchaId:'${widget.gt}',product:'bind',protocol:'https://',language:'zho',hideBar:[]}, function(c){
        R('log','v4-initGeetest4-callback');
        try { c.appendTo('#cap'); R('log','v4-appended'); } catch(e){ R('error','v4-append-fail '+e); }
        c.onSuccess(function(){ try{ R('success', c.getValidate()); }catch(e){ R('error','v4-getValidate-fail '+e); } });
        c.onError(function(e){ R('error','v4-geetest-error '+JSON.stringify(e||{})); });
        c.onClose(function(){ R('close', {}); });
        c.onReady(function(){ R('log','v4-ready'); });
        c.showCaptcha();
        R('log','v4-showCaptcha-called');
      });
    } catch(e){ R('error','v4-initGeetest4-throw '+e); }
  };
  s.onerror=function(){ var el=document.getElementById('E'); if(el)el.textContent='验证码脚本加载失败'; R('error','v4-script-onerror'); };
  document.head.appendChild(s);
  R('log','v4-script-appended');
})();
''';

  String _injectV3() => '''
(function(){
  function R(n,o){ var s=false; try{ if(window.flutter_inappwebview&&window.flutter_inappwebview.callHandler){ window.flutter_inappwebview.callHandler(n,o); s=true; } }catch(e){} if(!s){ try{ console.log('GTMSG:'+n+':'+JSON.stringify(o)); }catch(_){} } }
  R('log','v3-inject-start, loc='+location.href+', charset='+document.characterSet);
  try{
    document.documentElement.innerHTML =
      '<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>html,body{margin:0;padding:0;background:#fff}#E{color:red;text-align:center;padding:16px}</style></head>'
      + '<body><div id="E"></div></body>';
  }catch(e){ R('error','v3-doc-rebuild-fail '+e); }
  window.onerror=function(m,s,l,c,e){ R('jserror', String(m)+' @ '+l+':'+c); return false; };
  var ts = Date.now();
  window['geetest_'+ts] = function(d){
    R('log','v3-jsonp-callback status='+(d&&d.status));
    if(!d||d.status!='success'){ R('error','v3-jsonp-bad '+JSON.stringify(d||{})); return; }
    var cfg = Object.assign({gt:'${widget.gt}',challenge:'${widget.challenge}',offline:false,new_captcha:true,product:'bind',width:'100%',https:true,protocol:'https://'}, d.data||{});
    R('log','v3-Geetest-calling');
    var obj = Geetest(cfg);
    obj.onSuccess(function(){ R('success', obj.getValidate()); });
    obj.onError(function(o){ R('error','v3-geetest-error '+JSON.stringify(o||{})); });
    obj.onClose(function(o){ R('close', o); });
    obj.onReady(function(){ R('log','v3-ready'); obj.verify(); });
  };
  var s1=document.createElement('script'); s1.charset='UTF-8';
  s1.src='$_v3JsUri';
  s1.onload=function(){
    R('log','v3-fullpage-onload');
    var s2=document.createElement('script'); s2.charset='UTF-8';
    s2.src='$_v3ConfigUri?gt=${widget.gt}&callback=geetest_'+ts;
    s2.onload=function(){ R('log','v3-config-onload'); };
    s2.onerror=function(){ var el=document.getElementById('E'); if(el)el.textContent='验证码脚本加载失败'; R('error','v3-config-onerror'); };
    document.head.appendChild(s2);
    R('log','v3-config-appended');
  };
  s1.onerror=function(){ var el=document.getElementById('E'); if(el)el.textContent='验证码脚本加载失败'; R('error','v3-script-onerror'); };
  document.head.appendChild(s1);
  R('log','v3-script-appended');
})();
''';

  // ---------- Linux 用的静态 HTML ----------

  static String _htmlV4(String gt) =>
      '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>html,body{margin:0;padding:0;background:#fff}#cap{width:100%;min-height:320px;display:flex;align-items:center;justify-content:center}#E{color:#e63946;text-align:center;padding:16px}</style>'
      '</head><body><div id="cap"></div><div id="E"></div><script>'
      'R=(n,o)=>window.PiliPlus.postMessage(n+":"+JSON.stringify(o));'
      'window.onerror=function(m,s,l,c,e){R("jserror",String(m)+" @ "+l+":"+c);return false;};'
      'function boot(){R("log","gt4 loaded");'
      'if(typeof initGeetest4!=="function"){document.getElementById("E").textContent="验证码脚本加载失败";return;}'
      'initGeetest4({captchaId:"$gt",product:"bind",protocol:"https://",language:"zho",hideBar:[]},function(c){'
      'c.appendTo("#cap");c.onSuccess(function(){R("success",c.getValidate());});'
      'c.onError(function(e){R("error",e);});c.onClose(function(){R("close",{});});c.showCaptcha();});}'
      '</script><script src="$_v4JsUri" onload="boot()" onerror="document.getElementById(\'E\').textContent=\'验证码脚本加载失败\'"></script>'
      '</body></html>';

  static String _htmlV3(String gt, String challenge) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"></head>'
        '<style>#E{color:red;text-align:center;padding:16px}</style>'
        '<body><div id="E"></div><script>'
        'R=(n,o)=>window.PiliPlus.postMessage(n+":"+JSON.stringify(o));'
        'var C,S,T,t;'
        'T=()=>{if(C&&S&&!t){t=Geetest(C).onSuccess(()=>R("success",t.getValidate())).onError(o=>R("error",o)).onClose(o=>R("close",o));t.onReady(()=>t.verify())}};'
        'geetest_$ts=(d)=>{if(!d||d.status!="success"){R("error",JSON.stringify(d));return};'
        'C=Object.assign({gt:"$gt",challenge:"$challenge",offline:false,new_captcha:true,product:"bind",width:"100%",https:true,protocol:"https://"},d.data);T()};'
        'G=()=>{S=1;T()};'
        'E=()=>{document.getElementById("E").textContent="验证码加载失败";R("error","v3 script load failed")};'
        '</script>'
        '<script src="$_v3JsUri" onload="G()" onerror="E()"></script>'
        '<script src="$_v3ConfigUri?gt=$gt&callback=geetest_$ts" onerror="E()"></script>'
        '</body></html>';
  }

  @override
  Widget build(BuildContext context) {
    loginLog('gt.build', <String, dynamic>{
      'gt': widget.gt,
      'challenge': maskValue(widget.challenge),
      'isV4': widget.isV4,
    });

    if (Platform.isLinux) {
      final html = widget.isV4
          ? _htmlV4(widget.gt)
          : _htmlV3(widget.gt, widget.challenge);
      return AlertDialog(
        title: const Text('验证码'),
        content: SizedBox(
          width: 320,
          height: 420,
          child: LinuxWebview(
            initialHtml: html,
            userAgent: BrowserUa.mob,
            incognito: true,
            onWebMessageReceived: (msg) {
              final msgStr = msg.toString();
              if (msgStr.startsWith("success:")) {
                final dataStr = msgStr.substring("success:".length);
                try {
                  final data = jsonDecode(dataStr);
                  loginLog('gt.success', data);
                  Get.back(result: data);
                } catch (e) {
                  loginLog('gt.decodeError', '$e / $dataStr');
                }
              } else if (msgStr.startsWith("error:")) {
                loginLog('gt.error', msgStr);
              } else if (msgStr.startsWith("jserror:")) {
                loginLog('gt.jsError', msgStr);
              } else if (msgStr.startsWith("log:")) {
                loginLog('gt.js', msgStr);
              } else if (msgStr.startsWith('close:')) {
                Get.back();
              }
            },
          ),
        ),
      );
    }

    return Stack(
      children: [
        InAppWebView(
          webViewEnvironment: webViewEnvironment,
          initialUrlRequest: URLRequest(
            url: WebUri('https://passport.bilibili.com/robots.txt'),
          ),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            useHybridComposition: true,
            useShouldOverrideUrlLoading: true,
            userAgent: BrowserUa.mob,
            mixedContentMode: .MIXED_CONTENT_ALWAYS_ALLOW,
            incognito: false,
            allowFileAccess: false,
            allowsLinkPreview: false,
            allowContentAccess: false,
            useOnDownloadStart: false,
            geolocationEnabled: false,
            thirdPartyCookiesEnabled: true,
            sharedCookiesEnabled: true,
            saveFormData: false,
            safeBrowsingEnabled: false,
            isFraudulentWebsiteWarningEnabled: false,
            domStorageEnabled: true,
            databaseEnabled: true,
            cacheEnabled: true,
            horizontalScrollBarEnabled: false,
            verticalScrollBarEnabled: false,
            overScrollMode: .NEVER,
            pageZoom: 1,
          ),
          onWebViewCreated: (ctr) {
            loginLog('gt.webViewCreated', 'ok');
            // 兜底：即使 loadStop 不触发（网络卡/首次启动慢），4 秒后也强制注入
            Timer(const Duration(milliseconds: 4000), () async {
              if (_injected) return;
              _injected = true;
              try {
                await ctr.evaluateJavascript(
                  source: widget.isV4 ? _injectV4() : _injectV3(),
                );
                loginLog('gt.injectedByTimer', widget.isV4 ? 'v4' : 'v3');
              } catch (e) {
                loginLog('gt.injectByTimerFailed', '$e');
              }
            });
            ctr
              ..addJavaScriptHandler(
                handlerName: 'success',
                callback: (args) {
                  if (args.isNotEmpty) {
                    if (args[0] case Map<String, dynamic> data) {
                      loginLog('gt.success', data);
                      Get.back(result: data);
                      return;
                    }
                  }
                  loginLog('gt.invalidResult', args);
                },
              )
              ..addJavaScriptHandler(
                handlerName: 'error',
                callback: (args) => loginLog('gt.error', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'jserror',
                callback: (args) => loginLog('gt.jsError', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'log',
                callback: (args) => loginLog('gt.js', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'close',
                callback: (args) => Get.back(),
              );
          },
          onLoadStart: (ctr, url) {
            loginLog('gt.loadStart', url?.toString() ?? '');
          },
          onProgressChanged: (ctr, progress) {
            loginLog('gt.progress', '$progress');
          },
          onLoadStop: (ctr, url) async {
            final u = url?.toString() ?? '';
            loginLog('gt.loadStop', u);
            if (_injected) return;
            _injected = true;
            final js = widget.isV4 ? _injectV4() : _injectV3();
            try {
              await ctr.evaluateJavascript(source: js);
              loginLog('gt.injected', widget.isV4 ? 'v4' : 'v3');
            } catch (e) {
              loginLog('gt.injectFailed', '$e');
            }
          },
          onReceivedError: (ctr, req, err) {
            loginLog('gt.receivedError', <String, dynamic>{
              'url': req.url.toString(),
              'type': err.type.toString(),
              'desc': err.description,
            });
          },
          onReceivedHttpError: (ctr, req, resp) {
            loginLog('gt.httpError', <String, dynamic>{
              'url': req.url.toString(),
              'status': resp.statusCode,
            });
          },
          onConsoleMessage: (ctr, msg) {
            final String m = msg.message;
            loginLog('gt.console', '${msg.messageLevel}: $m');
            if (m.startsWith('GTMSG:')) {
              final String rest = m.substring('GTMSG:'.length);
              final int idx = rest.indexOf(':');
              if (idx > 0) {
                final String name = rest.substring(0, idx);
                final String payload = rest.substring(idx + 1);
                loginLog('gt.consoleMsg', '$name => $payload');
                if (name == 'success') {
                  try {
                    final dynamic data = jsonDecode(payload);
                    if (data is Map<String, dynamic>) {
                      Get.back(result: data);
                    }
                  } catch (e) {
                    loginLog('gt.consoleSuccessParseFail', '$e');
                  }
                } else if (name == 'close') {
                  Get.back();
                }
              }
            }
          },
          onUpdateVisitedHistory: (ctr, url, isReload) {
            loginLog('gt.history', <String, dynamic>{
              'url': url?.toString(),
              'isReload': isReload,
            });
          },
        ),
        Positioned(
          left: 8,
          top: 8,
          child: IconButton(
            icon: const Icon(Icons.close),
            onPressed: Get.back,
            tooltip: '关闭',
          ),
        ),
      ],
    );
  }
}

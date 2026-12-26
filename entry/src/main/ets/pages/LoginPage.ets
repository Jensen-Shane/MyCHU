import { promptAction, router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppColor } from '../common/Theme';
import { Endpoints } from '../common/Endpoints';
import { AuthService, LoginResult } from '../services/AuthService';
import { SavedLoginCredentialService } from '../services/SavedLoginCredentialService';

class LoginCaptureBridge {
  private handler: (payload: string) => void;

  constructor(handler: (payload: string) => void) {
    this.handler = handler;
  }

  captureLogin(payload: string): void {
    this.handler(payload);
  }
}

const COOKIE_URLS: string[] = [
  'https://ids.chd.edu.cn',
  'https://ids.chd.edu.cn/authserver',
  'https://ids.chd.edu.cn/authserver/login',
  'https://identity.chd.edu.cn',
  'https://identity.chd.edu.cn/auth/realms/chd/protocol/cas/login'
];

interface PageProbeResult {
  auth: boolean;
  uid: string;
  name: string;
  info: string;
}

/**
 * 登录页：对齐原项目 login_page.dart
 * 直接打开官方统一身份认证入口 https://ids.chd.edu.cn（不拼 service 参数），
 * 由用户在学校官方页面上完成登录；检测到登录完成（拿到 CASTGC 等会话 Cookie）后，
 * 在页面上下文里发起与原版相同的探针请求（浏览器自动携带正确的路径 Cookie），
 * 确认统一身份会话有效并取学号，再补全门户资料。
 */
@Entry
@Component
struct LoginPage {
  private controller: webview.WebviewController = new webview.WebviewController();
  private handled: boolean = false;
  private lastUrl: string = '';
  @State finishing: boolean = false;
  @State errorText: string = '';
  @State canRetryProbe: boolean = false;
  private captureBridge: LoginCaptureBridge = new LoginCaptureBridge((payload: string) => {
    this.onCapturedLogin(payload);
  });
  private capturedUsername: string = '';
  private capturedPassword: string = '';
  private credentialNoticeAcknowledged: boolean = false;
  private noticeDialogShown: boolean = false;

  aboutToAppear(): void {
    // 进入登录页先清掉 WebView 里残留的统一身份会话，避免旧 JSESSIONID/CASTGC 导致
    // 官方登录页提示“当前登录会话已失效”或被误判为已登录。
    try {
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (e) {
      // 忽略清理失败
    }
    this.credentialNoticeAcknowledged = SavedLoginCredentialService.noticeAcknowledged();
    setTimeout(() => {
      this.maybeShowCredentialNotice();
    }, 350);
  }

  aboutToDisappear(): void {
    this.clearCapturedCredential();
  }

  private maybeShowCredentialNotice(): void {
    if (this.noticeDialogShown || SavedLoginCredentialService.noticeDecided()) {
      return;
    }
    this.noticeDialogShown = true;
    AlertDialog.show({
      title: '保持登录说明',
      message: '为了在学校统一身份认证会话过期后自动恢复登录，需要在你登录成功时把学号、密码保存到系统安全存储中。\n\n' +
        '· 仅保存在本机，手动退出登录会立即清除\n' +
        '· 不写入普通配置，也不会记录到日志\n' +
        '· 选择“暂不保存”不影响正常登录，只是会话过期后需要手动重新登录',
      autoCancel: false,
      primaryButton: {
        value: '暂不保存',
        action: () => {
          SavedLoginCredentialService.declineNotice();
          this.credentialNoticeAcknowledged = false;
        }
      },
      secondaryButton: {
        value: '同意并继续',
        action: () => {
          SavedLoginCredentialService.ackNotice();
          this.credentialNoticeAcknowledged = true;
          this.installCaptureScript();
        }
      }
    });
  }

  private onCapturedLogin(payload: string): void {
    if (!this.credentialNoticeAcknowledged || payload.length === 0) {
      return;
    }
    try {
      const obj = JSON.parse(payload) as Record<string, Object>;
      const username = obj['username'] === undefined || obj['username'] === null ?
        '' : `${obj['username'] as Object}`.trim();
      const password = obj['password'] === undefined || obj['password'] === null ?
        '' : `${obj['password'] as Object}`;
      if (username.length === 0 || password.length === 0) {
        return;
      }
      this.capturedUsername = username;
      this.capturedPassword = password;
      hilog.info(0x0000, 'MyCHU', 'login credential captured in memory for autologin');
    } catch (e) {
      // 捕获内容异常时忽略，不影响正常登录
    }
  }

  private async readCapturedFromPage(): Promise<void> {
    try {
      const raw: string = await this.controller.runJavaScript('window.__mychuLoginCapture || ""');
      let text = raw;
      if (raw.length > 0 && raw.charAt(0) === '"') {
        try {
          const parsed = JSON.parse(raw) as Object;
          if (typeof parsed === 'string') {
            text = parsed as string;
          }
        } catch (e) {
          text = raw;
        }
      }
      if (text.length > 0) {
        this.onCapturedLogin(text);
      }
    } catch (e) {
      // 页面已跳转时读取失败可忽略
    }
  }

  private clearCaptureInPage(): void {
    try {
      this.controller.runJavaScript(
        'if (window.__mychuClearLoginCapture) { window.__mychuClearLoginCapture(); } else { window.__mychuLoginCapture = null; }'
      ).catch((err: Error) => {
        hilog.info(0x0000, 'MyCHU', 'clear login capture page failed: %{public}s', err.message);
      });
    } catch (e) {
      // 页面已销毁时忽略
    }
  }

  private clearCapturedCredential(): void {
    this.capturedUsername = '';
    this.capturedPassword = '';
    this.clearCaptureInPage();
  }

  private async persistCapturedCredential(confirmedUid: string): Promise<void> {
    if (!this.credentialNoticeAcknowledged) {
      this.clearCapturedCredential();
      return;
    }
    await this.readCapturedFromPage();
    const username = this.capturedUsername;
    const password = this.capturedPassword;
    this.clearCapturedCredential();
    if (username.length === 0 || password.length === 0) {
      return;
    }
    if (confirmedUid.trim().length > 0 && username !== confirmedUid.trim()) {
      hilog.info(0x0000, 'MyCHU', 'captured username does not match confirmed uid, skip save');
      return;
    }
    const saved = await SavedLoginCredentialService.save(username, password);
    hilog.info(0x0000, 'MyCHU', 'autologin credential save result=%{public}d', saved ? 1 : 0);
  }

  private installCaptureScript(): void {
    if (!this.credentialNoticeAcknowledged) {
      return;
    }
    const script: string = `(function(){try{
      if(window.__mychuLoginCaptureInstalled){return 'already';}
      window.__mychuLoginCaptureInstalled=true;
      function isVisible(el){
        if(!el){return false;}
        try{
          var r=el.getBoundingClientRect();
          var s=window.getComputedStyle(el);
          return r.width>0 && r.height>0 && s.display!=='none' && s.visibility!=='hidden';
        }catch(e){return false;}
      }
      function pick(id){
        var list=document.querySelectorAll('#'+id);
        var fallback=null;
        for(var i=0;i<list.length;i++){
          var el=list[i];
          if(!fallback && el.value){fallback=el;}
          if(isVisible(el) && el.value){return el;}
        }
        if(fallback){return fallback;}
        var inView=document.querySelector('#loginViewDiv #'+id);
        if(inView){return inView;}
        return document.getElementById(id);
      }
      function capture(){
        try{
          var u=pick('username');
          var p=pick('password');
          var username=u?String(u.value||'').trim():'';
          var password=p?String(p.value||''):'';
          if(!username || !password){return;}
          var payload=JSON.stringify({username:username,password:password});
          window.__mychuLoginCapture=payload;
          if(window.MyCHUCapture && typeof window.MyCHUCapture.captureLogin==='function'){
            window.MyCHUCapture.captureLogin(payload);
          }
        }catch(e){}
      }
      function onDocClick(ev){
        var t=ev.target;
        while(t && t!==document){
          if(t.id==='login_submit'){capture();return;}
          t=t.parentNode;
        }
      }
      function onDocKey(ev){
        if(ev && (ev.key==='Enter' || ev.keyCode===13)){capture();}
      }
      document.addEventListener('submit', capture, true);
      document.addEventListener('click', onDocClick, true);
      document.addEventListener('keydown', onDocKey, true);
      window.__mychuClearLoginCapture=function(){
        try{
          document.removeEventListener('submit', capture, true);
          document.removeEventListener('click', onDocClick, true);
          document.removeEventListener('keydown', onDocKey, true);
        }catch(e){}
        window.__mychuLoginCapture=null;
        window.__mychuLoginCaptureInstalled=false;
      };
      return 'installed';
    }catch(e){return 'err';}})()`;
    this.controller.runJavaScript(script).then((res: string) => {
      hilog.info(0x0000, 'MyCHU', 'login capture script: %{public}s', res);
    }).catch((err: Error) => {
      hilog.info(0x0000, 'MyCHU', 'login capture script failed: %{public}s', err.message);
    });
  }

  private reloadFreshLogin(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync();
    } catch (e) {
      // 忽略清理失败
    }
    this.errorText = '';
    this.finishing = false;
    this.handled = false;
    this.clearCapturedCredential();
    try {
      this.controller.loadUrl(Endpoints.idsAuthBase);
    } catch (e) {
      // 页面尚未绑定 controller 时忽略
    }
  }

  /** 按原项目 _collectNativeCookies 的方式，从多个 CAS URL 合并 Cookie（含 /authserver 路径下的）。 */
  private collectCookies(currentUrl: string): string {
    const jar: Map<string, string> = new Map<string, string>();
    const urls: string[] = [];
    if (currentUrl.length > 0) {
      urls.push(currentUrl);
    }
    for (const u of COOKIE_URLS) {
      urls.push(u);
    }
    for (const u of urls) {
      try {
        const raw = webview.WebCookieManager.fetchCookieSync(u);
        if (raw.length === 0) {
          continue;
        }
        for (const part of raw.split(';')) {
          const pair = part.trim();
          const eq = pair.indexOf('=');
          if (eq <= 0) {
            continue;
          }
          jar.set(pair.substring(0, eq).trim(), pair.substring(eq + 1).trim());
        }
      } catch (e) {
        // 某个 URL 没有 Cookie 时忽略
      }
    }
    const parts: string[] = [];
    jar.forEach((value: string, name: string) => {
      parts.push(`${name}=${value}`);
    });
    return parts.join('; ');
  }

  /** 原项目 _hasLikelyAuthenticatedCookieNames：有 CASTGC，或已有 JSESSIONID 且已离开登录页。 */
  private hasAuthenticatedCookies(cookieHeader: string, currentUrl: string): boolean {
    const upper = cookieHeader.toUpperCase();
    if (upper.indexOf('CASTGC') >= 0) {
      return true;
    }
    const hasSession = upper.indexOf('JSESSIONID') >= 0;
    let path = '';
    const hostIdx = currentUrl.indexOf('ids.chd.edu.cn');
    if (hostIdx >= 0) {
      const rest = currentUrl.substring(hostIdx + 'ids.chd.edu.cn'.length);
      const q = rest.indexOf('?');
      path = q >= 0 ? rest.substring(0, q) : rest;
    }
    const pastLogin = path.length > 1 && path.indexOf('/authserver') !== 0 && path !== '/';
    return hasSession && pastLogin;
  }

  private isIdsUrl(url: string): boolean {
    return url.indexOf('ids.chd.edu.cn') >= 0 || url.indexOf('identity.chd.edu.cn') >= 0;
  }

  /** 与官方 login.js 的 showTabHeadAndDiv('userNameLogin') 等价：确保账号密码表单注入到 loginViewDiv。 */
  private ensureLoginForm(url: string): void {
    if (url.indexOf('ids.chd.edu.cn') < 0) {
      return;
    }
    const script: string = `(function(){try{
      var v=document.getElementById('loginViewDiv');
      if(!v){return 'no-view';}
      var n=v.children.length;
      if(n===0){
        var p=document.getElementById('pwdLoginDiv');
        if(!p){return 'no-pwd';}
        v.innerHTML=p.innerHTML;
        var a=document.getElementById('phoneLoginSpan');
        if(a){a.style.display='';}
        var b=document.getElementById('pwdLoginSpan');
        if(b){b.style.display='none';}
        if(typeof checkNeedCaptcha==='function'){try{checkNeedCaptcha();}catch(e){}}
        return 'injected:'+v.children.length+' jq='+(typeof jQuery)+' utils='+(typeof utils);
      }
      return 'ok:'+n+' jq='+(typeof jQuery)+' utils='+(typeof utils);
    }catch(e){return 'err:'+e.message;}})()`;
    this.controller.runJavaScript(script).then((res: string) => {
      hilog.info(0x0000, 'MyCHU', 'login form probe: %{public}s', res);
    }).catch((err: Error) => {
      hilog.info(0x0000, 'MyCHU', 'login form probe failed: %{public}s', err.message);
    });
    this.installCaptureScript();
  }

  /** 在当前已登录页面上下文里用同步 XHR 跑原版两级探针，Cookie 由 WebView 按路径自动携带。 */
  private async probeInPage(): Promise<PageProbeResult> {
    const script: string = `(function(){
      var res={auth:false,uid:'',name:'',info:''};
      try{
        var x=new XMLHttpRequest();
        x.open('GET','/personalInfo/common/getUserInfo',false);
        x.setRequestHeader('Accept','application/json, text/plain, */*');
        x.setRequestHeader('X-Requested-With','XMLHttpRequest');
        x.send();
        res.info+='u:'+x.status+' '+(x.responseURL||'');
        if(x.status===200){
          try{
            var d=JSON.parse(x.responseText);
            if(d && String(d.code)==='0' && d.message==='SUCCESS' && d.datas && d.datas.uid){
              res.auth=true;
              res.uid=String(d.datas.uid);
              var infoKeys=['name','realName','realname','cn','nickName','nickname','xm','userName'];
              for(var ik=0;ik<infoKeys.length;ik++){
                var iv=d.datas[infoKeys[ik]];
                if(typeof iv==='string'){
                  var it=iv.replace(/^\\s+|\\s+$/g,'');
                  if(it.length>=2 && it.length<=20 && !/^[0-9]+$/.test(it) && it!=='用户' && it!=='学生在校'){
                    res.name=it;
                    break;
                  }
                }
              }
            }
          }catch(e){}
        }
      }catch(e){res.info+=' uerr:'+e.message;}
      if(!res.auth){
        try{
          var y=new XMLHttpRequest();
          y.open('GET','/authserver/index.do',false);
          y.send();
          var u=y.responseURL||'';
          res.info+=' | i:'+y.status+' '+u;
          if(u.indexOf('/personalInfo/personCenter')>=0 || u.indexOf('/personalInfo/personalMobile/index.html')>=0){
            res.auth=true;
          }
        }catch(e){res.info+=' ierr:'+e.message;}
      }
      if(res.auth && (!res.uid || !res.name)){
        try{
          var txt='';
          if(document.body && document.body.innerText){txt+=document.body.innerText;}
          if(document.documentElement && document.documentElement.innerText){txt+='\\n'+document.documentElement.innerText;}
          if(document.body && document.body.textContent){txt+='\\n'+document.body.textContent;}
          var rawLines=txt.split('\\n');
          var clean=[];
          for(var k=0;k<rawLines.length;k++){
            var t=rawLines[k].replace(/^\\s+|\\s+$/g,'');
            if(t.length>0 && clean.indexOf(t)<0){clean.push(t);}
          }
          if(!res.uid){
            var m=txt.match(new RegExp('(?:^|[^0-9])(20[0-9]{7,10})(?![0-9])'));
            if(m){res.uid=m[1];}
          }
          if(!res.name){
            var bad=['个人中心','统一身份认证','关联账号','第三方账号','登录别名','手机号','邮箱','登录密码',
              '生物识别','安全令牌','可信浏览器管理','账号设置','修改密码','个人信息','我的账号','用户中心'];
            var goodName=function(s){
              var v=String(s||'').replace(/^\\s+|\\s+$/g,'');
              if(v.length<2 || v.length>16){return '';}
              if(/^[0-9]+$/.test(v)){return '';}
              if(!/^[\\u4e00-\\u9fa5A-Za-z·]+$/.test(v)){return '';}
              for(var bi=0;bi<bad.length;bi++){
                if(v.indexOf(bad[bi])>=0){return '';}
              }
              for(var bi=0;bi<bad.length;bi++){
                if(bad[bi].indexOf(v)>=0){return '';}
              }
              return v;
            };
            // 个人中心卡片形如“边新征 · 2025905607”或“边新征 · 202590...”，姓名在分隔符左侧。
            var cardRe=/(?:^|[\\n\\r\\t])\\s*([\\u4e00-\\u9fa5A-Za-z·]{2,12})\\s*[·•・]\\s*20[0-9]{3,10}/g;
            var cm=cardRe.exec(txt);
            if(cm){
              var cn=goodName(cm[1]);
              if(cn.length>0){res.name=cn;}
            }
            if(!res.name){
              var labelRe=/(?:真实姓名|姓\\s*名)\\s*[:：]\\s*([\\u4e00-\\u9fa5·]{2,12})/;
              var lm=labelRe.exec(txt);
              if(lm){
                var ln=goodName(lm[1]);
                if(ln.length>0){res.name=ln;}
              }
            }
            if(!res.name){
              for(var li=0;li<clean.length;li++){
                var parts=clean[li].split(/[·•・]/);
                if(parts.length>=2 && /20[0-9]{3,}/.test(clean[li])){
                  var pn=goodName(parts[0]);
                  if(pn.length>0){res.name=pn;break;}
                }
              }
            }
          }
          res.info+=' lines:'+clean.slice(0,8).join('|');
        }catch(e){res.info+=' txterr:'+e.message;}
      }
      return JSON.stringify(res);
    })()`;
    try {
      const raw: string = await this.controller.runJavaScript(script);
      let payload: string = raw;
      if (raw.length > 0 && raw.charAt(0) === '"') {
        try {
          payload = JSON.parse(raw) as string;
        } catch (e) {
          payload = raw;
        }
      }
      const parsed = JSON.parse(payload) as PageProbeResult;
      return parsed;
    } catch (e) {
      return { auth: false, uid: '', name: '', info: 'js probe failed' };
    }
  }

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private async onPageFinished(url: string): Promise<void> {
    this.lastUrl = url;
    if (this.finishing || !this.isIdsUrl(url)) {
      return;
    }
    if (url.indexOf('/authserver/login') >= 0) {
      this.errorText = '';
      this.canRetryProbe = false;
      this.ensureLoginForm(url);
      return;
    }
    let hostPath = '';
    const hostIdx = url.indexOf('ids.chd.edu.cn');
    if (hostIdx >= 0) {
      const rest = url.substring(hostIdx + 'ids.chd.edu.cn'.length);
      const q = rest.indexOf('?');
      hostPath = q >= 0 ? rest.substring(0, q) : rest;
    }
    if (hostPath === '' || hostPath === '/') {
      this.ensureLoginForm(url);
      return;
    }
    this.ensureLoginForm(url);
    const cookieHeader = this.collectCookies(url);
    if (!this.hasAuthenticatedCookies(cookieHeader, url)) {
      return;
    }
    this.finishing = true;
    try {
      let probe: PageProbeResult = await this.probeInPage();
      // 个人中心是前端渲染页面：手机上首屏可能比探针慢，多等几次直到学号、姓名都渲染出来。
      let attempts = 0;
      while (probe.auth && (probe.uid.length === 0 || probe.name.length === 0) && attempts < 10) {
        await this.delay(600);
        attempts++;
        probe = await this.probeInPage();
      }
      hilog.info(0x0000, 'MyCHU', 'page identity probe: %{public}s url=%{public}s',
        probe.info.substring(0, Math.min(200, probe.info.length)), url);
      if (probe.auth) {
        // 页面文本没读到学号也先交给门户资料补全（getLoginUser 的 userAccount 即学号）。
        const result: LoginResult = await AuthService.finalizeVerifiedLogin(probe.uid, probe.name, cookieHeader);
        if (result.ok) {
          const confirmedUid = probe.uid.trim().length > 0 ? probe.uid.trim() : AuthService.uid();
          await this.persistCapturedCredential(confirmedUid);
          this.canRetryProbe = false;
          AppStorage.setOrCreate('isLoggedIn', true);
          promptAction.showToast({ message: '登录成功', duration: 1500 });
          router.back();
          return;
        }
        this.errorText = result.message;
        this.canRetryProbe = true;
      } else {
        this.errorText = '统一身份认证尚未完成，请完成登录后再试';
        this.canRetryProbe = false;
      }
    } catch (e) {
      this.errorText = '读取登录状态失败，请返回重试';
    }
    this.finishing = false;
  }

  /** 不清理 Cookie，直接在当前已登录页面上重试读取学号。 */
  private retryReadIdentity(): void {
    if (this.finishing || this.lastUrl.length === 0) {
      return;
    }
    this.errorText = '';
    this.canRetryProbe = false;
    this.handled = false;
    this.onPageFinished(this.lastUrl);
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(28)
          .fontColor(AppColor.text)
          .width(40)
          .height(40)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            router.back();
          })
        Text('长安大学统一身份认证')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColor.text)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Text('↻')
          .fontSize(22)
          .fontColor(AppColor.text)
          .width(40)
          .height(40)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.reloadFreshLogin();
          })
      }
      .width('100%')
      .height(48)
      .padding({ left: 8, right: 8 })
      .backgroundColor(AppColor.card)

      if (this.errorText.length > 0) {
        Row({ space: 10 }) {
          Text(this.errorText)
            .fontSize(13)
            .fontColor(AppColor.error)
            .layoutWeight(1)
          if (this.canRetryProbe) {
            Text('重试读取')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColor.seed)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(AppColor.card)
              .borderRadius(12)
              .onClick(() => {
                this.retryReadIdentity();
              })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 12, top: 6, bottom: 6 })
        .backgroundColor(AppColor.brandLight)
      }

      Stack() {
        Web({ src: Endpoints.idsAuthBase, controller: this.controller })
          .width('100%')
          .height('100%')
          .backgroundColor(AppColor.card)
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .geolocationAccess(true)
          .fileAccess(false)
          .javaScriptProxy({
            object: this.captureBridge,
            name: 'MyCHUCapture',
            methodList: ['captureLogin'],
            controller: this.controller
          })
          .onConsole((event) => {
            if (event) {
              try {
                const msg = event.message.getMessage();
                hilog.info(0x0000, 'MyCHU', 'web console: %{public}s', msg.substring(0, Math.min(300, msg.length)));
              } catch (e) {
                // 忽略控制台消息读取异常
              }
            }
            return false;
          })
          .onPageBegin((event) => {
            if (event && event.url.indexOf('/authserver/login') >= 0 && this.errorText.length > 0) {
              this.errorText = '';
            }
          })
          .onPageEnd((event) => {
            if (event) {
              this.onPageFinished(event.url);
            }
          })

        if (this.finishing) {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(44)
              .height(44)
              .color(AppColor.seed)
            Text('正在确认登录状态…')
              .fontSize(14)
              .fontColor(AppColor.text)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor(AppColor.glassSoft)
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}
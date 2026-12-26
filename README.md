# MyCHU 鸿蒙原生版

长安大学校园助手 MyCHU 的 HarmonyOS 原生重写版，使用 ArkTS / ArkUI 开发，当前仅适配**渭水校区**，单账号自用。

本项目参考 [RinnMoe/MyCHU](https://github.com/RinnMoe/my_chu) 的功能与交互，将原 Flutter 版本按鸿蒙原生方式重新实现，延续原项目的 MPL 2.0 开源协议与署名。应用名称和图标沿用原项目作者素材，本仓库不是官方版本，与原项目作者没有隶属或合作关系。

- **应用名称**：MyCHU
- **包名**：`com.mychu.ws`
- **当前版本**：`0.1.3`（versionCode `1000003`）
- **开发框架**：HarmonyOS Stage 模型，ArkTS / ArkUI
- **SDK**：`targetSdkVersion` / `compatibleSdkVersion` 均为 `26.0.0`
- **开发工具**：DevEco Studio 26.0 及以上
- **验证设备**：HUAWEI Pura 80 Pro（HarmonyOS 7.0）

## 功能概览

### 统一身份认证与登录保活

- 登录始终跳转长安大学官方统一身份认证页面，不保存明文密码到普通偏好存储。
- 同意首次「保持登录说明」后，使用 HarmonyOS Asset Store Kit 安全保存登录凭据；会话过期、冷启动或隔天打开时由后台静默重登并同步 WebView Cookie。
- 只有「我的 → 退出登录」才会清除本地账号、Cookie 与已保存凭据；断网或学校要求验证码时不会误清本地登录信息。

### 教务与学习

- 首页今日课表、天气、常用功能入口与通知公告。
- 课表导入、学期切换、周次切换、左右滑动切周与滑入滑出动画、课程块外观自定义。
- 成绩、考试安排、校历、空教室查询、全校排课查询、体测计算器。
- 教务系统、第二课堂、长大体育、实验选课、畅课 / 签到 / 课件、评教、我在长大、课堂实录等 WebView 应用。

### 生活服务

- 宿舍电费、图书馆预约、通勤车、频道资料站、电子可信文档等。

### 校园地图

- 室外区域内嵌花瓣地图 `MapComponent`，通过镜头边界与比例尺范围将视野限制在渭水校区附近，不裁剪底图。
- 支持花瓣地图定位蓝点、「定位」与「回到校区」，深色模式下切换官方夜间底图。
- 保留鸿远一区、明远 B 区、修远二区、修远三区四栋教学楼的室内楼层图。

### 个性化与桌面小组件

- 沉浸光感悬浮底部导航栏（HdsTabs + 系统 Symbol 图标）。
- 底部导航页签支持显示 / 隐藏与排序；首页常用功能支持增删、排序与恢复默认。
- 外观模式支持跟随系统 / 浅色 / 深色。
- 今日课表 2×4、本周课表 4×4 桌面小组件。

## 与上游原项目的区别

- 使用 ArkTS / ArkUI 原生重写原 Flutter 项目功能，仅保留面向渭水校区的单账号功能集合。
- 新增鸿蒙原生登录保活、桌面小组件、沉浸光感底部导航、导航与常用功能自定义、深色模式，以及花瓣地图室外 + 室内地图。
- 裁剪了课程空间、云达人、充电桩、问 Yui AI 助手、初小卖、学信网、网络自服、邮箱、淘宝、违规车、义诊等原项目功能。
- 未接入原项目作者的私有云服务。

## 工程结构

```text
.
├─ AppScope/                              应用级配置、应用名与图标资源
├─ entry/
│  ├─ build-profile.json5                 模块构建配置
│  ├─ src/main/
│  │  ├─ module.json5                     权限、Ability、小组件与备份扩展
│  │  ├─ ets/
│  │  │  ├─ entryability/                 启动入口、主题初始化与深浅色监听
│  │  │  ├─ entryformability/             桌面小组件扩展
│  │  │  ├─ pages/                        页面（首页框架、课表、地图、个性化、WebView 应用等）
│  │  │  ├─ views/                        首页、课表、应用、我的等主视图
│  │  │  ├─ common/                       主题、图标、路由与网络基础组件
│  │  │  ├─ model/                        课表、个性化、外观等数据模型
│  │  │  └─ services/                     认证保活、课表、地图、小组件与业务服务
│  │  └─ resources/                       字符串、图标、rawfile 地图数据与配置
│  ├─ src/ohosTest/                       仪器测试模板
│  ├─ src/test/                           本地单元测试模板
│  └─ src/mock/                           测试 mock 配置
├─ hvigor/                                Hvigor 构建配置
├─ build-profile.json5                    产品配置与 Map Kit capability（不含签名凭据）
├─ oh-package.json5 / oh-package-lock.json5
├─ LICENSE                                Mozilla Public License 2.0
├─ NOTICE                                 上游署名与修改说明
└─ README.md
```

## 构建与运行

### 环境要求

1. 安装 DevEco Studio 26.0 或更新版本，并确保已安装 HarmonyOS SDK API 26。
2. 使用 DevEco Studio 内置的 Node.js、JDK、ohpm 与 Hvigor，无需单独配置。
3. 准备一台 HarmonyOS 7.0 及以上真机或模拟器。花瓣地图功能建议使用真机验证。

### 使用 DevEco Studio 构建

1. 克隆仓库后，用 DevEco Studio 打开工程根目录，等待 Sync 自动下载依赖。
2. 进入 `File → Project Structure → Signing Configs`，勾选 `Automatically generate signature` 完成自动签名。
3. **Map Kit 配置**：本工程包名为 `com.mychu.ws`，`build-profile.json5` 中已声明 `com.huawei.service.mapkit` capability。用于真机调试的签名 Profile 需要关联同一包名，并在 AppGallery Connect 中开通 Map Kit、将调试设备加入目标设备列表，否则花瓣地图可能加载失败或白屏。
4. 顶部选择 `entry` 模块与真机 / 模拟器，执行 `Build → Build Hap(s)/APP(s) → Build Hap(s)`。
5. 调试包位于 `entry/build/default/outputs/default/`；安装到真机前请确认签名配置已生效。

> 仓库中的 `build-profile.json5` 有意不包含任何签名证书路径、Profile 或口令密文，克隆后需要按本机环境重新自动签名。

### 命令行构建（可选）

在 PowerShell 7 中先将 DevEco Studio 的 SDK、Node、JDK、ohpm 与 Hvigor 加入环境变量，然后在工程根目录执行：

```powershell
hvigorw.bat assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

不同版本 DevEco Studio 自带工具的目录可能不同，请以本机安装路径为准。Map Kit 调试 Profile 建议使用 `debug` 构建；如需 `release` 发布包，请在 AppGallery Connect 配置正式发布证书与包含 Map Kit 能力的 Release Profile。

### 真机安装（hdc）

```powershell
hdc install -r entry\build\default\outputs\default\entry-default-signed.hap
hdc shell aa start -a EntryAbility -b com.mychu.ws
```

## 隐私与安全说明

- 本仓库不包含任何签名证书、密钥、账号、Cookie、学号、姓名、个人截图或本机路径。
- 登录凭据仅在用户同意后保存到 HarmonyOS Asset Store Kit，不写入普通 Preferences，也不输出到日志。
- 退出登录会清除本地账号、原生 Cookie、WebView Cookie、已保存凭据与移动校园 token。
- 仓库不包含原项目 Flutter 源码目录、构建缓存、`oh_modules`、`local.properties` 及 HAP 构建产物。

## 致谢

- 感谢 [RinnMoe](https://github.com/RinnMoe) 开源原项目 [MyCHU](https://github.com/RinnMoe/my_chu)：本项目的功能设计、页面思路、应用名称、图标及部分校区数据来自原项目，原项目采用 MPL 2.0 协议。
- 感谢原项目 README 中致谢的 [HFUT-Schedule](https://github.com/Chiu-xaH/HFUT-Schedule) 与 [DanXi](https://github.com/DanXi-Dev/DanXi) 提供的灵感与开源实践。
- 感谢 HarmonyOS、ArkUI、DevEco Studio、HdsTabs 与花瓣地图 / Map Kit 提供的平台能力。
- 感谢长安大学相关校园服务的开放接口与所有开源社区贡献者。

## 开源协议

本项目遵循原项目的 **Mozilla Public License 2.0（MPL-2.0）**，完整协议见 [LICENSE](LICENSE)。

- 本仓库包含基于原项目修改而来的内容，修改部分同样受 MPL 2.0 约束；修改说明与上游署名见 [NOTICE](NOTICE)。
- 在分发本项目或其修改版本时，请保留 `LICENSE`、`NOTICE` 及原有署名信息，并按 MPL 2.0 的要求提供对应修改后的源代码。
- 本项目仅供学习与个人使用，请勿用于商业用途或违反学校相关规定的场景；使用校园服务时请遵守学校及服务提供方的使用条款。
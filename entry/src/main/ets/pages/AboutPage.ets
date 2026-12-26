import { router } from '@kit.ArkUI';
import { AppColor, AppSize } from '../common/Theme';

@Entry
@Component
struct AboutPage {
  @Builder
  private infoCard(title: string, lines: string[]) {
    Column({ space: 6 }) {
      Text(title)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColor.text)
        .width('100%')
      ForEach(lines, (line: string) => {
        Text(line)
          .fontSize(12.5)
          .fontColor(AppColor.textSecondary)
          .lineHeight(19)
          .width('100%')
      }, (line: string, index: number) => `${title}-${index}`)
    }
    .width('100%')
    .padding(16)
    .backgroundColor(AppColor.card)
    .borderRadius(AppSize.cardRadius)
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(30)
          .fontColor(AppColor.text)
          .width(40)
          .height(40)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            router.back();
          })
        Text('关于 MyCHU')
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColor.text)
          .layoutWeight(1)
          .padding({ left: 4 })
        Blank().width(40)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 8, bottom: 4 })

      Scroll() {
        Column({ space: 12 }) {
          Column({ space: 8 }) {
            Image($r('app.media.app_icon'))
              .width(76)
              .height(76)
              .borderRadius(18)
            Text('MyCHU 鸿蒙原生版')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppColor.text)
            Text('版本 v0.1.3')
              .fontSize(13)
              .fontColor(AppColor.textSecondary)
            Text('面向长安大学的校园工具 · 非官方个人自用版')
              .fontSize(12)
              .fontColor(AppColor.textTertiary)
          }
          .width('100%')
          .padding({ top: 18, bottom: 18 })
          .backgroundColor(AppColor.card)
          .borderRadius(AppSize.cardRadius)

          this.infoCard('来源与致谢', [
            '基于原版 MyCHU v1.5.7 的功能与交互重制为鸿蒙原生 ArkTS / ArkUI 应用。',
            '原项目作者：RinnMoe；原项目遵循 MPL 2.0 协议，本应用保留原项目协议与署名。',
            '本应用为非官方重制版，仅个人自用，不公开分发，也不接入原作者的私有云服务。'
          ])

          this.infoCard('数据来源', [
            '数据来自长安大学统一身份认证、教务系统、移动校园、通知公告、空间预约等学校官方系统。',
            '登录始终在学校官方统一身份认证页面完成；同意“保持登录”后，学号与密码仅保存在本机系统安全存储中，用于会话过期时自动恢复登录，手动退出登录会立即清除。'
          ])

          this.infoCard('当前已实现', [
            '统一身份认证自动保活、首页速览、课表（教务导入 / 外观 / 切周）、空教室查询、成绩、考试安排、校历、通知公告。',
            '教务学习与生活服务应用、渭水校区花瓣地图与室内图、桌面小组件、底部导航与常用功能自定义、深色外观。'
          ])

          Text('MyCHU 鸿蒙原生版 · 仅供个人自用')
            .fontSize(11)
            .fontColor(AppColor.textTertiary)
            .padding({ top: 4, bottom: 8 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 32 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColor.bg)
  }
}
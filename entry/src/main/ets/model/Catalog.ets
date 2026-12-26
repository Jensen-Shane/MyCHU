/**
 * 应用目录（对齐 v1.5.7 AppRegistry，剔除已决定不做的 12 个应用）。
 * ready=false 表示尚未迁移完成，界面上显示“建设中”。
 */
export interface AppItem {
  id: string;
  name: string;
  desc: string;
  category: string;
  badge: string;
  tint: string;
  ready: boolean;
}

export class Catalog {
  static readonly categoryStudy: string = '教务学习';
  static readonly categoryLife: string = '生活服务';

  static all(): AppItem[] {
    return [
      { id: 'feature.academic.exams', name: '考试安排', desc: '查看考试时间与考场', category: Catalog.categoryStudy, badge: '考', tint: '#0A5CAD', ready: true },
      { id: 'feature.academic.grades', name: '成绩', desc: '各学期课程成绩与绩点', category: Catalog.categoryStudy, badge: '绩', tint: '#1E6FD9', ready: true },
      { id: 'feature.academic.calendar', name: '校历', desc: '教学周与节假日安排', category: Catalog.categoryStudy, badge: '历', tint: '#2B7A78', ready: true },
      { id: 'feature.classroom.usage', name: '空教室查询', desc: '按教学楼与节次查空闲教室', category: Catalog.categoryStudy, badge: '空', tint: '#3B6FD4', ready: true },
      { id: 'feature.portal.notices', name: '通知公告', desc: '校园通知与公告', category: Catalog.categoryStudy, badge: '告', tint: '#4C6EB1', ready: true },

      { id: 'feature.academic.web', name: '教务系统', desc: '打开教务网页版办事', category: Catalog.categoryStudy, badge: '教', tint: '#0A5CAD', ready: true },
      { id: 'feature.academic.syllabus', name: '全校排课查询', desc: '查询全校开课与上课时间', category: Catalog.categoryStudy, badge: '排', tint: '#3568C4', ready: true },
      { id: 'feature.quality.assurance', name: '评教系统', desc: '期末教学质量评价', category: Catalog.categoryStudy, badge: '评', tint: '#5470C6', ready: true },
      { id: 'feature.sports', name: '长大体育', desc: '场馆预约、体测成绩、体育选课', category: Catalog.categoryStudy, badge: '体', tint: '#2E7D32', ready: true },
      { id: 'feature.fitness.calculator', name: '体测计算器', desc: '按标准计算体测成绩', category: Catalog.categoryStudy, badge: '测', tint: '#43A047', ready: true },
      { id: 'feature.second.classroom', name: '第二课堂', desc: '二课活动报名', category: Catalog.categoryStudy, badge: '课', tint: '#5B8DEF', ready: true },
      { id: 'feature.experiment.course.selection', name: '实验选课', desc: '实验课程选课与课表', category: Catalog.categoryStudy, badge: '实', tint: '#3F7CAC', ready: true },
      { id: 'feature.course.online', name: '畅课课件下载', desc: '浏览与下载畅课课件', category: Catalog.categoryStudy, badge: '件', tint: '#2C6E91', ready: true },
      { id: 'feature.tronclass.mobile', name: '畅课', desc: '畅课移动端', category: Catalog.categoryStudy, badge: '畅', tint: '#2F7ED8', ready: true },
      { id: 'feature.tronclass.rollcall', name: '畅课签到', desc: '课堂签到与签到码', category: Catalog.categoryStudy, badge: '签', tint: '#1F8A70', ready: true },
      { id: 'feature.classroom.recording', name: '课堂实录', desc: '课堂直播与回放', category: Catalog.categoryStudy, badge: '录', tint: '#6A5ACD', ready: true },
      { id: 'feature.wozaichangda', name: '我在长大', desc: '学工服务与常用事务', category: Catalog.categoryStudy, badge: '我', tint: '#0A5CAD', ready: true },
      { id: 'feature.chaoxing', name: '学习通', desc: '超星课程、作业与考试', category: Catalog.categoryStudy, badge: '学', tint: '#E65C2E', ready: true },
      { id: 'feature.zhihuishu', name: '智慧树', desc: '智慧树课程、作业与考试', category: Catalog.categoryStudy, badge: '智', tint: '#2A9D8F', ready: true },

      { id: 'feature.dorm.electricity', name: '宿舍电费', desc: '电表余额与用电账单', category: Catalog.categoryLife, badge: '电', tint: '#E9A23B', ready: true },
      { id: 'feature.library.opac', name: '图书馆服务', desc: '馆藏检索与借阅记录', category: Catalog.categoryLife, badge: '书', tint: '#8E6C4A', ready: true },
      { id: 'feature.library.seat', name: '图书馆预约', desc: '短约/长约座位预约', category: Catalog.categoryLife, badge: '座', tint: '#B08968', ready: true },
      { id: 'feature.channel.resources', name: '频道资料站', desc: '校园学习资料浏览下载', category: Catalog.categoryLife, badge: '料', tint: '#5C6BC0', ready: true },
      { id: 'feature.commuter.bus', name: '通勤车', desc: '班次与站点查询', category: Catalog.categoryLife, badge: '车', tint: '#00897B', ready: true },
      { id: 'feature.trusted.docs', name: '可信电子文档', desc: '在线开具成绩证明等', category: Catalog.categoryLife, badge: '证', tint: '#7B61FF', ready: true }
    ];
  }
}
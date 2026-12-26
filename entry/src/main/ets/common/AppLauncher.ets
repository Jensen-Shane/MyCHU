import { router } from '@kit.ArkUI';

/** 根据应用 id 打开对应页面；未迁移完成返回 false。 */
export class AppLauncher {
  static open(id: string): boolean {
    switch (id) {
      case 'feature.classroom.usage':
        router.pushUrl({ url: 'pages/ClassroomPage' });
        return true;
      case 'feature.academic.grades':
        router.pushUrl({ url: 'pages/GradesPage' });
        return true;
      case 'feature.academic.exams':
        router.pushUrl({ url: 'pages/ExamsPage' });
        return true;
      case 'feature.academic.syllabus':
        router.pushUrl({ url: 'pages/SyllabusPage' });
        return true;
      case 'feature.academic.web':
        router.pushUrl({ url: 'pages/AcademicWebPage' });
        return true;
      case 'feature.second.classroom':
        router.pushUrl({ url: 'pages/SecondClassroomPage' });
        return true;
      case 'feature.sports':
        router.pushUrl({ url: 'pages/SportsPage' });
        return true;
      case 'feature.experiment.course.selection':
        router.pushUrl({ url: 'pages/ExperimentCoursePage' });
        return true;
      case 'feature.tronclass.mobile':
        router.pushUrl({ url: 'pages/TronclassPage' });
        return true;
      case 'feature.quality.assurance':
        router.pushUrl({ url: 'pages/QualityAssurancePage' });
        return true;
      case 'feature.wozaichangda':
        router.pushUrl({ url: 'pages/WozaichangdaPage' });
        return true;
      case 'feature.course.online':
        router.pushUrl({ url: 'pages/TronclassCoursewarePage' });
        return true;
      case 'feature.classroom.recording':
        router.pushUrl({ url: 'pages/ClassroomRecordingPage' });
        return true;
      case 'feature.tronclass.rollcall':
        router.pushUrl({ url: 'pages/TronclassRollcallPage' });
        return true;
      case 'feature.chaoxing':
        router.pushUrl({ url: 'pages/ChaoxingPage' });
        return true;
      case 'feature.zhihuishu':
        router.pushUrl({ url: 'pages/ZhihuishuPage' });
        return true;
      case 'feature.trusted.docs':
        router.pushUrl({ url: 'pages/TrustedDocsPage' });
        return true;
      case 'feature.library.opac':
        router.pushUrl({ url: 'pages/LibraryPage' });
        return true;
      case 'feature.library.seat':
        router.pushUrl({ url: 'pages/LibrarySeatPage' });
        return true;
      case 'feature.channel.resources':
        router.pushUrl({ url: 'pages/ChannelResourcesPage' });
        return true;
      case 'feature.commuter.bus':
        router.pushUrl({ url: 'pages/CommuterBusPage' });
        return true;
      case 'feature.dorm.electricity':
        router.pushUrl({ url: 'pages/DormElectricityPage' });
        return true;
      case 'feature.academic.calendar':
        router.pushUrl({ url: 'pages/CalendarPage' });
        return true;
      case 'feature.portal.notices':
        router.pushUrl({ url: 'pages/NoticePage' });
        return true;
      case 'feature.fitness.calculator':
        router.pushUrl({ url: 'pages/FitnessTestPage' });
        return true;
      default:
        return false;
    }
  }
}
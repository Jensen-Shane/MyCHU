/**
 * 校园服务端点（摘自原项目 lib/services/service_endpoints.dart）。
 * 只保留 v0.1 核心版及后续会用到的公开地址。
 */
export class Endpoints {
  static readonly idsAuthBase: string = 'https://ids.chd.edu.cn';
  static readonly idsAuthLogin: string = 'https://ids.chd.edu.cn/authserver/login';
  static readonly idsAuthLogout: string = 'https://ids.chd.edu.cn/authserver/logout';
  static readonly idsAuthIndex: string = 'https://ids.chd.edu.cn/authserver/index.do';
  static readonly idsUserInfo: string = 'https://ids.chd.edu.cn/personalInfo/common/getUserInfo';
  static readonly identityBase: string = 'https://identity.chd.edu.cn';
  static readonly portalBase: string = 'https://portal.chd.edu.cn';
  static readonly portalGetLoginUser: string = 'https://portal.chd.edu.cn/getLoginUser';
  static readonly academicAffairsBase: string = 'http://bkjw.chd.edu.cn';
  static readonly academicAffairsHome: string = 'http://bkjw.chd.edu.cn/eams/home.action';
  static readonly academicExam: string = 'http://bkjw.chd.edu.cn/eams/stdExamTable.action';
  static readonly academicExamDetail: string = 'http://bkjw.chd.edu.cn/eams/stdExamTable!examTable.action';
  static readonly academicSyllabus: string = 'http://bkjw.chd.edu.cn/eams/stdSyllabus.action';
  static readonly academicSyllabusSearch: string = 'http://bkjw.chd.edu.cn/eams/stdSyllabus!search.action';
  static readonly academicSyllabusDataQuery: string = 'http://bkjw.chd.edu.cn/eams/dataQuery.action';
  static readonly academicHistoryGrade: string =
    'http://bkjw.chd.edu.cn/eams/teach/grade/course/person!historyCourseGrade.action?projectType=MAJOR';
  static readonly classroomUsageHome: string = 'https://roomis.chd.edu.cn';
  static readonly classroomUsageApi: string = 'https://roomis-api.chd.edu.cn';
  static readonly roomisOidcAuthorize: string =
    'https://identity.chd.edu.cn/auth/realms/chd/protocol/openid-connect/auth';
  static readonly roomisOidcToken: string =
    'https://identity.chd.edu.cn/auth/realms/chd/protocol/openid-connect/token';
  static readonly roomisOidcRedirect: string = 'https://roomis-mobile.chd.edu.cn/login/identity';
  static readonly roomisIdentityTokens: string = 'https://roomis.chd.edu.cn/identity/tokens';
  static readonly roomisApiLocations: string = 'https://roomis-api.chd.edu.cn/api/user/locations';
  static readonly roomisApiSpacesSearch: string = 'https://roomis-api.chd.edu.cn/api/spaces/search';
  static readonly roomisApiSpaceEventsBase: string = 'https://roomis-api.chd.edu.cn/api/booking/spaces';
  static readonly campusAppBase: string = 'https://app.chd.edu.cn';
  static readonly mobileCampusSchoolId: number = 138;
  static readonly mobileCampusSdkAppKey: string = '86fe3650';
  static readonly mobileCampusSignAppKey: string = 'GiITvn';
  static readonly idsMobileCallback: string =
    'https://ids.chd.edu.cn/authserver/mobile/callback?appId=963450004020658176';
  static readonly idsMobileCallbackLogin: string =
    'https://ids.chd.edu.cn/authserver/login?service=' +
    'https%3A%2F%2Fids.chd.edu.cn%2Fauthserver%2Fmobile%2Fcallback%3FappId%3D963450004020658176' +
    '&login_type=mobileLogin';
  static readonly mobileCampusWmaLogin: string = 'https://app.chd.edu.cn/casCampus_wma/chd/138/login';
  static readonly mobileCampusVerify: string =
    'https://app.chd.edu.cn/baseCampus/sdkOpen/verifyWithoutToken.do';
  static readonly mobileCampusSkipLogin: string =
    'https://app.chd.edu.cn/baseCampus/login/skipLogin.do';
  static readonly mobileCampusUserInfo: string =
    'https://app.chd.edu.cn/baseCampus/user/getUserInfo.do';
  static readonly mobileCampusCalendarTerms: string = 'https://app.chd.edu.cn/oaCampus/sc/getXnXq.do';
  static readonly mobileCampusCalendarData: string = 'https://app.chd.edu.cn/oaCampus/sc/getSchoolTime.do';
  static readonly mobileCampusMessageBase: string = 'https://app.chd.edu.cn/newsCampus/message';
  static readonly openMeteoForecast: string = 'https://api.open-meteo.com/v1/forecast';
  static readonly weishuiLatitude: number = 34.37162;
  static readonly weishuiLongitude: number = 108.89754;
}
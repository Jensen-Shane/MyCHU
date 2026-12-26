import {
  SyllabusCourseRow,
  SyllabusJson,
  SyllabusPageData,
  SyllabusSearchFilters,
  SyllabusSemesterOption
} from '../model/Syllabus';

/**
 * 全校排课查询：在隐藏 ArkWeb 的 bkjw.chd.edu.cn 页面上下文中提交表单。
 * 请求字段、响应解析规则均对齐原版 AcademicAffairsService / AcademicAffairsHtmlParser。
 */

export class SyllabusOverviewPayload {
  title: string = '';
  url: string = '';
  ready: string = '';
  tagId: string = '';
  defaultId: string = '';
  textHead: string = '';
  error: string = '';
}

export class SyllabusTextPayload {
  status: number = 0;
  url: string = '';
  auth: boolean = false;
  text: string = '';
  textHead: string = '';
  error: string = '';
}

export class SyllabusSearchPayload {
  status: number = 0;
  url: string = '';
  auth: boolean = false;
  error: string = '';
  errorCode: string = '';
  textHead: string = '';
  page: SyllabusPageData = new SyllabusPageData();
}

export const SYLLABUS_OVERVIEW_SCRIPT: string = `(function () {
  try {
    var tagId = '';
    var inputs = document.querySelectorAll('input');
    for (var i = 0; i < inputs.length; i++) {
      var cls = String(inputs[i].className || '').split(/\\s+/);
      if (cls.indexOf('calendar-text') >= 0) {
        tagId = String(inputs[i].id || '').trim();
        if (tagId) break;
      }
    }
    var defaultId = '';
    var scripts = document.querySelectorAll('script');
    for (var s = 0; s < scripts.length; s++) {
      var st = String(scripts[s].text || scripts[s].textContent || '');
      var m = /value\\s*:\\s*["']?([0-9]+)["']?/.exec(st);
      if (m) { defaultId = m[1]; break; }
    }
    var textHead = document.body ? String(document.body.innerText || '').substring(0, 240) : '';
    return JSON.stringify({
      title: String(document.title || ''),
      url: String(location.href),
      ready: String(document.readyState || ''),
      tagId: tagId,
      defaultId: defaultId,
      textHead: textHead
    });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()`;

function jsString(value: string): string {
  return JSON.stringify(value);
}

export function buildSemesterQueryScript(tagId: string, defaultId: string): string {
  return `(function () {
  try {
    var xhr = new XMLHttpRequest();
    xhr.open('POST', '/eams/dataQuery.action', false);
    xhr.withCredentials = true;
    xhr.setRequestHeader('Accept', 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8');
    xhr.setRequestHeader('Accept-Language', 'zh-CN,zh;q=0.9');
    xhr.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    xhr.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
    var params = new URLSearchParams();
    params.set('tagId', ${jsString(tagId)});
    params.set('dataType', 'semesterCalendar');
    params.set('value', ${jsString(defaultId)});
    params.set('empty', 'false');
    xhr.send(params.toString());
    var text = String(xhr.responseText || '');
    var finalUrl = String(xhr.responseURL || '');
    var lower = text.toLowerCase();
    var auth = xhr.status === 401 || xhr.status === 403 ||
      finalUrl.indexOf('ids.chd.edu.cn') >= 0 ||
      lower.indexOf('authserver/login') >= 0 ||
      lower.indexOf('统一身份认证') >= 0 ||
      lower.indexOf('cas login') >= 0;
    return JSON.stringify({
      status: xhr.status,
      url: finalUrl,
      auth: auth,
      text: text,
      textHead: text.substring(0, 240)
    });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()`;
}

export function buildSyllabusSearchScript(
  semesterId: string,
  filters: SyllabusSearchFilters,
  pageNo: number
): string {
  return `(function () {
  try {
    var xhr = new XMLHttpRequest();
    xhr.open('POST', '/eams/stdSyllabus!search.action', false);
    xhr.withCredentials = true;
    xhr.setRequestHeader('Accept', 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8');
    xhr.setRequestHeader('Accept-Language', 'zh-CN,zh;q=0.9');
    xhr.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
    xhr.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
    var params = new URLSearchParams();
    params.set('lesson.no', ${jsString(filters.lessonNo)});
    params.set('lesson.course.code', ${jsString(filters.courseCode)});
    params.set('lesson.course.name', ${jsString(filters.courseName)});
    params.set('lesson.courseType.name', ${jsString(filters.courseTypeName)});
    params.set('lesson.teachClass.name', ${jsString(filters.teachClassName)});
    params.set('teacher.name', ${jsString(filters.teacherName)});
    params.set('lesson.teachClass.stdCount', '');
    params.set('lesson.teachClass.limitCount', '');
    params.set('lesson.course.credits', '');
    params.set('lesson.coursePeriod', '');
    params.set('lesson.project.id', '1');
    params.set('lesson.semester.id', ${jsString(semesterId)});
    params.set('_', String(Date.now()));
    params.set('pageNo', '${pageNo}');
    xhr.send(params.toString());
    var status = xhr.status;
    var html = String(xhr.responseText || '');
    var finalUrl = String(xhr.responseURL || '');
    var lower = html.toLowerCase();
    var auth = status === 401 || status === 403 ||
      finalUrl.indexOf('ids.chd.edu.cn') >= 0 ||
      lower.indexOf('authserver/login') >= 0 ||
      lower.indexOf('统一身份认证') >= 0 ||
      lower.indexOf('cas login') >= 0;
    if (auth || status !== 200) {
      return JSON.stringify({
        status: status,
        url: finalUrl,
        auth: auth,
        rows: [],
        pageNo: ${pageNo},
        pageSize: 20,
        total: 0,
        hasMore: false,
        textHead: html.substring(0, 240)
      });
    }
    var doc = new DOMParser().parseFromString(html, 'text/html');
    var required = ['课程序号', '课程代码', '课程名称', '课程类别', '教学班', '教师', '实际', '上限', '学分', '学时/周', '起止周'];
    function cellText(el) {
      return String(el.textContent || '').replace(/\\s+/g, ' ').trim();
    }
    function rowCells(row) {
      var out = [];
      var ch = row.children || [];
      for (var i = 0; i < ch.length; i++) {
        var tag = ch[i].tagName ? ch[i].tagName.toUpperCase() : '';
        if (tag === 'TD' || tag === 'TH') out.push(cellText(ch[i]));
      }
      return out;
    }
    function hasHeaders(values) {
      for (var i = 0; i < required.length; i++) {
        if (values.indexOf(required[i]) < 0) return false;
      }
      return true;
    }
    var table = null;
    var headers = [];
    var tables = doc.querySelectorAll('table');
    for (var ti = 0; ti < tables.length; ti++) {
      if (table) break;
      var trs = tables[ti].querySelectorAll('tr');
      for (var ri = 0; ri < trs.length; ri++) {
        var vals = rowCells(trs[ri]);
        if (hasHeaders(vals)) {
          table = tables[ti];
          headers = vals;
          break;
        }
      }
    }
    if (!table) {
      return JSON.stringify({
        status: status,
        url: finalUrl,
        auth: false,
        errorCode: 'no_table',
        rows: [],
        pageNo: ${pageNo},
        pageSize: 20,
        total: 0,
        hasMore: false,
        textHead: html.substring(0, 300)
      });
    }
    var bodyText = doc.body ? String(doc.body.textContent || '') : html;
    var pageNo = ${pageNo};
    var pageSize = 20;
    var total = 0;
    var pm = /pageInfo\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)\\s*\\)/.exec(bodyText);
    if (pm) {
      pageNo = parseInt(pm[1], 10);
      pageSize = parseInt(pm[2], 10);
      total = parseInt(pm[3], 10);
    }
    var contents = {};
    var cre = /contents\\['([^']+)'\\]='([^']*)'/g;
    var cm;
    while ((cm = cre.exec(bodyText)) !== null) {
      contents[cm[1]] = cm[2];
    }
    function extractLocation(line) {
      var keywords = ['教学楼', '实验楼', '图书馆', '明远', '修远', '鸿远', '北院', '教室', '楼', '实验室'];
      for (var i = 0; i < keywords.length; i++) {
        if (line.indexOf(keywords[i]) >= 0) return line;
      }
      var codeRe = /(?<![A-Za-z0-9])[A-Za-z]{1,8}(?:[\\s_-]*\\d){1,10}(?![A-Za-z0-9])/;
      if (codeRe.test(line)) return line;
      return '';
    }
    function parseEntries(raw) {
      if (!raw) return [];
      var normalized = String(raw)
        .replace(/<br\\s*\\/?>/gi, '\\n')
        .replace(/<[^>]+>/g, '')
        .replace(/&nbsp;/g, ' ');
      var lines = normalized.split('\\n');
      var entries = [];
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line) continue;
        var wm = /星期[一二三四五六日天]/.exec(line);
        var weekdayLabel = wm ? wm[0] : '';
        var pmm = /\\d{1,2}-\\d{1,2}/.exec(line);
        var periodText = pmm ? pmm[0] : '';
        var km = /\\[([^\\]]+)\\]/.exec(line);
        var weeksText = km ? String(km[1] || '').trim() : '';
        var teachers = '';
        if (weekdayLabel) {
          var parts = line.split(weekdayLabel);
          teachers = parts.length > 0 ? parts[0].trim() : '';
        }
        entries.push({
          teachers: teachers,
          weekdayLabel: weekdayLabel,
          periodText: periodText,
          weeksText: weeksText,
          location: extractLocation(line),
          rawText: line
        });
      }
      return entries;
    }
    var rows = [];
    var allRows = table.querySelectorAll('tr');
    for (var r = 0; r < allRows.length; r++) {
      var cbs = allRows[r].querySelectorAll('input[name="lesson.id"]');
      var lessonId = cbs.length > 0 ? String(cbs[0].getAttribute('value') || '').trim() : '';
      var cells = rowCells(allRows[r]);
      if (!lessonId || cells.length <= 1) continue;
      var data = {};
      for (var h = 1; h < headers.length; h++) {
        data[headers[h]] = h < cells.length ? cells[h] : '';
      }
      var sequence = data['课程序号'] || '';
      var name = data['课程名称'] || '';
      if (!sequence && !name) continue;
      rows.push({
        lessonId: lessonId,
        courseSequence: sequence,
        courseCode: data['课程代码'] || '',
        courseName: name,
        category: data['课程类别'] || '',
        teachClass: data['教学班'] || '',
        teachers: data['教师'] || '',
        actualCount: data['实际'] || '',
        limitCount: data['上限'] || '',
        credits: data['学分'] || '',
        periodPerWeek: data['学时/周'] || '',
        weekState: data['起止周'] || '',
        language: '',
        campus: '',
        scheduleEntries: parseEntries(contents[lessonId] || '')
      });
    }
    return JSON.stringify({
      status: status,
      url: finalUrl,
      auth: false,
      rows: rows,
      pageNo: pageNo,
      pageSize: pageSize,
      total: total,
      hasMore: pageNo * pageSize < total,
      textHead: html.substring(0, 240)
    });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()`;
}

function unwrapJsResult(raw: string): string | null {
  const text = raw.trim();
  if (text.length === 0 || text === 'null' || text === 'undefined') {
    return null;
  }
  try {
    const decoded = JSON.parse(text) as Object;
    if (typeof decoded === 'string') {
      return decoded as string;
    }
    return text;
  } catch (e) {
    return text;
  }
}

export function parseSyllabusOverviewPayload(raw: string): SyllabusOverviewPayload | null {
  const text = unwrapJsResult(raw);
  if (text === null || text.trim().length === 0) {
    return null;
  }
  try {
    const obj = JSON.parse(text) as Record<string, Object>;
    const p = new SyllabusOverviewPayload();
    p.title = SyllabusJson.str(obj, 'title');
    p.url = SyllabusJson.str(obj, 'url');
    p.ready = SyllabusJson.str(obj, 'ready');
    p.tagId = SyllabusJson.str(obj, 'tagId');
    p.defaultId = SyllabusJson.str(obj, 'defaultId');
    p.textHead = SyllabusJson.str(obj, 'textHead');
    p.error = SyllabusJson.str(obj, 'error');
    return p;
  } catch (e) {
    return null;
  }
}

export function parseSyllabusTextPayload(raw: string): SyllabusTextPayload | null {
  const text = unwrapJsResult(raw);
  if (text === null || text.trim().length === 0) {
    return null;
  }
  try {
    const obj = JSON.parse(text) as Record<string, Object>;
    const p = new SyllabusTextPayload();
    p.status = SyllabusJson.num(obj, 'status');
    p.url = SyllabusJson.str(obj, 'url');
    p.auth = SyllabusJson.bool(obj, 'auth');
    p.text = SyllabusJson.str(obj, 'text');
    p.textHead = SyllabusJson.str(obj, 'textHead');
    p.error = SyllabusJson.str(obj, 'error');
    return p;
  } catch (e) {
    return null;
  }
}

/**
 * 与 AcademicAffairsHtmlParser.parseSemesterCalendar 对齐。
 */
export function parseSemesterCalendar(text: string, fallbackSelectedId: string): SyllabusSemesterOption[] {
  let selected = '';
  const sel = text.match(/semesterId\s*:\s*["']?([0-9]+)["']?/);
  if (sel !== null) {
    selected = sel[1];
  }
  if (selected.length === 0) {
    const yearMatch = text.match(/yearIndex\s*:\s*["']?([0-9]+)["']?/);
    const termMatch = text.match(/termIndex\s*:\s*["']?([0-9]+)["']?/);
    if (yearMatch !== null && termMatch !== null) {
      const yearIndex = yearMatch[1];
      const termIndex = Number.parseInt(termMatch[1], 10);
      if (!Number.isNaN(termIndex) && termIndex >= 0) {
        const yearGroupRe = new RegExp('y' + yearIndex + '\\s*:\\s*\\[([^\\]]*)\\]');
        const yearGroup = text.match(yearGroupRe);
        if (yearGroup !== null) {
          const entryRe = new RegExp('\\{id:\\s*([0-9]+)\\s*,\\s*schoolYear:\\s*([^,}]+)\\s*,\\s*name:\\s*([^,}]+)\\s*\\}', 'g');
          const ids: string[] = [];
          let m = entryRe.exec(yearGroup[1]);
          while (m !== null) {
            ids.push(m[1]);
            m = entryRe.exec(yearGroup[1]);
          }
          if (termIndex < ids.length) {
            selected = ids[termIndex];
          }
        }
      }
    }
  }
  if (selected.length === 0) {
    selected = fallbackSelectedId.trim();
  }

  const options: SyllabusSemesterOption[] = [];
  const re = new RegExp('\\{id:\\s*([0-9]+)\\s*,\\s*schoolYear:\\s*([^,}]+)\\s*,\\s*name:\\s*([^,}]+)\\s*\\}', 'g');
  let match = re.exec(text);
  while (match !== null) {
    const id = match[1].trim();
    const schoolYear = match[2].replace(/"/g, '').replace(/'/g, '').trim();
    const name = match[3].replace(/"/g, '').replace(/'/g, '').trim();
    if (id.length > 0 && schoolYear.length > 0 && name.length > 0) {
      const opt = new SyllabusSemesterOption();
      opt.id = id;
      opt.label = `${schoolYear} 学年${name} 学期`;
      opt.selected = id === selected;
      options.push(opt);
    }
    match = re.exec(text);
  }
  return options;
}

export function parseSyllabusSearchPayload(raw: string): SyllabusSearchPayload | null {
  const text = unwrapJsResult(raw);
  if (text === null || text.trim().length === 0) {
    return null;
  }
  try {
    const obj = JSON.parse(text) as Record<string, Object>;
    const p = new SyllabusSearchPayload();
    p.status = SyllabusJson.num(obj, 'status');
    p.url = SyllabusJson.str(obj, 'url');
    p.auth = SyllabusJson.bool(obj, 'auth');
    p.error = SyllabusJson.str(obj, 'error');
    p.errorCode = SyllabusJson.str(obj, 'errorCode');
    p.textHead = SyllabusJson.str(obj, 'textHead');
    p.page.pageNo = SyllabusJson.num(obj, 'pageNo');
    p.page.pageSize = SyllabusJson.num(obj, 'pageSize');
    p.page.total = SyllabusJson.num(obj, 'total');
    p.page.hasMore = SyllabusJson.bool(obj, 'hasMore');
    const rows = obj['rows'];
    if (Array.isArray(rows)) {
      for (const item of rows as Object[]) {
        if (item !== null && typeof item === 'object') {
          p.page.rows.push(SyllabusCourseRow.fromJson(item as Record<string, Object>));
        }
      }
    }
    return p;
  } catch (e) {
    return null;
  }
}
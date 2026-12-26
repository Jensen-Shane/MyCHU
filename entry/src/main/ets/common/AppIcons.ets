/**
 * 应用与页面功能对应的华为系统 Symbol 图标。
 * 风格参考原版 FeatureIconTile：浅色圆角贴图 + 品牌色线性图标。
 */
export class AppIcons {
  static symbolFor(id: string): Resource {
    switch (id) {
      case 'feature.academic.exams':
        return $r('sys.symbol.doc_text');
      case 'feature.academic.grades':
        return $r('sys.symbol.star');
      case 'feature.academic.calendar':
        return $r('sys.symbol.calendar');
      case 'feature.classroom.usage':
        return $r('sys.symbol.square_grid_2x2');
      case 'feature.portal.notices':
        return $r('sys.symbol.bell');
      case 'feature.academic.web':
        return $r('sys.symbol.graduationcap');
      case 'feature.academic.syllabus':
        return $r('sys.symbol.magnifyingglass');
      case 'feature.quality.assurance':
        return $r('sys.symbol.checkmark_circle');
      case 'feature.sports':
        return $r('sys.symbol.figure_run');
      case 'feature.fitness.calculator':
        return $r('sys.symbol.heart');
      case 'feature.second.classroom':
        return $r('sys.symbol.puzzle');
      case 'feature.experiment.course.selection':
        return $r('sys.symbol.book');
      case 'feature.course.online':
        return $r('sys.symbol.folder');
      case 'feature.tronclass.mobile':
        return $r('sys.symbol.book_pages_fill_1');
      case 'feature.tronclass.rollcall':
        return $r('sys.symbol.checkmark_circle');
      case 'feature.classroom.recording':
        return $r('sys.symbol.play_circle');
      case 'feature.wozaichangda':
        return $r('sys.symbol.person');
      case 'feature.chaoxing':
        return $r('sys.symbol.book');
      case 'feature.zhihuishu':
        return $r('sys.symbol.book_pages_fill_1');
      case 'feature.dorm.electricity':
        return $r('sys.symbol.bolt');
      case 'feature.library.opac':
        return $r('sys.symbol.book');
      case 'feature.library.seat':
        return $r('sys.symbol.book');
      case 'feature.channel.resources':
        return $r('sys.symbol.folder');
      case 'feature.commuter.bus':
        return $r('sys.symbol.car');
      case 'feature.trusted.docs':
        return $r('sys.symbol.checkmark_circle');
      default:
        return $r('sys.symbol.square_grid_2x2');
    }
  }

  static tabSymbol(index: number, selected: boolean): Resource {
    switch (index) {
      case 0:
        return selected ? $r('sys.symbol.house_fill') : $r('sys.symbol.house');
      case 1:
        return $r('sys.symbol.calendar');
      case 2:
        return $r('sys.symbol.square_grid_2x2');
      case 3:
        return $r('sys.symbol.map');
      default:
        return selected ? $r('sys.symbol.person_fill') : $r('sys.symbol.person');
    }
  }

  static tabSymbolById(id: string, selected: boolean): Resource {
    switch (id) {
      case 'home':
        return selected ? $r('sys.symbol.house_fill') : $r('sys.symbol.house');
      case 'schedule':
        return $r('sys.symbol.calendar');
      case 'apps':
        return $r('sys.symbol.square_grid_2x2');
      case 'map':
        return $r('sys.symbol.map');
      default:
        return selected ? $r('sys.symbol.person_fill') : $r('sys.symbol.person');
    }
  }
}
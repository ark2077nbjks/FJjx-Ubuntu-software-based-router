// prism_ui 内置组件文案（返回/取消/复制/显示密码…）的中文本地化实现。
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/l10n.dart';

class GrUiLocalizations implements UiLocalizations {
  const GrUiLocalizations(this.locale);

  final Locale locale;

  bool get _zh => locale.languageCode == 'zh';

  String _t(String zh, String en) => _zh ? zh : en;

  static const LocalizationsDelegate<UiLocalizations> delegate =
      _GrUiLocalizationsDelegate();

  @override
  String get back => _t('返回', 'Back');

  @override
  String get cancel => _t('取消', 'Cancel');

  @override
  String get clearSearch => _t('清除搜索', 'Clear search');

  @override
  String get close => _t('关闭', 'Close');

  @override
  String get copy => _t('复制', 'Copy');

  @override
  String get cut => _t('剪切', 'Cut');

  @override
  String get dialog => _t('对话框', 'Dialog');

  @override
  String get hidePassword => _t('隐藏密码', 'Hide password');

  @override
  String get more => _t('更多', 'More');

  @override
  String get noSearchResults => _t('没有匹配的结果', 'No results');

  @override
  String get paste => _t('粘贴', 'Paste');

  @override
  String get reset => _t('重置', 'Reset');

  @override
  String get search => _t('搜索', 'Search');

  @override
  String get select => _t('选中', 'Select');

  @override
  String get selectAll => _t('全选', 'Select all');

  @override
  String get showLess => _t('收起', 'Show less');

  @override
  String get showMore => _t('展开', 'Show more');

  @override
  String get showPassword => _t('显示密码', 'Show password');

  @override
  String get sort => _t('排序', 'Sort');

  @override
  String get submit => _t('提交', 'Submit');
}

class _GrUiLocalizationsDelegate
    extends LocalizationsDelegate<UiLocalizations> {
  const _GrUiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'zh' || locale.languageCode == 'en';

  @override
  Future<UiLocalizations> load(Locale locale) =>
      SynchronousFuture<UiLocalizations>(GrUiLocalizations(locale));

  @override
  bool shouldReload(_GrUiLocalizationsDelegate old) => false;
}

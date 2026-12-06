import 'package:web/web.dart' as web;

/// Удаляет одноразовый параметр `?r=...` из адресной строки браузера без перезагрузки,
/// чтобы нажатие F5 / обновление вкладки не открывало заново экран регистрации.
void clearQrInviteFromBrowserUrl() {
  try {
    final href = web.window.location.href;
    final uri = Uri.tryParse(href);
    if (uri == null) return;

    var changed = false;
    final newQuery = Map<String, String>.from(uri.queryParameters);
    if (newQuery.remove('r') != null) {
      changed = true;
    }

    var newFragment = uri.fragment;
    if (newFragment.contains('?')) {
      final qIdx = newFragment.indexOf('?');
      final fragPath = newFragment.substring(0, qIdx);
      final fragQueryPart = newFragment.substring(qIdx + 1);
      final fragParams = Map<String, String>.from(
        Uri.splitQueryString(fragQueryPart),
      );
      if (fragParams.remove('r') != null) {
        changed = true;
        newFragment = fragParams.isEmpty
            ? fragPath
            : '$fragPath?${Uri(queryParameters: fragParams).query}';
      }
    }

    if (!changed) return;

    final cleaned = uri.replace(
      queryParameters: newQuery.isEmpty ? null : newQuery,
      fragment: newFragment.isEmpty ? null : newFragment,
    );
    var cleanRel = cleaned.path.isEmpty ? '/' : cleaned.path;
    if (cleaned.hasQuery && cleaned.query.isNotEmpty) {
      cleanRel = '$cleanRel?${cleaned.query}';
    }
    if (cleaned.hasFragment && cleaned.fragment.isNotEmpty) {
      cleanRel = '$cleanRel#${cleaned.fragment}';
    }
    web.window.history.replaceState(null, '', cleanRel);
  } catch (_) {}
}

import 'errors.dart';
import 'models.dart';

final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

// サーバーの stripControlChars と同じ。long_text は改行・タブ（\t \n \r）を残す。
final _controlAll = RegExp(r'[\x00-\x1f\x7f]');
final _controlKeepWhitespace = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]');

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

const _defaultShortMax = 200;
const _defaultLongMax = 5000;
const _emailMax = 254;

/// 項目定義に基づくクライアント側の入力検証。サーバーと同じ規則・語彙で返す。
/// 最終的な判定はサーバー。ここは往復を省くための事前チェック。
/// 定義に無いキーはサーバーと同じく無視する。
///
/// 値の型: short_text / long_text / email / select / radio = String、
/// number / rating = num、checkbox = `List<String>`（`Set` 等は type エラー）。
/// image / file は添付のアップロードに未対応で、値はアップロード ID（小文字 UUID）の `List<String>`。
/// 形式・重複・個数だけを見る（ファイルの中身・サイズ・種別の判定はサーバー）。
Map<String, FieldErrorCode> validateFields(
  FeedpulseForm form,
  Map<String, Object?> fields,
) {
  final errors = <String, FieldErrorCode>{};
  for (final b in form.blocks) {
    final v = fields[b.id];
    if (_isEmpty(v)) {
      if (b.required) errors[b.id] = FieldErrorCode.required;
      continue;
    }
    final e = _check(b, v!);
    if (e == _emptyAfterSanitize) {
      if (b.required) errors[b.id] = FieldErrorCode.required;
    } else if (e != null) {
      errors[b.id] = e;
    }
  }
  return errors;
}

bool _isEmpty(Object? v) => switch (v) {
  null => true,
  String s => s.isEmpty,
  List<Object?> l => l.isEmpty,
  _ => false,
};

bool _finite(Object v) => v is num && v.isFinite;

// 制御文字除去・trim 後に空になったテキスト（サーバーは required 扱い、任意なら捨てる）。
const _emptyAfterSanitize = FieldErrorCode.required;

FieldErrorCode? _check(FeedpulseBlock b, Object v) {
  switch (b.type) {
    case 'short_text':
    case 'long_text':
      if (v is! String) return FieldErrorCode.type;
      final isLong = b.type == 'long_text';
      final text = v
          .replaceAll(isLong ? _controlKeepWhitespace : _controlAll, '')
          .trim();
      final max = b.maxLength ?? (isLong ? _defaultLongMax : _defaultShortMax);
      if (text.length > max) return FieldErrorCode.tooLong;
      return text.isEmpty ? _emptyAfterSanitize : null;
    case 'email':
      if (v is! String) return FieldErrorCode.type;
      final text = v.replaceAll(_controlAll, '').trim();
      return text.length <= _emailMax && _email.hasMatch(text)
          ? null
          : FieldErrorCode.invalidEmail;
    case 'number':
      if (!_finite(v)) return FieldErrorCode.type;
      final n = v as num;
      if (b.min != null && n < b.min!) return FieldErrorCode.outOfRange;
      if (b.max != null && n > b.max!) return FieldErrorCode.outOfRange;
      return null;
    case 'rating':
      if (!_finite(v) || (v as num).truncateToDouble() != v) {
        return FieldErrorCode.type;
      }
      final n = v;
      if (n < 1 ||
          (b.min != null && n < b.min!) ||
          (b.max != null && n > b.max!)) {
        return FieldErrorCode.outOfRange;
      }
      return null;
    case 'select':
    case 'radio':
      if (v is! String) return FieldErrorCode.type;
      return b.options.any((o) => o.value == v)
          ? null
          : FieldErrorCode.invalidOption;
    case 'checkbox':
      if (v is! List || v.any((x) => x is! String)) {
        return FieldErrorCode.type;
      }
      for (final x in v) {
        if (!b.options.any((o) => o.value == x)) {
          return FieldErrorCode.invalidOption;
        }
      }
      return null;
    case 'image':
    case 'file':
      if (v is! List) return FieldErrorCode.type;
      if (v.any((x) => x is! String || !_uuid.hasMatch(x)) ||
          v.toSet().length != v.length) {
        return FieldErrorCode.invalidUpload;
      }
      final maxFiles = b.maxFiles;
      return maxFiles != null && v.length > maxFiles
          ? FieldErrorCode.tooManyFiles
          : null;
    default:
      return null;
  }
}

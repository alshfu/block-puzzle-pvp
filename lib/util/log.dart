/// log.dart — единая точка логирования «проглоченных» ошибок.
///
/// Раньше контроллеры хранилища/синка делали `catch (_) {}` и молча сбрасывали
/// данные при повреждении — потерю прогресса нельзя было заметить. Теперь они
/// зовут [logSwallowed]: поведение приложения не меняется (ошибка по-прежнему
/// обрабатывается fallback-ом), но причина видна в консоли/логах отладки.
///
/// Ключевая функция: [logSwallowed] — печатает `[where] error` через
/// `debugPrint` (в release-сборке Flutter Web/нативно это дешёвый no-op-вывод
/// в консоль, без падений).
library;

import 'package:flutter/foundation.dart';

/// Логирует обработанную (но не молчаливую) ошибку.
///
/// [where] — короткий идентификатор места (`'settings.load'`), [error] и
/// [stack] — пойманные исключение и трейс.
void logSwallowed(String where, Object error, [StackTrace? stack]) {
  debugPrint('[warn] $where: $error');
  if (kDebugMode && stack != null) debugPrint(stack.toString());
}

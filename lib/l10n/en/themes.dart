/// themes.dart — английский словарь: темы оформления и конструктор тем.
///
/// За что отвечает файл:
///   Часть [enTranslations] с названиями и подписями встроенных тем
///   (`design_tokens.dart`), строками переключателей темы
///   (`theme_switch.dart`, `floating_theme.dart`) и экрана
///   `theme_builder_screen.dart`.
///
/// Названия тем в коде остаются русскими `const`-данными и переводятся в
/// момент показа: `tr(theme.label)`.
library;

/// Строки тем оформления и конструктора тем.
const Map<String, String> enThemes = {
  // --- Встроенные темы (design_tokens.dart) ---
  'Нейтральная': 'Neutral',
  'тёмная база · янтарь / циан': 'dark base · amber / cyan',
  'Ты': 'You',
  'Бот': 'Bot',
  'Магия & Карамель': 'Magic & Candy',
  'для самых волшебных · пастель, блёстки':
      'for the most magical · pastels and sparkles',
  'Пони-бот': 'Pony Bot',
  'Ночной Страж': 'Night Watch',
  'для отважных · неон-нуар, готика': 'for the brave · neon noir, gothic',
  'Тень': 'Shadow',

  // --- Короткие названия тем (статистика) ---
  'Карамель': 'Candy',
  'Ночь': 'Night',

  // --- Переключатели темы ---
  'Сменить тему': 'Change theme',
  'Сменить тему, сейчас: {theme}': 'Change theme, current: {theme}',
  'Тема: {theme}': 'Theme: {theme}',

  // --- Конструктор тем ---
  'Конструктор тем': 'Theme Builder',
  'Моя тема': 'My Theme',
  'Название темы': 'Theme name',
  'ОСНОВА (ШРИФТ И ФОРМА)': 'BASE (FONT & SHAPE)',
  'ЦВЕТА': 'COLORS',
  'Фон': 'Background',
  'Градиент': 'Gradient',
  'Панель': 'Panel',
  'Текст': 'Text',
  'Игрок 1': 'Player 1',
  'Игрок 2': 'Player 2',
  'Акцент': 'Accent',
  'Цвет: {label}': 'Color: {label}',
  'Цвет #{hex}': 'Color #{hex}',
  'превью темы': 'theme preview',
  'Кнопка': 'Button',
  'Сохранить и надеть': 'Save & Apply',
  'Удалить тему': 'Delete theme',
};

/// shop.dart — английский словарь: магазин.
///
/// За что отвечает файл:
///   Часть [enTranslations] с названиями, описаниями и подсказками power-ups
///   (`lib/shop/powerups.dart`), скинов (`lib/shop/skins.dart`), подписями
///   пакетов кристаллов и экрана `/shop`. Каталоги остаются `const` на
///   русском — переводятся в момент показа через `tr(def.name)`.
library;

/// Строки магазина: каталоги power-ups и скинов + экран `/shop`.
const Map<String, String> enShop = {
  // ── Экран ──
  'Магазин': 'Shop',
  'Монеты': 'Coins',
  'Кристаллы': 'Crystals',
  '1 кристалл за каждые 150 очков в партии':
      '1 crystal for every 150 points scored in a game',
  'Бонусы': 'Power-ups',
  'Скины': 'Skins',
  'надет': 'equipped',
  'в использовании': 'in use',
  'Применить': 'Equip',
  'Выбери пакет кристаллов': 'Choose a crystal pack',
  'Оплата пока не подключена — пакеты появятся со сторами':
      "Purchases aren't available yet — packs will arrive with the store "
      'release',
  'Оплата пока не подключена': "Purchases aren't available yet",
  'выгодно': 'best value',
  'кристалл': 'crystal',
  'кристалла': 'crystals',
  'кристаллов': 'crystals',
  '{base} + {bonus} бонус': '{base} + {bonus} bonus',
  'базовый пакет': 'base pack',

  // ── Power-ups ──
  'Подсказка': 'Hint',
  'Подсветит лучший ход на 3 секунды': 'Highlights the best move for 3 seconds',
  'нажми и посмотри подсветку': 'press it and watch the highlight',
  'Обмен руки': 'Hand Swap',
  'Заменит все фигуры в руке на новые':
      'Replaces every piece in your hand with new ones',
  'одно нажатие — новая рука': 'one press — a fresh hand',
  'Палочка-молния (строка)': 'Lightning Rod (row)',
  'Очищает выбранную строку. Очки идут тебе.':
      'Clears the selected row. You get the points.',
  'выбери клетку — строка чистится': 'select a cell — its row is cleared',
  'Палочка-молния (столбец)': 'Lightning Rod (column)',
  'Очищает выбранный столбец. Очки идут тебе.':
      'Clears the selected column. You get the points.',
  'выбери клетку — столбец чистится': 'select a cell — its column is cleared',
  'Бомба 3×3': '3×3 Bomb',
  'Очищает квадрат 3×3 вокруг выбранной клетки':
      'Clears a 3×3 square around the selected cell',
  'выбери центр взрыва — бах': 'select the blast center — boom',
  'Умный ход': 'Smart Move',
  'ИИ сам поставит фигуру в лучшее место':
      'The AI places a piece in the best spot for you',
  'одно нажатие — ход за тебя': 'one press — the move is made for you',

  // ── Скины ──
  'Базовый': 'Classic',
  'Глянцевый градиент в фирменных цветах темы':
      "Glossy gradient in the theme's signature colors",
  'Самоцветы': 'Gems',
  'Гранёные камни с бликом': 'Faceted stones with a glint',
  'Карамель': 'Candy',
  'Глянцевые конфеты-леденцы': 'Glossy hard candies',
  'Пиксели': 'Pixels',
  'Угловатые ретро-блоки с пиксельной обводкой':
      'Chunky retro blocks with a pixel outline',
  'Пули': 'Bullets',
  'Холодный металл, лёгкая текстура': 'Cold metal with a subtle texture',
  'Неон': 'Neon',
  'Подсвеченные неоновые блоки с послесвечением':
      'Glowing neon blocks with an afterglow',
};

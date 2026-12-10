/// shop_screen.dart — магазин: power-ups и скины (View).
///
/// За что отвечает файл:
///   `/shop`. Две вкладки: power-ups (за 💎 кристаллы) и скины клеток (за 🪙
///   монеты). Показывает кошелёк, цены, владение; покупка/надевание — команды в
///   [InventoryController]/[SkinsController]. Чистый View по MVVM.
///
/// Соответствие TS: `screens/ShopScreen.tsx`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/tr.dart';
import '../../platform/build_flags.dart';
import '../../profile/profile_controller.dart';
import '../../shop/crystal_packs.dart';
import '../../shop/inventory_controller.dart';
import '../../shop/powerups.dart';
import '../../shop/purchase_service.dart';
import '../../shop/skins.dart';
import '../../shop/skins_controller.dart';
import '../design_tokens.dart';
import '../icons/game_icons.dart';
import '../responsive.dart';
import '../widgets/card_grid.dart';
import '../widgets/game_glyph.dart';
import '../widgets/screen_scaffold.dart';

/// Экран магазина.
class ShopScreen extends ConsumerStatefulWidget {
  /// Создаёт экран магазина.
  const ShopScreen({super.key});

  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends ConsumerState<ShopScreen> {
  /// Активная вкладка: 0 — power-ups, 1 — скины, 2 — кристаллы.
  int _tab = 0;

  /// Число колонок карточек товара: 1 на телефоне, больше на широком окне.
  int get _columns => contentGridColumns(
    // Экран собирается на макетном холсте (см. ScreenScaffold).
    desktopCanvasSize(MediaQuery.sizeOf(context)).width,
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<BlockDuelTheme>()!;
    final profile = ref.watch(profileControllerProvider);

    return ScreenScaffold(
      title: tr('Магазин'),
      theme: t,
      onBack: () => context.go('/'),
      children: [
        // Кошелёк.
        Row(
          children: [
            _Wallet(
              theme: t,
              icon: Icons.monetization_on_outlined,
              value: '${profile.coins}',
              tooltip: tr('Монеты'),
            ),
            const SizedBox(width: 8),
            _Wallet(
              theme: t,
              icon: Icons.diamond_outlined,
              value: '${profile.crystals}',
              tooltip: tr('Кристаллы'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          tr('1 кристалл за каждые 150 очков в партии'),
          style: TextStyle(color: t.muted, fontSize: 11),
        ),
        const SizedBox(height: 14),
        // Табы.
        Row(
          children: [
            _Tab(
              theme: t,
              icon: Icons.bolt,
              label: tr('Бонусы'),
              active: _tab == 0,
              onTap: () => setState(() => _tab = 0),
            ),
            const SizedBox(width: 8),
            _Tab(
              theme: t,
              icon: Icons.palette_outlined,
              label: tr('Скины'),
              active: _tab == 1,
              onTap: () => setState(() => _tab = 1),
            ),
            // Пакеты за деньги: в Steam оплата идёт только через Steam.
            if (showsRealMoneyPacks) ...[
              const SizedBox(width: 8),
              _Tab(
                theme: t,
                icon: Icons.diamond_outlined,
                label: tr('Кристаллы'),
                active: _tab == 2,
                onTap: () => setState(() => _tab = 2),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        ...switch (_tab) {
          0 => _powerupsList(t),
          1 => _skinsList(t),
          _ => _crystalsList(t),
        },
      ],
    );
  }

  List<Widget> _powerupsList(BlockDuelTheme t) {
    final inv = ref.watch(inventoryControllerProvider);
    final profile = ref.watch(profileControllerProvider);
    return cardRows(columns: _columns, [
      for (final p in powerupDefs)
        _ShopCard(
          theme: t,
          leading: Icon(powerUpIcon(p.id), size: 28, color: t.ink),
          ownedLabel: (inv[p.id] ?? 0) > 0 ? '×${inv[p.id]}' : null,
          title: tr(p.name),
          description: '${tr(p.description)}\n${tr(p.hint)}',
          action: _BuyButton(
            theme: t,
            label: '${p.price}',
            icon: Icons.diamond_outlined,
            enabled: profile.crystals >= p.price,
            onTap: () =>
                ref.read(inventoryControllerProvider.notifier).buy(p.id),
          ),
        ),
    ]);
  }

  List<Widget> _skinsList(BlockDuelTheme t) {
    final skins = ref.watch(skinsControllerProvider);
    final profile = ref.watch(profileControllerProvider);
    final notifier = ref.read(skinsControllerProvider.notifier);
    return cardRows(columns: _columns, [
      for (final s in skinDefs)
        _ShopCard(
          theme: t,
          leading: GameGlyph(s.icon, size: 28, color: t.ink),
          ownedLabel: s.id == skins.equipped ? tr('надет') : null,
          title: tr(s.name),
          description: tr(s.description),
          action: _skinAction(t, s, skins, profile.coins, notifier),
        ),
    ]);
  }

  /// Вкладка «Кристаллы» (§ 10.1): пакеты IAP. Реальная оплата (стор + серверная
  /// валидация чека) — 🔒; пока честно сообщаем, что оплата не подключена.
  List<Widget> _crystalsList(BlockDuelTheme t) {
    final purchases = ref.read(purchaseServiceProvider);
    return [
      Text(
        purchases.available
            ? tr('Выбери пакет кристаллов')
            : tr('Оплата пока не подключена — пакеты появятся со сторами'),
        style: TextStyle(color: t.muted, fontSize: 12),
      ),
      const SizedBox(height: 8),
      ...cardRows(columns: _columns, [
        for (final pack in crystalPacks)
          _ShopCard(
            theme: t,
            leading: Icon(Icons.diamond_outlined, size: 28, color: t.p1),
            ownedLabel: pack.bestValue ? tr('выгодно') : null,
            title:
                '${pack.total} ${_crystalsWord(pack.total)}'
                '${pack.bonusCrystals > 0 ? '  +${pack.bonusPercent}%' : ''}',
            description: pack.bonusCrystals > 0
                ? tr('{base} + {bonus} бонус', {
                    'base': pack.baseCrystals,
                    'bonus': pack.bonusCrystals,
                  })
                : tr('базовый пакет'),
            action: _BuyButton(
              theme: t,
              label: pack.priceLabel,
              enabled: purchases.available,
              onTap: () => _buyCrystals(pack.id),
            ),
          ),
      ]),
    ];
  }

  /// Запускает покупку пакета [packId]; начисляет кристаллы при успехе.
  Future<void> _buyCrystals(String packId) async {
    final res = await ref.read(purchaseServiceProvider).buy(packId);
    if (!mounted) return;
    if (res.status == PurchaseStatus.success) {
      ref.read(profileControllerProvider.notifier).addCrystals(res.crystals);
    } else if (res.status == PurchaseStatus.unavailable) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('Оплата пока не подключена'))));
    }
  }

  Widget _skinAction(
    BlockDuelTheme t,
    SkinDef s,
    PlayerSkins skins,
    int coins,
    SkinsController notifier,
  ) {
    if (s.id == skins.equipped) {
      return Text(
        tr('в использовании'),
        style: TextStyle(color: t.good, fontSize: 12),
      );
    }
    if (skins.unlocked.contains(s.id)) {
      return _BuyButton(
        theme: t,
        label: tr('Применить'),
        enabled: true,
        onTap: () => notifier.equip(s.id),
      );
    }
    return _BuyButton(
      theme: t,
      label: '${s.price}',
      icon: Icons.monetization_on_outlined,
      enabled: coins >= s.price,
      onTap: () => notifier.buy(s.id),
    );
  }
}

/// Слово «кристалл» в форме числа [n] (на активном языке).
String _crystalsWord(int n) =>
    plural(n, one: 'кристалл', few: 'кристалла', many: 'кристаллов');

/// Чип кошелька: иконка валюты + значение.
class _Wallet extends StatelessWidget {
  final BlockDuelTheme theme;
  final IconData icon;
  final String value;
  final String tooltip;
  const _Wallet({
    required this.theme,
    required this.icon,
    required this.value,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      label: '$tooltip: $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: theme.panel,
          borderRadius: BorderRadius.circular(theme.btnRadius),
          border: Border.all(color: theme.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: theme.p0),
            const SizedBox(width: 6),
            Text(
              value,
              style: TextStyle(
                color: theme.ink,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                fontFamily: theme.fontMono,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Таб магазина.
class _Tab extends StatelessWidget {
  final BlockDuelTheme theme;
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _Tab({
    required this.theme,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = active
        ? (theme.kind == Brightness.dark ? theme.bg : Colors.white)
        : theme.ink;
    final radius = BorderRadius.circular(theme.btnRadius);
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: Material(
          color: active ? theme.p0 : theme.panel,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: radius,
                border: active ? null : Border.all(color: theme.line),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Карточка товара магазина.
class _ShopCard extends StatelessWidget {
  final BlockDuelTheme theme;
  final Widget leading;
  final String? ownedLabel;
  final String title;
  final String description;
  final Widget action;

  const _ShopCard({
    required this.theme,
    required this.leading,
    required this.ownedLabel,
    required this.title,
    required this.description,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        children: [
          Column(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.ink.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(theme.btnRadius),
                ),
                child: leading,
              ),
              if (ownedLabel != null) ...[
                const SizedBox(height: 4),
                Text(
                  ownedLabel!,
                  style: TextStyle(
                    color: theme.p0,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  description,
                  style: TextStyle(color: theme.muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          action,
        ],
      ),
    );
  }
}

/// Кнопка покупки/действия: подпись + необязательная иконка валюты.
class _BuyButton extends StatelessWidget {
  final BlockDuelTheme theme;
  final String label;
  final IconData? icon;
  final bool enabled;
  final VoidCallback onTap;

  const _BuyButton({
    required this.theme,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final fg = !enabled
        ? theme.muted
        : (theme.kind == Brightness.dark ? theme.bg : Colors.white);
    final radius = BorderRadius.circular(theme.btnRadius);
    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: enabled ? theme.p0 : theme.panel2,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          mouseCursor: enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.forbidden,
          onTap: enabled ? onTap : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36, minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: fg),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../data/cart.dart';
import '../data/providers.dart';
import 'account_screen.dart';
import 'cart_sheet.dart';
import 'home_screen.dart';
import 'menu_screen.dart';
import 'orders_screen.dart';

enum AppTab { home, menu, orders, account }

final tabProvider = NotifierProvider<_Tab, AppTab>(_Tab.new);

class _Tab extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.home;
  void go(AppTab tab) => state = tab;
}

/// Las cuatro pestañas de abajo y la barra del pedido.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final tab = ref.watch(tabProvider);
    final cart = ref.watch(cartProvider);
    final config = ref.watch(configProvider).value;
    final mode = effectiveMode(cart, config);
    final quote = cart.lines.isEmpty ? null : ref.watch(cartQuoteProvider(mode)).value;
    final shownTotal = quote != null ? quote.subtotal - quote.discountTotal : cart.estimate;
    final showBar = cart.count > 0 && (tab == AppTab.home || tab == AppTab.menu);
    // Sin el módulo de Clientes no hay pestaña Cuenta.
    final visible = [for (final x in AppTab.values) if (x != AppTab.account || (config?.has('customers') ?? true)) x];

    return Scaffold(
      body: Stack(children: [
        IndexedStack(index: tab.index, children: const [HomeScreen(), MenuScreen(), OrdersScreen(), AccountScreen()]),
        if (showBar)
          Positioned(
            left: 14,
            right: 14,
            bottom: 12,
            child: Material(
              color: t.primary,
              elevation: 8,
              shadowColor: Colors.black54,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => showCartSheet(context),
                child: SizedBox(
                  height: 60,
                  child: Row(children: [
                    const SizedBox(width: 8),
                    Container(
                      constraints: const BoxConstraints(minWidth: 42),
                      height: 42,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(14)),
                      child: Text('${cart.count}', style: TextStyle(color: t.onPrimary, fontWeight: FontWeight.w800, fontSize: 16)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(context.tr('Ver mi pedido', 'View my order'), style: TextStyle(color: t.onPrimary, fontWeight: FontWeight.w800, fontSize: 16.5))),
                    Text(formatMoney(shownTotal), style: TextStyle(color: t.onPrimary, fontWeight: FontWeight.w800, fontSize: 17)),
                    const SizedBox(width: 18),
                  ]),
                ),
              ),
            ),
          ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: visible.contains(tab) ? visible.indexOf(tab) : 0,
        onDestinationSelected: (i) => ref.read(tabProvider.notifier).go(visible[i]),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home_rounded), label: context.tr('Inicio', 'Home')),
          NavigationDestination(icon: const Icon(Icons.restaurant_menu_outlined), selectedIcon: const Icon(Icons.restaurant_menu_rounded), label: context.tr('Menú', 'Menu')),
          NavigationDestination(icon: const Icon(Icons.receipt_long_outlined), selectedIcon: const Icon(Icons.receipt_long_rounded), label: context.tr('Pedidos', 'Orders')),
          if (visible.contains(AppTab.account))
            NavigationDestination(icon: const Icon(Icons.person_outline_rounded), selectedIcon: const Icon(Icons.person_rounded), label: context.tr('Cuenta', 'Account')),
        ],
      ),
    );
  }
}

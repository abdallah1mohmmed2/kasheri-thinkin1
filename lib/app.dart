import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/database/branch_session_service.dart';
import 'core/database/sqlite_database.dart';
import 'features/purchasing/presentation/purchasing_workspace.dart';

class SupermarketErpApp extends StatelessWidget {
  const SupermarketErpApp({
    required this.database,
    this.branchSession,
    super.key,
  });

  final SqliteDatabase database;
  final BranchSessionContext? branchSession;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF176B5B);
    return MaterialApp(
      title: 'نظام إدارة السوبرماركت',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        scaffoldBackgroundColor: const Color(0xFFF5F7F6),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFE7ECE9)),
          ),
        ),
      ),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: DashboardShell(database: database, branchSession: branchSession),
      ),
    );
  }
}

class DashboardShell extends StatelessWidget {
  const DashboardShell({required this.database, this.branchSession, super.key});

  final SqliteDatabase database;
  final BranchSessionContext? branchSession;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('نظام إدارة السوبرماركت'),
        actions: const [
          Padding(
            padding: EdgeInsetsDirectional.only(end: 16),
            child: Icon(Icons.storefront_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 1000
                ? 4
                : constraints.maxWidth >= 640
                    ? 3
                    : 2;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'لوحة التحكم',
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'نسخة التأسيس — يعمل التطبيق محلياً على هذا الجهاز.',
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: Colors.black54),
                      ),
                      const SizedBox(height: 20),
                      GridView.count(
                        crossAxisCount: columns,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        childAspectRatio: 1.65,
                        children: [
                          const _ModuleTile(
                            icon: Icons.point_of_sale,
                            title: 'نقطة البيع',
                            subtitle: 'المبيعات والفواتير',
                          ),
                          const _ModuleTile(
                            icon: Icons.inventory_2_outlined,
                            title: 'المخزون',
                            subtitle: 'الأصناف وحركة المخزون',
                          ),
                          _ModuleTile(
                            icon: Icons.shopping_cart_outlined,
                            title: 'المشتريات',
                            subtitle: 'الموردون وفواتير الشراء',
                            onTap: () async {
                              final session = branchSession;
                              if (session == null) {
                                if (!context.mounted) return;
                                await showDialog<void>(
                                  context: context,
                                  builder: (dialogContext) => AlertDialog(
                                    title: const Text('جلسة الفرع مطلوبة'),
                                    content: const Text(
                                      'واجهة المشتريات جاهزة، لكن يجب ربط المستخدم بجلسة فرع فعالة قبل عرض بيانات الموردين أو إنشاء المسودات. لم يتم اختيار فرع تلقائياً.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext),
                                        child: const Text('حسناً'),
                                      ),
                                    ],
                                  ),
                                );
                                return;
                              }
                              final db = await database.database;
                              if (!context.mounted) return;
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => PurchasingWorkspace(
                                    database: db,
                                    session: session,
                                  ),
                                ),
                              );
                            },
                          ),
                          const _ModuleTile(
                            icon: Icons.account_balance_wallet_outlined,
                            title: 'المالية',
                            subtitle: 'الخزينة والأرصدة',
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _DatabaseStatus(
                        text: database.isOpen
                            ? 'قاعدة SQLite v9 سليمة — تشغيل محلي'
                            : 'قاعدة البيانات المحلية مغلقة',
                        healthy: database.isOpen,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DatabaseStatus extends StatelessWidget {
  const _DatabaseStatus({required this.text, required this.healthy});

  final String text;
  final bool healthy;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              healthy ? Icons.verified_outlined : Icons.storage_outlined,
              color: healthy ? Colors.green : Colors.orange,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 28,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 10),
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart';

import 'core/database/database_health_service.dart';
import 'core/database/sqlite_database.dart';

class SupermarketErpApp extends StatelessWidget {
  const SupermarketErpApp({required this.database, super.key});

  final SqliteDatabase database;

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
        child: DashboardShell(database: database),
      ),
    );
  }
}

class DashboardShell extends StatelessWidget {
  const DashboardShell({required this.database, super.key});

  final SqliteDatabase database;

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
                        children: const [
                          _ModuleTile(
                            icon: Icons.point_of_sale,
                            title: 'نقطة البيع',
                            subtitle: 'المبيعات والفواتير',
                          ),
                          _ModuleTile(
                            icon: Icons.inventory_2_outlined,
                            title: 'المخزون',
                            subtitle: 'الأصناف وحركة المخزون',
                          ),
                          _ModuleTile(
                            icon: Icons.shopping_cart_outlined,
                            title: 'المشتريات',
                            subtitle: 'الموردون وفواتير الشراء',
                          ),
                          _ModuleTile(
                            icon: Icons.account_balance_wallet_outlined,
                            title: 'المالية',
                            subtitle: 'الخزينة والأرصدة',
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FutureBuilder<Database>(
                        future: database.database,
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return const _DatabaseStatus(
                              text: 'قاعدة البيانات المحلية غير متاحة',
                              healthy: false,
                            );
                          }
                          if (!snapshot.hasData) {
                            return const _DatabaseStatus(
                              text: 'جارٍ التحقق من قاعدة البيانات المحلية…',
                              healthy: false,
                            );
                          }
                          return FutureBuilder<DatabaseHealthReport>(
                            future:
                                DatabaseHealthService().inspect(snapshot.data!),
                            builder: (context, health) {
                              final report = health.data;
                              return _DatabaseStatus(
                                text: report == null
                                    ? 'جارٍ فحص سلامة قاعدة البيانات…'
                                    : report.isHealthy
                                        ? 'قاعدة SQLite v9 سليمة — تشغيل محلي'
                                        : 'قاعدة البيانات تحتاج إلى فحص',
                                healthy: report?.isHealthy ?? false,
                              );
                            },
                          );
                        },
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
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Card(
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
    );
  }
}

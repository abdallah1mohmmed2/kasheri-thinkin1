import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/accounting/finance_posting_service.dart';
import '../../core/accounting/journal_models.dart';
import '../../core/accounting/money.dart';
import '../../core/database/branch_session_service.dart';

/// Injectable finance workspace. The application shell must supply the already
/// opened local database and a validated active branch session.
class FinanceWorkspaceScreen extends StatefulWidget {
  const FinanceWorkspaceScreen({
    super.key,
    required this.database,
    required this.session,
    required this.postingService,
  });

  final Database database;
  final BranchSessionContext session;
  final FinancePostingService postingService;

  @override
  State<FinanceWorkspaceScreen> createState() => _FinanceWorkspaceScreenState();
}

class _FinanceWorkspaceScreenState extends State<FinanceWorkspaceScreen> {
  static const _uuid = Uuid();
  late Future<_FinanceData> _data;
  final _description = TextEditingController();
  final _amount = TextEditingController();
  String? _debitAccount;
  String? _creditAccount;
  String? _currency;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<_FinanceData> _load() async {
    await BranchSessionService(widget.database).validate(widget.session);
    final branch = widget.session.branchId;
    final accounts = await widget.database.query(
      'chart_of_accounts',
      columns: ['id', 'code', 'name_ar'],
      where: 'is_postable = 1 AND deleted_at IS NULL',
      orderBy: 'code',
    );
    final currencies = await widget.database.query(
      'currencies',
      columns: ['code', 'name_ar'],
      where: 'is_active = 1',
      orderBy: 'code',
    );
    final journals = await widget.database.query(
      'journal_entries',
      columns: ['id', 'entry_no', 'entry_date', 'description'],
      where: 'branch_id = ? AND is_posted = 1',
      whereArgs: [branch],
      orderBy: 'entry_date DESC, entry_no DESC',
      limit: 30,
    );
    final cashAccountWhere = [
      'is_active = 1',
      'deleted_at IS NULL',
      '(branch_id IS NULL OR branch_id = ?)',
    ].join(' AND ');
    final cash = await widget.database.query(
      'cash_accounts',
      columns: ['id', 'name_ar', 'currency_code'],
      where: cashAccountWhere,
      whereArgs: [branch],
      orderBy: 'name_ar',
    );
    return _FinanceData(accounts, currencies, journals, cash);
  }

  Future<void> _postJournal(_FinanceData data) async {
    if (_saving) return;
    final amountText = _amount.text.trim();
    final description = _description.text.trim();
    if (_debitAccount == null ||
        _creditAccount == null ||
        _debitAccount == _creditAccount ||
        _currency == null ||
        description.isEmpty ||
        amountText.isEmpty) {
      _message('أكمل البيانات واختر حسابين مختلفين.');
      return;
    }
    late Money amount;
    try {
      amount = Money.parse(amountText);
      if (amount.scaled <= 0) throw const FormatException();
    } on FormatException {
      _message('أدخل مبلغاً صحيحاً أكبر من صفر وبحد أقصى أربع خانات عشرية.');
      return;
    }
    setState(() => _saving = true);
    try {
      final id = await widget.postingService.postJournal(
        session: widget.session,
        currencyCode: _currency!,
        requestId: _uuid.v4(),
        draft: JournalDraft(
          entryDate: DateTime.now().toUtc(),
          description: description,
          branchId: widget.session.branchId,
          lines: [
            JournalLineDraft(
              accountId: _debitAccount!,
              side: JournalSide.debit,
              amount: amount,
            ),
            JournalLineDraft(
              accountId: _creditAccount!,
              side: JournalSide.credit,
              amount: amount,
            ),
          ],
        ),
      );
      if (!mounted) return;
      _description.clear();
      _amount.clear();
      setState(() => _data = _load());
      _message('تم ترحيل القيد بنجاح: $id');
    } catch (error) {
      _message('تعذر ترحيل القيد: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المالية والخزينة')),
      body: FutureBuilder<_FinanceData>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('تعذر تحميل بيانات المالية: ${snapshot.error}'),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          if (data.accounts.length < 2 || data.currencies.isEmpty) {
            return const Center(
              child: Text('يلزم إعداد حسابين قابلين للترحيل وعملة نشطة أولاً.'),
            );
          }
          _debitAccount ??= data.accounts.first['id'] as String;
          _creditAccount ??= (data.accounts.firstWhere(
            (row) => row['id'] != _debitAccount,
            orElse: () => data.accounts.last,
          )['id'] as String);
          _currency ??= data.currencies.first['code'] as String;
          return LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _summary(
                        'الحسابات القابلة للترحيل',
                        '${data.accounts.length}',
                      ),
                      _summary('حسابات الخزينة', '${data.cashAccounts.length}'),
                      _summary(
                        'القيود المرحلة حديثاً',
                        '${data.journals.length}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'إنشاء قيد يومية',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _description,
                            decoration: const InputDecoration(
                              labelText: 'بيان القيد',
                            ),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            value: _currency,
                            decoration: const InputDecoration(
                              labelText: 'العملة',
                            ),
                            items: data.currencies
                                .map(
                                  (row) => DropdownMenuItem(
                                    value: row['code'] as String,
                                    child: Text(
                                      '${row['code']} — ${row['name_ar']}',
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) =>
                                setState(() => _currency = value),
                          ),
                          const SizedBox(height: 8),
                          if (wide)
                            Row(
                              children: [
                                Expanded(
                                  child: _accountPicker(
                                    'الحساب الأول',
                                    data.accounts,
                                    _debitAccount,
                                    (v) => setState(() => _debitAccount = v),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _accountPicker(
                                    'الحساب المقابل',
                                    data.accounts,
                                    _creditAccount,
                                    (v) => setState(() => _creditAccount = v),
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            _accountPicker(
                              'الحساب الأول',
                              data.accounts,
                              _debitAccount,
                              (v) => setState(() => _debitAccount = v),
                            ),
                            _accountPicker(
                              'الحساب المقابل',
                              data.accounts,
                              _creditAccount,
                              (v) => setState(() => _creditAccount = v),
                            ),
                          ],
                          const SizedBox(height: 8),
                          TextField(
                            controller: _amount,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: false,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'المبلغ',
                              hintText: '0.0000',
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed:
                                _saving ? null : () => _postJournal(data),
                            icon: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.check_circle_outline),
                            label: Text(
                              _saving ? 'جارٍ الحفظ...' : 'ترحيل القيد',
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'يتم التحقق من توازن القيد والجلسة والفرع، ثم حفظه مع سجل التدقيق داخل معاملة SQLite واحدة.',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'آخر القيود المرحلة',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  if (data.journals.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('لا توجد قيود مرحلة لهذا الفرع بعد.'),
                      ),
                    )
                  else
                    ...data.journals.map(
                      (row) => Card(
                        child: ListTile(
                          leading: const Icon(Icons.receipt_long_outlined),
                          title: Text(
                            (row['description'] as String?)?.isNotEmpty == true
                                ? row['description'] as String
                                : 'قيد رقم ${row['entry_no']}',
                          ),
                          subtitle: Text(row['entry_date'] as String? ?? ''),
                          trailing: const Icon(Icons.verified_outlined),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _accountPicker(
    String label,
    List<Map<String, Object?>> accounts,
    String? value,
    ValueChanged<String?> onChanged,
  ) =>
      DropdownButtonFormField<String>(
        value: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: accounts
            .map(
              (row) => DropdownMenuItem(
                value: row['id'] as String,
                child: Text(
                  '${row['code']} — ${row['name_ar']}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(),
        onChanged: onChanged,
      );

  Widget _summary(String label, String value) => SizedBox(
        width: 210,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 6),
                Text(value, style: Theme.of(context).textTheme.headlineSmall),
              ],
            ),
          ),
        ),
      );
}

class _FinanceData {
  const _FinanceData(
    this.accounts,
    this.currencies,
    this.journals,
    this.cashAccounts,
  );
  final List<Map<String, Object?>> accounts;
  final List<Map<String, Object?>> currencies;
  final List<Map<String, Object?>> journals;
  final List<Map<String, Object?>> cashAccounts;
}

import 'package:flutter/material.dart';

/// Shared RTL entity-list shell for feature modules.
class EntityListTemplate<T> extends StatelessWidget {
  const EntityListTemplate({
    required this.title,
    required this.searchHint,
    required this.searchValue,
    required this.onSearch,
    required this.items,
    required this.itemBuilder,
    required this.onAdd,
    required this.addLabel,
    this.emptyMessage = 'لا توجد بيانات لعرضها',
    super.key,
  });

  final String title;
  final String searchHint;
  final String searchValue;
  final ValueChanged<String> onSearch;
  final List<T> items;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final VoidCallback onAdd;
  final String addLabel;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(title,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        )),
              ),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add),
                label: Text(addLabel),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextFormField(
            key: const ValueKey('entity-search'),
            initialValue: searchValue,
            onChanged: onSearch,
            decoration: InputDecoration(
              hintText: searchHint,
              prefixIcon: const Icon(Icons.search),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(emptyMessage,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      itemBuilder(context, items[index]),
                ),
        ),
      ],
    );
  }
}

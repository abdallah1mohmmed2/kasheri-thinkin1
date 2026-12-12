# Kasheri Thinkin1 — Supermarket ERP

مشروع نظام إدارة سوبرماركت يعمل محلياً أولاً على Android وWindows باستخدام Flutter/Dart وSQLite مستقلة لكل جهاز.

## مبادئ التشغيل المعتمدة
- يعمل النظام بالكامل دون اتصال بالإنترنت.
- لكل جهاز قاعدة SQLite محلية مستقلة.
- عند توفر الإنترنت تُرفع نسخة احتياطية كاملة وآمنة من قاعدة الجهاز، ويمكن استعادتها بموافقة صريحة.
- النسخ الاحتياطي ليس مزامنة معاملات؛ لا توجد حالياً مزامنة سجلات بين الأجهزة أو دمج تلقائي لقواعدها.
- PostgreSQL خيار مستقبلي/احتياطي وليس قاعدة التشغيل الحالية.
- وحدة `local_device_transfer` مؤجلة ومعطلة.

## حالة المستودع
المستودع يحتوي حالياً على أساس Flutter، ومخطط SQLite v8، وأعمال نطاقية أولية موزعة على سبعة وكلاء. التنفيذ ما زال تدريجياً؛ لا تعتبر أي وحدة مكتملة إلا وفق توثيق الوكيل واختبارات CI الخاصة بها.

### حالة نقاط البيع (Agent 03)
- المنفذ: حسابات مالية دقيقة بوحدات صحيحة (scale 10000)، تجميع إجماليات الفاتورة والخصومات، والتحقق من مسودات الدفع النقدي والمحافظ، مع اختبارات نطاقية.
- غير المكتمل: واجهة POS التشغيلية، حفظ الفواتير والمدفوعات في SQLite، تنسيق البيع والمرتجعات الذري، تكامل المخزون والمحاسبة، ومسار البيع دون اتصال من البداية للنهاية.
- لا يوجد حالياً دليل على اجتياز Android CI في آخر تشغيل مسجل؛ راجع [PR #1](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/pull/1) و[Actions](https://github.com/abdallah1mohmmed2/kasheri-thinkin1/actions).

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.

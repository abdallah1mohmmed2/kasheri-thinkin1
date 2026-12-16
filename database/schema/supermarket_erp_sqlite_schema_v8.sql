-- =====================================================================
-- Supermarket & Retail ERP — SQLite Schema (الدورات 1 → 7 + إصلاحات سلامة، إصدار المخطط 8)
-- متوافق مع SQLite 3.24+ (بدون دوال نوافذ OVER، بدون json_extract، بدون أعمدة محسوبة)
-- المعرّفات UUID نصية، التواريخ ISO-8601 نصية UTC، المبالغ REAL (قرّب بـ ROUND في التطبيق).
--
-- ملاحظات تشغيل مهمة:
--   * PRAGMA foreign_keys = ON يجب تنفيذها عند كل فتح اتصال (SQLite لا يحفظها).
--   * إصدار المخطط 8: عضويات متعددة الفروع، جلسة فرع محلية، حماية القيود والفترات، وعملة صريحة للحركات.
--   * حساب SHA-256 لسجل الرقابة يتم في التطبيق (AuditService)؛ القاعدة تفرض الربط
--     والتحقق من وجود التجزئة وتمنع التعديل/الحذف.
--   * القيد المحاسبي: أنشئ journal_entries (is_posted=0) ثم السطور ثم UPDATE is_posted=1.
--   * البحث النصي FTS5 اختياري: أنشئه وقت التشغيل مع تراجع إلى LIKE (انظر آخر الملف).
-- =====================================================================
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;

BEGIN;

-- =====================================================================
-- 1) المصادقة والفروع (الدورة 1)
-- =====================================================================
CREATE TABLE branches (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  governorate TEXT, address TEXT, phone TEXT,
  is_main INTEGER NOT NULL DEFAULT 0 CHECK (is_main IN (0,1)),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);

CREATE TABLE roles (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  code TEXT NOT NULL UNIQUE,
  name_ar TEXT NOT NULL,
  description TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);

CREATE TABLE role_permissions (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  role_id TEXT NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
  permission_key TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  UNIQUE (role_id, permission_key)
);

CREATE TABLE users (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  firebase_uid TEXT NOT NULL UNIQUE,
  branch_id TEXT REFERENCES branches(id),
  role_id TEXT NOT NULL REFERENCES roles(id),
  full_name TEXT NOT NULL,
  email TEXT, phone TEXT,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  last_login_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);
CREATE INDEX idx_users_branch ON users(branch_id);
CREATE INDEX idx_users_role ON users(role_id);

CREATE TABLE devices (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  platform TEXT NOT NULL CHECK (platform IN ('ANDROID','WINDOWS','WEB')),
  device_name TEXT, fcm_token TEXT, app_version TEXT, last_seen_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);
CREATE INDEX idx_devices_user ON devices(user_id);

CREATE TABLE idempotency_keys (
  key TEXT PRIMARY KEY,
  user_id TEXT REFERENCES users(id),
  request_method TEXT NOT NULL,
  request_path TEXT NOT NULL,
  request_hash TEXT,
  response_status INTEGER,
  response_body TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  expires_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now','+7 days'))
);
CREATE INDEX idx_idem_expires ON idempotency_keys(expires_at);

-- سجل الرقابة: سلسلة SHA-256 تُحسب في التطبيق (AuditService)، وقاعدة البيانات
-- تفرض الربط بالسجل السابق وتمنع التعديل والحذف.
CREATE TABLE audit_logs (
  seq INTEGER PRIMARY KEY AUTOINCREMENT,
  id TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  user_id TEXT REFERENCES users(id),
  branch_id TEXT REFERENCES branches(id),
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT,
  old_data TEXT,
  new_data TEXT,
  request_id TEXT,
  ip_address TEXT,
  event_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  prev_hash TEXT NOT NULL,
  row_hash TEXT NOT NULL CHECK (length(trim(row_hash)) = 64),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_audit_entity ON audit_logs(entity_type, entity_id);
CREATE INDEX idx_audit_user ON audit_logs(user_id, event_at);

CREATE TABLE feature_flags (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  flag_key TEXT NOT NULL UNIQUE,
  is_enabled INTEGER NOT NULL DEFAULT 0 CHECK (is_enabled IN (0,1)),
  platform TEXT CHECK (platform IN ('ANDROID','WINDOWS','WEB')),
  min_app_version TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

-- الإعدادات الـ 35 (الدورة 5)
CREATE TABLE system_settings (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  setting_no INTEGER NOT NULL CHECK (setting_no BETWEEN 1 AND 35),
  setting_key TEXT NOT NULL,
  setting_value TEXT,
  value_type TEXT NOT NULL DEFAULT 'STRING' CHECK (value_type IN ('STRING','NUMBER','BOOL','JSON')),
  group_code TEXT NOT NULL CHECK (group_code IN
    ('GENERAL','SALES_POS','PROMO_SCALE','INVENTORY_FEFO','ACCOUNTING_PARTNERS','PRINT_BACKUP_SYNC')),
  requires_manager_pin INTEGER NOT NULL DEFAULT 0 CHECK (requires_manager_pin IN (0,1)),
  description TEXT,
  updated_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (setting_key <> 'accounting.partner_distribution_mode' OR setting_value IN ('shares','percentage'))
);
CREATE UNIQUE INDEX uq_settings_no  ON system_settings(COALESCE(branch_id,''), setting_no);
CREATE UNIQUE INDEX uq_settings_key ON system_settings(COALESCE(branch_id,''), setting_key);

-- =====================================================================
-- 2) العملات والكتالوج المركزي والأصناف (الدورات 1 و6 و7)
-- =====================================================================
CREATE TABLE currencies (
  code TEXT PRIMARY KEY CHECK (length(code) = 3),
  name_ar TEXT NOT NULL,
  symbol TEXT,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))
);

CREATE TABLE currency_exchange_rates (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  currency_code TEXT NOT NULL REFERENCES currencies(code),
  rate_to_base REAL NOT NULL CHECK (rate_to_base > 0),
  effective_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  set_by TEXT REFERENCES users(id),
  approved_by_pin INTEGER NOT NULL DEFAULT 0 CHECK (approved_by_pin IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_fx_currency_date ON currency_exchange_rates(currency_code, effective_at);

-- الكتالوج المرجعي المركزي: هوية فقط، لا أسعار ولا تكلفة ولا مخزون ولا دفعات
CREATE TABLE central_reference_catalog (
  catalog_uuid TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  catalog_version INTEGER NOT NULL DEFAULT 1 CHECK (catalog_version >= 1),
  name_ar TEXT NOT NULL,
  name_en TEXT, brand TEXT, category_name TEXT,
  item_kind TEXT NOT NULL DEFAULT 'COUNT' CHECK (item_kind IN ('COUNT','WEIGHED')),
  image_url TEXT,
  status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','RETIRED')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_crc_name_ar ON central_reference_catalog(name_ar);
CREATE INDEX idx_crc_version ON central_reference_catalog(catalog_version);

CREATE TABLE central_catalog_units (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  catalog_uuid TEXT NOT NULL REFERENCES central_reference_catalog(catalog_uuid) ON DELETE CASCADE,
  unit_name TEXT NOT NULL,
  conversion_factor REAL NOT NULL CHECK (conversion_factor > 0),
  barcode TEXT CHECK (barcode IS NULL OR
    (length(barcode) BETWEEN 8 AND 14 AND barcode NOT GLOB '*[^0-9]*')),
  is_base_unit INTEGER NOT NULL DEFAULT 0 CHECK (is_base_unit IN (0,1)),
  UNIQUE (catalog_uuid, unit_name)
);
CREATE UNIQUE INDEX uq_ccu_barcode ON central_catalog_units(barcode) WHERE barcode IS NOT NULL;

CREATE TABLE product_categories (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  parent_id TEXT REFERENCES product_categories(id),
  name TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);

-- products: سجل تشغيلي. catalog_uuid مرجع منطقي للكتالوج المركزي (بلا FK لأن
-- النسخة المحلية تخزنه في catalog_cache).
CREATE TABLE products (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  category_id TEXT REFERENCES product_categories(id),
  is_scale_item INTEGER NOT NULL DEFAULT 0 CHECK (is_scale_item IN (0,1)),
  scale_plu_code TEXT,
  base_unit_name TEXT NOT NULL DEFAULT 'حبة',
  track_expiry INTEGER NOT NULL DEFAULT 0 CHECK (track_expiry IN (0,1)),
  stock_base_qty REAL NOT NULL DEFAULT 0,
  avg_cost REAL NOT NULL DEFAULT 0 CHECK (avg_cost >= 0),
  min_stock_qty REAL NOT NULL DEFAULT 0 CHECK (min_stock_qty >= 0),
  max_stock_qty REAL,
  catalog_uuid TEXT,
  catalog_version INTEGER,
  pricing_currency_code TEXT REFERENCES currencies(code),
  target_margin_percent REAL CHECK (target_margin_percent IS NULL OR target_margin_percent >= 0),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT,
  CHECK (
    (is_scale_item = 1 AND scale_plu_code IS NOT NULL AND length(scale_plu_code) = 4 AND scale_plu_code NOT GLOB '*[^0-9]*') OR
    (is_scale_item = 0 AND scale_plu_code IS NULL)
  )
);
CREATE UNIQUE INDEX uq_products_plu ON products(scale_plu_code)
  WHERE scale_plu_code IS NOT NULL AND deleted_at IS NULL;
CREATE UNIQUE INDEX uq_products_catalog_per_branch
  ON products(COALESCE(branch_id,''), catalog_uuid)
  WHERE catalog_uuid IS NOT NULL AND deleted_at IS NULL;
CREATE INDEX idx_products_category ON products(category_id);
CREATE INDEX idx_products_name ON products(name);
CREATE INDEX idx_products_branch ON products(branch_id);

CREATE TABLE product_units_barcodes (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  product_id TEXT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  unit_name TEXT NOT NULL,
  conversion_factor REAL NOT NULL CHECK (conversion_factor > 0),
  barcode TEXT,
  retail_price REAL NOT NULL DEFAULT 0 CHECK (retail_price >= 0),
  wholesale_price REAL NOT NULL DEFAULT 0 CHECK (wholesale_price >= 0),
  purchase_price REAL NOT NULL DEFAULT 0 CHECK (purchase_price >= 0),
  is_base_unit INTEGER NOT NULL DEFAULT 0 CHECK (is_base_unit IN (0,1)),
  is_default_sale INTEGER NOT NULL DEFAULT 0 CHECK (is_default_sale IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT,
  UNIQUE (product_id, unit_name)
);
CREATE UNIQUE INDEX uq_unit_barcode ON product_units_barcodes(barcode)
  WHERE barcode IS NOT NULL AND deleted_at IS NULL;
CREATE UNIQUE INDEX uq_one_base_unit ON product_units_barcodes(product_id)
  WHERE is_base_unit = 1 AND deleted_at IS NULL;

-- =====================================================================
-- 3) المحاسبة: دليل الحسابات، الصناديق، القيد المخفي (الدورة 2)
-- =====================================================================
CREATE TABLE chart_of_accounts (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  code TEXT NOT NULL UNIQUE,
  name_ar TEXT NOT NULL,
  account_type TEXT NOT NULL CHECK (account_type IN ('ASSET','LIABILITY','EQUITY','REVENUE','EXPENSE')),
  parent_id TEXT REFERENCES chart_of_accounts(id),
  is_postable INTEGER NOT NULL DEFAULT 1 CHECK (is_postable IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);

CREATE TABLE cash_accounts (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  account_id TEXT REFERENCES chart_of_accounts(id),
  code TEXT NOT NULL UNIQUE,
  name_ar TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('MAIN_CASH','DRAWER','WALLET','BANK')),
  currency_code TEXT NOT NULL DEFAULT 'YER' REFERENCES currencies(code),
  current_balance REAL NOT NULL DEFAULT 0,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);

-- القيد: يُنشأ is_posted=0 ثم تُدرج السطور ثم يُرحَّل is_posted=1 (يتحقق التوازن عندها)
CREATE TABLE journal_entries (
  entry_no INTEGER PRIMARY KEY AUTOINCREMENT,
  id TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  entry_date TEXT NOT NULL DEFAULT (date('now')),
  description TEXT,
  source_type TEXT,
  source_id TEXT,
  is_posted INTEGER NOT NULL DEFAULT 0 CHECK (is_posted IN (0,1)),
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_je_source ON journal_entries(source_type, source_id);
CREATE INDEX idx_je_date ON journal_entries(entry_date);

CREATE TABLE parties (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  code TEXT UNIQUE,
  name TEXT NOT NULL,
  party_type TEXT NOT NULL CHECK (party_type IN ('CUSTOMER','SUPPLIER','BOTH')),
  phone TEXT, address TEXT,
  credit_limit REAL NOT NULL DEFAULT 0 CHECK (credit_limit >= 0),
  credit_limit_currency_code TEXT NOT NULL DEFAULT 'YER' REFERENCES currencies(code),
  default_price_mode TEXT NOT NULL DEFAULT 'RETAIL' CHECK (default_price_mode IN ('RETAIL','WHOLESALE')),
  payment_due_days INTEGER NOT NULL DEFAULT 30 CHECK (payment_due_days >= 0),
  loyalty_points_balance INTEGER NOT NULL DEFAULT 0 CHECK (loyalty_points_balance >= 0),
  notes TEXT,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);
CREATE INDEX idx_parties_name ON parties(name);
CREATE INDEX idx_parties_type ON parties(party_type);

CREATE TABLE journal_lines (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  journal_entry_id TEXT NOT NULL REFERENCES journal_entries(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES chart_of_accounts(id),
  party_id TEXT REFERENCES parties(id),
  dr_amount REAL NOT NULL DEFAULT 0 CHECK (dr_amount >= 0),
  cr_amount REAL NOT NULL DEFAULT 0 CHECK (cr_amount >= 0),
  memo TEXT,
  CHECK ((dr_amount > 0) <> (cr_amount > 0))
);
CREATE INDEX idx_jl_entry ON journal_lines(journal_entry_id);
CREATE INDEX idx_jl_account ON journal_lines(account_id);

-- =====================================================================
-- 4) الموظفون والورديات (الدورة 4، مطلوبة للفواتير)
-- =====================================================================
CREATE TABLE employees (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  user_id TEXT REFERENCES users(id),
  full_name TEXT NOT NULL,
  job_title TEXT, phone TEXT, hire_date TEXT,
  base_salary REAL NOT NULL DEFAULT 0 CHECK (base_salary >= 0),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);

CREATE TABLE shifts (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  cashier_user_id TEXT NOT NULL REFERENCES users(id),
  cash_account_id TEXT REFERENCES cash_accounts(id),
  opened_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  opening_cash REAL NOT NULL DEFAULT 0,
  closed_at TEXT,
  counted_cash REAL,
  expected_cash REAL,
  difference_amount REAL,
  status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','CLOSED')),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE UNIQUE INDEX uq_one_open_shift_per_cashier ON shifts(cashier_user_id) WHERE status = 'OPEN';

-- =====================================================================
-- 5) العروض، المبيعات، السندات، دفتر «له وعليه» (الدورة 2)
-- =====================================================================
CREATE TABLE promotions (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  name TEXT NOT NULL,
  promo_type TEXT NOT NULL CHECK (promo_type IN ('PERCENT','FIXED','BUY_X_GET_Y','BUNDLE')),
  discount_percent REAL CHECK (discount_percent BETWEEN 0 AND 100),
  discount_amount REAL CHECK (discount_amount >= 0),
  bundle_price REAL CHECK (bundle_price >= 0),
  starts_at TEXT NOT NULL,
  ends_at TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (ends_at > starts_at)
);
CREATE TABLE promotion_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  promotion_id TEXT NOT NULL REFERENCES promotions(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  unit_id TEXT REFERENCES product_units_barcodes(id),
  required_qty REAL NOT NULL DEFAULT 1 CHECK (required_qty > 0),
  free_qty REAL NOT NULL DEFAULT 0 CHECK (free_qty >= 0)
);

CREATE TABLE sales_invoices (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  invoice_no TEXT NOT NULL UNIQUE,
  client_uuid TEXT UNIQUE,
  shift_id TEXT REFERENCES shifts(id),
  cashier_user_id TEXT REFERENCES users(id),
  party_id TEXT REFERENCES parties(id),
  price_mode TEXT NOT NULL DEFAULT 'RETAIL' CHECK (price_mode IN ('RETAIL','WHOLESALE')),
  currency_code TEXT NOT NULL DEFAULT 'YER' REFERENCES currencies(code),
  exchange_rate REAL NOT NULL DEFAULT 1.0 CHECK (exchange_rate > 0),
  status TEXT NOT NULL DEFAULT 'POSTED' CHECK (status IN ('HELD','POSTED','VOID')),
  invoice_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  subtotal REAL NOT NULL DEFAULT 0,
  discount_amount REAL NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  net_total REAL NOT NULL DEFAULT 0,
  paid_total REAL NOT NULL DEFAULT 0,
  remaining_alayh REAL NOT NULL DEFAULT 0 CHECK (remaining_alayh >= 0),
  change_given REAL NOT NULL DEFAULT 0 CHECK (change_given >= 0),
  loyalty_points_earned INTEGER NOT NULL DEFAULT 0 CHECK (loyalty_points_earned >= 0),
  loyalty_points_redeemed INTEGER NOT NULL DEFAULT 0 CHECK (loyalty_points_redeemed >= 0),
  loyalty_discount REAL NOT NULL DEFAULT 0 CHECK (loyalty_discount >= 0),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT,
  CHECK (remaining_alayh = 0 OR party_id IS NOT NULL)
);
CREATE INDEX idx_si_date ON sales_invoices(invoice_date);
CREATE INDEX idx_si_party ON sales_invoices(party_id);
CREATE INDEX idx_si_shift ON sales_invoices(shift_id);

CREATE TABLE sales_invoice_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  invoice_id TEXT NOT NULL REFERENCES sales_invoices(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  unit_id TEXT REFERENCES product_units_barcodes(id),
  unit_name TEXT NOT NULL,
  qty REAL NOT NULL CHECK (qty > 0),
  conversion_factor REAL NOT NULL CHECK (conversion_factor > 0),
  base_qty REAL NOT NULL,
  unit_price REAL NOT NULL CHECK (unit_price >= 0),
  unit_cost REAL NOT NULL DEFAULT 0,
  line_discount REAL NOT NULL DEFAULT 0,
  line_total REAL NOT NULL,
  is_scale_weighed INTEGER NOT NULL DEFAULT 0 CHECK (is_scale_weighed IN (0,1)),
  scanned_barcode TEXT,
  promotion_id TEXT REFERENCES promotions(id),
  promo_discount REAL NOT NULL DEFAULT 0
);
CREATE INDEX idx_sii_invoice ON sales_invoice_items(invoice_id);
CREATE INDEX idx_sii_product ON sales_invoice_items(product_id);

CREATE TABLE sales_payments (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  invoice_id TEXT NOT NULL REFERENCES sales_invoices(id) ON DELETE CASCADE,
  method TEXT NOT NULL CHECK (method IN ('CASH','WALLET')),
  cash_account_id TEXT NOT NULL REFERENCES cash_accounts(id),
  amount REAL NOT NULL CHECK (amount > 0),
  currency_code TEXT NOT NULL DEFAULT 'YER' REFERENCES currencies(code),
  exchange_rate REAL NOT NULL DEFAULT 1.0 CHECK (exchange_rate > 0),
  wallet_receipt_no TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (method <> 'WALLET' OR (wallet_receipt_no IS NOT NULL AND length(wallet_receipt_no) >= 6))
);
CREATE INDEX idx_sp_invoice ON sales_payments(invoice_id);

CREATE TABLE vouchers (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  voucher_no TEXT NOT NULL UNIQUE,
  client_uuid TEXT UNIQUE,
  voucher_type TEXT NOT NULL CHECK (voucher_type IN ('RECEIPT','PAYMENT','ADJUSTMENT')),
  party_id TEXT NOT NULL REFERENCES parties(id),
  cash_account_id TEXT REFERENCES cash_accounts(id),
  amount REAL NOT NULL CHECK (amount > 0),
  currency_code TEXT NOT NULL DEFAULT 'YER' REFERENCES currencies(code),
  exchange_rate REAL NOT NULL DEFAULT 1.0 CHECK (exchange_rate > 0),
  wallet_receipt_no TEXT,
  voucher_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  description TEXT,
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);
CREATE INDEX idx_vouchers_party ON vouchers(party_id);

-- دفتر «له وعليه»: المصدر الوحيد لأرصدة الأطراف
CREATE TABLE lah_alayh_ledger (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  party_id TEXT NOT NULL REFERENCES parties(id),
  entry_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  description TEXT NOT NULL,
  doc_type TEXT NOT NULL,
  doc_id TEXT,
  doc_no TEXT,
  alayh_amount REAL NOT NULL DEFAULT 0 CHECK (alayh_amount >= 0),
  lah_amount REAL NOT NULL DEFAULT 0 CHECK (lah_amount >= 0),
  currency_code TEXT NOT NULL DEFAULT 'YER' REFERENCES currencies(code),
  exchange_rate REAL NOT NULL DEFAULT 1.0 CHECK (exchange_rate > 0),
  foreign_amount REAL,
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK ((alayh_amount > 0) <> (lah_amount > 0))
);
CREATE INDEX idx_ledger_party_date ON lah_alayh_ledger(party_id, entry_date);
CREATE INDEX idx_ledger_doc ON lah_alayh_ledger(doc_type, doc_id);

-- =====================================================================
-- 6) المخازن والمشتريات والدفعات والجرد (الدورة 3)
-- =====================================================================
CREATE TABLE warehouses (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  is_sales_floor INTEGER NOT NULL DEFAULT 0 CHECK (is_sales_floor IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);
CREATE TABLE storage_locations (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
  aisle TEXT, shelf TEXT,
  label TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT,
  UNIQUE (warehouse_id, aisle, shelf)
);
CREATE TABLE product_locations (
  product_id TEXT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  location_id TEXT NOT NULL REFERENCES storage_locations(id) ON DELETE CASCADE,
  PRIMARY KEY (product_id, location_id)
);

CREATE TABLE purchase_invoices (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  invoice_no TEXT NOT NULL UNIQUE,
  supplier_invoice_no TEXT,
  client_uuid TEXT UNIQUE,
  party_id TEXT NOT NULL REFERENCES parties(id),
  warehouse_id TEXT REFERENCES warehouses(id),
  invoice_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  currency_code TEXT NOT NULL DEFAULT 'YER' REFERENCES currencies(code),
  exchange_rate REAL NOT NULL DEFAULT 1.0 CHECK (exchange_rate > 0),
  foreign_amount REAL,
  subtotal REAL NOT NULL DEFAULT 0,
  discount_amount REAL NOT NULL DEFAULT 0,
  net_total REAL NOT NULL DEFAULT 0,
  paid_total REAL NOT NULL DEFAULT 0,
  remaining_lah REAL NOT NULL DEFAULT 0 CHECK (remaining_lah >= 0),
  cash_account_id TEXT REFERENCES cash_accounts(id),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  status TEXT NOT NULL DEFAULT 'POSTED' CHECK (status IN ('DRAFT','POSTED','VOID')),
  created_by TEXT REFERENCES users(id),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);
CREATE INDEX idx_pi_party ON purchase_invoices(party_id);
CREATE INDEX idx_pi_date ON purchase_invoices(invoice_date);

CREATE TABLE purchase_invoice_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  invoice_id TEXT NOT NULL REFERENCES purchase_invoices(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  unit_id TEXT REFERENCES product_units_barcodes(id),
  unit_name TEXT NOT NULL,
  qty REAL NOT NULL CHECK (qty > 0),
  bonus_qty REAL NOT NULL DEFAULT 0 CHECK (bonus_qty >= 0),
  conversion_factor REAL NOT NULL CHECK (conversion_factor > 0),
  base_qty_total REAL NOT NULL,
  unit_cost REAL NOT NULL CHECK (unit_cost >= 0),
  foreign_unit_cost REAL,
  effective_base_cost REAL NOT NULL,
  line_total REAL NOT NULL,
  batch_no TEXT,
  expiry_date TEXT
);
CREATE INDEX idx_pii_invoice ON purchase_invoice_items(invoice_id);
CREATE INDEX idx_pii_product ON purchase_invoice_items(product_id);

CREATE TABLE stock_batches (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  product_id TEXT NOT NULL REFERENCES products(id),
  warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
  location_id TEXT REFERENCES storage_locations(id),
  batch_no TEXT,
  expiry_date TEXT,
  qty_base REAL NOT NULL DEFAULT 0 CHECK (qty_base >= 0),
  unit_cost REAL NOT NULL DEFAULT 0,
  purchase_item_id TEXT REFERENCES purchase_invoice_items(id),
  received_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_batches_fefo ON stock_batches(product_id, expiry_date) WHERE qty_base > 0;

CREATE TABLE stock_movements (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  product_id TEXT NOT NULL REFERENCES products(id),
  warehouse_id TEXT REFERENCES warehouses(id),
  batch_id TEXT REFERENCES stock_batches(id),
  movement_type TEXT NOT NULL CHECK (movement_type IN
    ('PURCHASE','SALE','SALE_RETURN','PURCHASE_RETURN','UNPACK_OUT','UNPACK_IN',
     'STOCKTAKE_ADJ','WRITE_OFF','TRANSFER_OUT','TRANSFER_IN','OPENING')),
  qty_base REAL NOT NULL,
  unit_cost REAL,
  doc_type TEXT, doc_id TEXT,
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_sm_product ON stock_movements(product_id, created_at);
CREATE INDEX idx_sm_doc ON stock_movements(doc_type, doc_id);

CREATE TABLE unpack_events (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  product_id TEXT NOT NULL REFERENCES products(id),
  from_unit_id TEXT NOT NULL REFERENCES product_units_barcodes(id),
  to_unit_id TEXT NOT NULL REFERENCES product_units_barcodes(id),
  from_qty REAL NOT NULL CHECK (from_qty > 0),
  to_qty_base REAL NOT NULL CHECK (to_qty_base > 0),
  triggered_by_invoice_id TEXT REFERENCES sales_invoices(id),
  is_auto INTEGER NOT NULL DEFAULT 1 CHECK (is_auto IN (0,1)),
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE stocktakes (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  warehouse_id TEXT REFERENCES warehouses(id),
  stocktake_no TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'COUNTING' CHECK (status IN ('COUNTING','REVIEW','APPROVED','CANCELLED')),
  is_blind INTEGER NOT NULL DEFAULT 1 CHECK (is_blind IN (0,1)),
  started_by TEXT REFERENCES users(id),
  approved_by TEXT REFERENCES users(id),
  started_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  approved_at TEXT,
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE stocktake_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  stocktake_id TEXT NOT NULL REFERENCES stocktakes(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  counted_base_qty REAL NOT NULL CHECK (counted_base_qty >= 0),
  system_base_qty REAL,
  difference_qty REAL,
  difference_value REAL,
  counted_by TEXT REFERENCES users(id),
  UNIQUE (stocktake_id, product_id)
);

CREATE TABLE write_offs (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  write_off_no TEXT NOT NULL UNIQUE,
  product_id TEXT NOT NULL REFERENCES products(id),
  batch_id TEXT REFERENCES stock_batches(id),
  qty_base REAL NOT NULL CHECK (qty_base > 0),
  unit_cost REAL NOT NULL DEFAULT 0,
  reason TEXT NOT NULL CHECK (reason IN ('EXPIRED','DAMAGED','LOST','OTHER')),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  approved_by TEXT REFERENCES users(id),
  created_by TEXT REFERENCES users(id),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE sales_returns (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  return_no TEXT NOT NULL UNIQUE,
  client_uuid TEXT UNIQUE,
  original_invoice_id TEXT REFERENCES sales_invoices(id),
  party_id TEXT REFERENCES parties(id),
  total_amount REAL NOT NULL CHECK (total_amount > 0),
  refund_cash_account_id TEXT REFERENCES cash_accounts(id),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_by TEXT REFERENCES users(id),
  return_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE sales_return_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  return_id TEXT NOT NULL REFERENCES sales_returns(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  unit_name TEXT NOT NULL,
  qty REAL NOT NULL CHECK (qty > 0),
  base_qty REAL NOT NULL,
  unit_price REAL NOT NULL,
  line_total REAL NOT NULL,
  restock INTEGER NOT NULL DEFAULT 1 CHECK (restock IN (0,1))
);
CREATE TABLE purchase_returns (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  return_no TEXT NOT NULL UNIQUE,
  client_uuid TEXT UNIQUE,
  original_invoice_id TEXT REFERENCES purchase_invoices(id),
  party_id TEXT NOT NULL REFERENCES parties(id),
  total_amount REAL NOT NULL CHECK (total_amount > 0),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_by TEXT REFERENCES users(id),
  return_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE purchase_return_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  return_id TEXT NOT NULL REFERENCES purchase_returns(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  batch_id TEXT REFERENCES stock_batches(id),
  unit_name TEXT NOT NULL,
  qty REAL NOT NULL CHECK (qty > 0),
  base_qty REAL NOT NULL,
  unit_cost REAL NOT NULL,
  line_total REAL NOT NULL
);

CREATE TABLE purchase_orders (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  order_no TEXT NOT NULL UNIQUE,
  party_id TEXT NOT NULL REFERENCES parties(id),
  order_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  expected_date TEXT,
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','PARTIAL','RECEIVED','CANCELLED')),
  received_invoice_id TEXT REFERENCES purchase_invoices(id),
  created_by TEXT REFERENCES users(id),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE purchase_order_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  order_id TEXT NOT NULL REFERENCES purchase_orders(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  unit_name TEXT NOT NULL,
  qty_ordered REAL NOT NULL CHECK (qty_ordered > 0),
  qty_received REAL NOT NULL DEFAULT 0 CHECK (qty_received >= 0),
  expected_unit_cost REAL
);

CREATE TABLE warehouse_transfers (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  transfer_no TEXT NOT NULL UNIQUE,
  client_uuid TEXT UNIQUE,
  from_warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
  to_warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
  transfer_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  created_by TEXT REFERENCES users(id),
  notes TEXT,
  CHECK (from_warehouse_id <> to_warehouse_id)
);
CREATE TABLE warehouse_transfer_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  transfer_id TEXT NOT NULL REFERENCES warehouse_transfers(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  batch_id TEXT REFERENCES stock_batches(id),
  qty_base REAL NOT NULL CHECK (qty_base > 0)
);

CREATE TABLE refrigeration_units (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  warehouse_id TEXT REFERENCES warehouses(id),
  name TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('FRIDGE','FREEZER')),
  min_temp_c REAL NOT NULL,
  max_temp_c REAL NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  CHECK (max_temp_c >= min_temp_c)
);
CREATE TABLE temperature_logs (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  unit_id TEXT NOT NULL REFERENCES refrigeration_units(id),
  temp_c REAL NOT NULL,
  is_out_of_range INTEGER NOT NULL DEFAULT 0 CHECK (is_out_of_range IN (0,1)),
  recorded_by TEXT REFERENCES users(id),
  recorded_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  notes TEXT
);
CREATE INDEX idx_templog_unit ON temperature_logs(unit_id, recorded_at);

CREATE TABLE price_cost_history (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  product_id TEXT NOT NULL REFERENCES products(id),
  unit_id TEXT REFERENCES product_units_barcodes(id),
  old_retail_price REAL, new_retail_price REAL,
  old_wholesale_price REAL, new_wholesale_price REAL,
  old_avg_cost REAL, new_avg_cost REAL,
  reason TEXT NOT NULL CHECK (reason IN ('MANUAL','PURCHASE','FX_REPRICE','IMPORT','CATALOG_ADOPT')),
  changed_by TEXT REFERENCES users(id),
  changed_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_pch_product ON price_cost_history(product_id, changed_at);

-- =====================================================================
-- 7) الخزينة والرواتب والشركاء (الدورة 4)
-- =====================================================================
CREATE TABLE cash_transfers (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  transfer_no TEXT NOT NULL UNIQUE,
  client_uuid TEXT UNIQUE,
  from_account_id TEXT NOT NULL REFERENCES cash_accounts(id),
  to_account_id TEXT NOT NULL REFERENCES cash_accounts(id),
  amount REAL NOT NULL CHECK (amount > 0),
  fee_amount REAL NOT NULL DEFAULT 0 CHECK (fee_amount >= 0),
  wallet_receipt_no TEXT,
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_by TEXT REFERENCES users(id),
  transfer_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (from_account_id <> to_account_id)
);

CREATE TABLE expense_categories (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  name TEXT NOT NULL UNIQUE,
  account_id TEXT REFERENCES chart_of_accounts(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE expenses (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  expense_no TEXT NOT NULL UNIQUE,
  client_uuid TEXT UNIQUE,
  category_id TEXT NOT NULL REFERENCES expense_categories(id),
  cash_account_id TEXT NOT NULL REFERENCES cash_accounts(id),
  shift_id TEXT REFERENCES shifts(id),
  amount REAL NOT NULL CHECK (amount > 0),
  currency_code TEXT NOT NULL DEFAULT 'YER' REFERENCES currencies(code),
  exchange_rate REAL NOT NULL DEFAULT 1.0 CHECK (exchange_rate > 0),
  wallet_receipt_no TEXT,
  description TEXT,
  expense_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);
CREATE INDEX idx_expenses_date ON expenses(expense_date);
CREATE TABLE expense_budgets (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  category_id TEXT NOT NULL REFERENCES expense_categories(id),
  period_month TEXT NOT NULL,
  budget_amount REAL NOT NULL CHECK (budget_amount >= 0),
  UNIQUE (branch_id, category_id, period_month)
);

CREATE TABLE payroll_runs (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT NOT NULL REFERENCES branches(id),
  period_month TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','PAID','CANCELLED')),
  total_net REAL NOT NULL DEFAULT 0,
  cash_account_id TEXT REFERENCES cash_accounts(id),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  UNIQUE (branch_id, period_month)
);
CREATE TABLE payroll_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  payroll_run_id TEXT NOT NULL REFERENCES payroll_runs(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL REFERENCES employees(id),
  base_salary REAL NOT NULL,
  allowances REAL NOT NULL DEFAULT 0,
  deductions REAL NOT NULL DEFAULT 0,
  advances_deducted REAL NOT NULL DEFAULT 0,
  net_salary REAL NOT NULL,
  UNIQUE (payroll_run_id, employee_id)
);
CREATE TABLE employee_advances (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  employee_id TEXT NOT NULL REFERENCES employees(id),
  amount REAL NOT NULL CHECK (amount > 0),
  cash_account_id TEXT REFERENCES cash_accounts(id),
  advance_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  settled_amount REAL NOT NULL DEFAULT 0,
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE partners (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  party_id TEXT REFERENCES parties(id),
  full_name TEXT NOT NULL,
  phone TEXT,
  is_owner INTEGER NOT NULL DEFAULT 0 CHECK (is_owner IN (0,1)),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  deleted_at TEXT
);
-- قفل الشركاء: الحصص تلغي النسبة والعكس
CREATE TABLE partner_contracts (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  partner_id TEXT NOT NULL REFERENCES partners(id),
  branch_id TEXT REFERENCES branches(id),
  profit_mode TEXT NOT NULL CHECK (profit_mode IN ('SHARES','PERCENTAGE')),
  shares_count REAL,
  percentage REAL,
  capital_amount REAL NOT NULL DEFAULT 0 CHECK (capital_amount >= 0),
  start_date TEXT NOT NULL DEFAULT (date('now')),
  end_date TEXT,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (
    (profit_mode = 'SHARES' AND shares_count IS NOT NULL AND shares_count > 0 AND percentage IS NULL) OR
    (profit_mode = 'PERCENTAGE' AND percentage IS NOT NULL AND percentage > 0 AND percentage <= 100 AND shares_count IS NULL)
  )
);
CREATE TABLE profit_distributions (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  period_from TEXT NOT NULL,
  period_to TEXT NOT NULL,
  net_profit REAL NOT NULL,
  status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','APPROVED','PAID')),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (period_to >= period_from)
);
CREATE TABLE profit_distribution_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  distribution_id TEXT NOT NULL REFERENCES profit_distributions(id) ON DELETE CASCADE,
  partner_id TEXT NOT NULL REFERENCES partners(id),
  contract_id TEXT NOT NULL REFERENCES partner_contracts(id),
  share_ratio REAL NOT NULL,
  amount REAL NOT NULL,
  UNIQUE (distribution_id, partner_id)
);
CREATE TABLE partner_withdrawals (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  partner_id TEXT NOT NULL REFERENCES partners(id),
  cash_account_id TEXT NOT NULL REFERENCES cash_accounts(id),
  amount REAL NOT NULL CHECK (amount > 0),
  withdrawal_date TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  notes TEXT,
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

-- =====================================================================
-- 8) الفروع المتعددة (الدورة 6)
-- =====================================================================
CREATE TABLE inter_branch_transfers (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  transfer_no TEXT NOT NULL UNIQUE,
  client_uuid TEXT UNIQUE,
  from_branch_id TEXT NOT NULL REFERENCES branches(id),
  to_branch_id TEXT NOT NULL REFERENCES branches(id),
  status TEXT NOT NULL DEFAULT 'SENT'
    CHECK (status IN ('SENT','RECEIVED','RECEIVED_WITH_VARIANCE','CANCELLED')),
  sent_by TEXT REFERENCES users(id),
  received_by TEXT REFERENCES users(id),
  sent_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  received_at TEXT,
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (from_branch_id <> to_branch_id),
  CHECK (status NOT IN ('RECEIVED','RECEIVED_WITH_VARIANCE') OR received_at IS NOT NULL)
);
CREATE INDEX idx_ibt_to ON inter_branch_transfers(to_branch_id, status);
CREATE INDEX idx_ibt_from ON inter_branch_transfers(from_branch_id, status);
CREATE TABLE inter_branch_transfer_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  transfer_id TEXT NOT NULL REFERENCES inter_branch_transfers(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  catalog_uuid TEXT,
  unit_name TEXT NOT NULL,
  qty_sent_base REAL NOT NULL CHECK (qty_sent_base > 0),
  qty_received_base REAL CHECK (qty_received_base >= 0),
  unit_cost REAL NOT NULL DEFAULT 0
);

-- =====================================================================
-- 9) التراخيص والولاء والرادار ومقترحات الكتالوج (الدورة 7)
-- =====================================================================
CREATE TABLE tenant_licenses (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  tenant_name TEXT NOT NULL,
  branch_id TEXT REFERENCES branches(id),
  license_key_hash TEXT NOT NULL UNIQUE,
  plan_tier TEXT NOT NULL CHECK (plan_tier IN ('TRIAL','STANDARD','ENTERPRISE')),
  max_devices INTEGER NOT NULL DEFAULT 1 CHECK (max_devices >= 1),
  allowed_platforms TEXT NOT NULL DEFAULT 'ANDROID,WINDOWS,WEB' CHECK (allowed_platforms NOT GLOB '*[^A-Z,]*'),
  issued_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  expires_at TEXT NOT NULL,
  offline_grace_days INTEGER NOT NULL DEFAULT 30 CHECK (offline_grace_days >= 0),
  status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','SUSPENDED','EXPIRED','REVOKED')),
  signature_hmac_sha256 TEXT NOT NULL,
  last_heartbeat_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (expires_at > issued_at)
);
CREATE TABLE licensed_devices (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  license_id TEXT NOT NULL REFERENCES tenant_licenses(id) ON DELETE CASCADE,
  device_id TEXT REFERENCES devices(id),
  device_fingerprint TEXT NOT NULL,
  platform TEXT NOT NULL CHECK (platform IN ('ANDROID','WINDOWS','WEB')),
  activated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  last_online_verified_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  revoked_at TEXT,
  UNIQUE (license_id, device_fingerprint)
);

CREATE TABLE fx_reprice_batches (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  currency_code TEXT NOT NULL REFERENCES currencies(code),
  rate_id TEXT NOT NULL REFERENCES currency_exchange_rates(id),
  status TEXT NOT NULL DEFAULT 'PREVIEW' CHECK (status IN ('PREVIEW','APPLIED','CANCELLED')),
  applied_by TEXT REFERENCES users(id),
  applied_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE fx_reprice_items (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  batch_id TEXT NOT NULL REFERENCES fx_reprice_batches(id) ON DELETE CASCADE,
  product_id TEXT NOT NULL REFERENCES products(id),
  unit_id TEXT NOT NULL REFERENCES product_units_barcodes(id),
  old_price REAL NOT NULL,
  new_cost_base REAL NOT NULL,
  new_price REAL NOT NULL,
  margin_percent REAL,
  UNIQUE (batch_id, unit_id)
);

CREATE TABLE loyalty_programs (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  points_earn_divisor REAL NOT NULL DEFAULT 1000 CHECK (points_earn_divisor > 0),
  point_monetary_value REAL NOT NULL DEFAULT 1 CHECK (point_monetary_value > 0),
  min_redeem_points INTEGER NOT NULL DEFAULT 0 CHECK (min_redeem_points >= 0),
  is_active INTEGER NOT NULL DEFAULT 0 CHECK (is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE loyalty_points_ledger (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  party_id TEXT NOT NULL REFERENCES parties(id),
  entry_type TEXT NOT NULL CHECK (entry_type IN ('EARN','REDEEM_DISCOUNT','REDEEM_TO_LEDGER','ADJUST')),
  points INTEGER NOT NULL CHECK (points <> 0),
  monetary_value REAL NOT NULL DEFAULT 0 CHECK (monetary_value >= 0),
  invoice_id TEXT REFERENCES sales_invoices(id),
  ledger_entry_id TEXT REFERENCES lah_alayh_ledger(id),
  client_uuid TEXT UNIQUE,
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (
    (entry_type = 'EARN' AND points > 0) OR
    (entry_type IN ('REDEEM_DISCOUNT','REDEEM_TO_LEDGER') AND points < 0) OR
    (entry_type = 'ADJUST')
  )
);
CREATE INDEX idx_lpl_party ON loyalty_points_ledger(party_id, created_at);

CREATE TABLE supplier_visit_schedules (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  party_id TEXT NOT NULL REFERENCES parties(id),
  rep_name TEXT, rep_phone TEXT,
  visit_date TEXT NOT NULL,
  visit_time TEXT,
  status TEXT NOT NULL DEFAULT 'SCHEDULED' CHECK (status IN ('SCHEDULED','DONE','CANCELLED','MISSED')),
  requested_items TEXT, notes TEXT,
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_svs_date ON supplier_visit_schedules(visit_date, status);

CREATE TABLE debt_collection_logs (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  party_id TEXT NOT NULL REFERENCES parties(id),
  contact_method TEXT NOT NULL CHECK (contact_method IN ('CALL','VISIT','WHATSAPP','SMS')),
  contacted_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  promise_date TEXT,
  promise_amount REAL CHECK (promise_amount IS NULL OR promise_amount > 0),
  outcome TEXT NOT NULL DEFAULT 'NO_ANSWER' CHECK (outcome IN ('NO_ANSWER','PROMISED','PAID','REFUSED','POSTPONED')),
  voucher_id TEXT REFERENCES vouchers(id),
  notes TEXT,
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_dcl_party ON debt_collection_logs(party_id, contacted_at);

CREATE TABLE catalog_submissions_pending (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  submitted_by TEXT REFERENCES users(id),
  client_uuid TEXT UNIQUE,
  name_ar TEXT NOT NULL,
  name_en TEXT, brand TEXT, category_name TEXT,
  item_kind TEXT NOT NULL DEFAULT 'COUNT' CHECK (item_kind IN ('COUNT','WEIGHED')),
  raw_payload TEXT NOT NULL DEFAULT '{}',
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','REJECTED')),
  reviewed_by TEXT REFERENCES users(id),
  reviewed_at TEXT,
  reject_reason TEXT,
  approved_catalog_uuid TEXT REFERENCES central_reference_catalog(catalog_uuid),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  -- لا أسعار ولا مخزون في المقترح (فحص نصي دون json_extract لتوافق SQLite القديم)
  CHECK (
    instr(lower(raw_payload), '"price"') = 0 AND instr(lower(raw_payload), '"retail_price"') = 0 AND
    instr(lower(raw_payload), '"wholesale_price"') = 0 AND instr(lower(raw_payload), '"purchase_price"') = 0 AND
    instr(lower(raw_payload), '"cost"') = 0 AND instr(lower(raw_payload), '"avg_cost"') = 0 AND
    instr(lower(raw_payload), '"stock"') = 0 AND instr(lower(raw_payload), '"stock_base_qty"') = 0 AND
    instr(lower(raw_payload), '"qty"') = 0 AND instr(lower(raw_payload), '"batch"') = 0 AND
    instr(lower(raw_payload), '"expiry_date"') = 0
  ),
  CHECK (status = 'PENDING' OR (reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL)),
  CHECK (status <> 'APPROVED' OR approved_catalog_uuid IS NOT NULL)
);
CREATE INDEX idx_csp_status ON catalog_submissions_pending(status, created_at);
CREATE TABLE catalog_submission_units (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  submission_id TEXT NOT NULL REFERENCES catalog_submissions_pending(id) ON DELETE CASCADE,
  unit_name TEXT NOT NULL,
  conversion_factor REAL NOT NULL CHECK (conversion_factor > 0),
  barcode TEXT CHECK (barcode IS NULL OR
    (length(barcode) BETWEEN 8 AND 14 AND barcode NOT GLOB '*[^0-9]*')),
  is_base_unit INTEGER NOT NULL DEFAULT 0 CHECK (is_base_unit IN (0,1)),
  UNIQUE (submission_id, unit_name)
);

-- =====================================================================
-- 10) أدوات التشغيل: الفترات المالية، النسخ، الاستيراد، المفضلة، الإشعارات، التقارير
-- =====================================================================
CREATE TABLE backup_log (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  kind TEXT NOT NULL CHECK (kind IN ('MANUAL','AUTO','BEFORE_RESTORE','BEFORE_PERIOD_CLOSE')),
  file_name TEXT NOT NULL,
  size_bytes INTEGER,
  sha256 TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'OK' CHECK (status IN ('OK','FAILED','RESTORED')),
  cloud_synced_at TEXT,
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE fiscal_periods (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  period_from TEXT NOT NULL,
  period_to TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','CLOSED')),
  backup_log_id TEXT REFERENCES backup_log(id),
  closed_by TEXT REFERENCES users(id),
  closed_at TEXT,
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  CHECK (period_to >= period_from),
  CHECK (status = 'OPEN' OR (closed_at IS NOT NULL AND backup_log_id IS NOT NULL))
);

CREATE TABLE import_jobs (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  direction TEXT NOT NULL CHECK (direction IN ('IMPORT','EXPORT')),
  file_format TEXT NOT NULL CHECK (file_format IN ('CSV','JSON')),
  conflict_policy TEXT CHECK (conflict_policy IN ('SKIP','UPDATE_EMPTY_ONLY','OVERWRITE')),
  is_dry_run INTEGER NOT NULL DEFAULT 0 CHECK (is_dry_run IN (0,1)),
  hide_cost_prices INTEGER NOT NULL DEFAULT 0 CHECK (hide_cost_prices IN (0,1)),
  file_name TEXT,
  rows_total INTEGER NOT NULL DEFAULT 0,
  rows_ok INTEGER NOT NULL DEFAULT 0,
  rows_failed INTEGER NOT NULL DEFAULT 0,
  errors TEXT,
  status TEXT NOT NULL DEFAULT 'DONE' CHECK (status IN ('RUNNING','DONE','FAILED')),
  created_by TEXT REFERENCES users(id),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE report_favorites (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  report_no INTEGER NOT NULL CHECK (report_no BETWEEN 1 AND 55),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  PRIMARY KEY (user_id, report_no)
);

CREATE TABLE manager_pin_events (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  branch_id TEXT REFERENCES branches(id),
  requested_by TEXT REFERENCES users(id),
  approved_by TEXT REFERENCES users(id),
  action_code TEXT NOT NULL,
  entity_type TEXT, entity_id TEXT,
  result TEXT NOT NULL CHECK (result IN ('APPROVED','DENIED')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE notifications (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  user_id TEXT REFERENCES users(id),
  branch_id TEXT REFERENCES branches(id),
  kind TEXT NOT NULL,
  title TEXT NOT NULL,
  body TEXT,
  payload TEXT,
  is_read INTEGER NOT NULL DEFAULT 0 CHECK (is_read IN (0,1)),
  fcm_sent_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_notif_user ON notifications(user_id, is_read, created_at);

CREATE TABLE report_runs (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  user_id TEXT REFERENCES users(id),
  branch_id TEXT REFERENCES branches(id),
  report_code TEXT NOT NULL,
  params TEXT,
  output TEXT NOT NULL DEFAULT 'PDF' CHECK (output IN ('PDF','PRINT','THERMAL')),
  row_count INTEGER,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_report_runs_code ON report_runs(report_code, created_at);

-- =====================================================================
-- 11) جداول التخزين المحلي والمزامنة (خاصة بتطبيق SQLite على الجهاز)
-- =====================================================================
CREATE TABLE sync_queue (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  entity_type TEXT NOT NULL,                       -- SALE_INVOICE, VOUCHER, PARTY, PRODUCT ...
  entity_id TEXT NOT NULL,
  operation TEXT NOT NULL CHECK (operation IN ('CREATE','UPDATE','DELETE')),
  endpoint TEXT NOT NULL,
  payload TEXT NOT NULL,
  idempotency_key TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','SYNCING','SYNCED','FAILED')),
  attempts INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  synced_at TEXT
);
CREATE INDEX idx_sync_status ON sync_queue(status, created_at);
CREATE INDEX idx_sync_entity ON sync_queue(entity_type, entity_id);

CREATE TABLE sync_batches (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  device_id TEXT REFERENCES devices(id),
  user_id TEXT REFERENCES users(id),
  branch_id TEXT REFERENCES branches(id),
  ops_count INTEGER NOT NULL CHECK (ops_count BETWEEN 1 AND 100),
  ok_count INTEGER NOT NULL DEFAULT 0,
  failed_count INTEGER NOT NULL DEFAULT 0,
  received_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE sync_operations (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' || substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',abs(random()) % 4 + 1,1) || substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))),
  batch_id TEXT NOT NULL REFERENCES sync_batches(id) ON DELETE CASCADE,
  client_uuid TEXT NOT NULL,
  op_type TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('SYNCED','DUPLICATE','FAILED')),
  error_code TEXT, error_message TEXT,
  processed_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  UNIQUE (client_uuid, op_type)
);

-- ذاكرة الكتالوج المركزي المؤقتة (حتى 10,000 نتيجة، تعمل دون اتصال)
CREATE TABLE catalog_cache (
  catalog_uuid TEXT PRIMARY KEY,
  catalog_version INTEGER NOT NULL CHECK (catalog_version >= 1),
  name_ar TEXT NOT NULL,
  name_en TEXT, brand TEXT, category_name TEXT,
  item_kind TEXT NOT NULL DEFAULT 'COUNT' CHECK (item_kind IN ('COUNT','WEIGHED')),
  units_json TEXT NOT NULL DEFAULT '[]',           -- وحدات مرجعية بلا أسعار
  barcodes TEXT NOT NULL DEFAULT '',               -- باركودات مفصولة بمسافة للبحث
  cached_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  last_accessed_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX idx_cc_name ON catalog_cache(name_ar);
CREATE INDEX idx_cc_accessed ON catalog_cache(last_accessed_at);

CREATE TABLE catalog_sync_state (
  state_key TEXT PRIMARY KEY,
  state_value TEXT,
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

-- =====================================================================
-- 12) Views (بدون دوال نوافذ OVER لتوافق أجهزة أندرويد القديمة)
-- =====================================================================
CREATE VIEW v_party_balance AS
-- لا تجمع عملات مختلفة: كل صف يمثل طرفاً واحداً وعملة واحدة.
SELECT
  p.id AS party_id, p.name, p.party_type, l.currency_code,
  ROUND(COALESCE(SUM(l.alayh_amount),0),2) AS total_alayh,
  ROUND(COALESCE(SUM(l.lah_amount),0),2) AS total_lah,
  ROUND(COALESCE(SUM(l.lah_amount),0) - COALESCE(SUM(l.alayh_amount),0),2) AS net,
  CASE
    WHEN ROUND(COALESCE(SUM(l.alayh_amount),0),2) > ROUND(COALESCE(SUM(l.lah_amount),0),2) THEN 'ALAYH'
    WHEN ROUND(COALESCE(SUM(l.lah_amount),0),2) > ROUND(COALESCE(SUM(l.alayh_amount),0),2) THEN 'LAH'
    ELSE 'ZERO'
  END AS balance_side,
  ROUND(ABS(COALESCE(SUM(l.lah_amount),0) - COALESCE(SUM(l.alayh_amount),0)),2) AS balance_abs
FROM parties p
JOIN lah_alayh_ledger l ON l.party_id = p.id
WHERE p.deleted_at IS NULL
GROUP BY p.id, p.name, p.party_type, l.currency_code;

CREATE VIEW v_party_totals AS
SELECT party_type, currency_code,
  ROUND(SUM(CASE WHEN balance_side='ALAYH' THEN balance_abs ELSE 0 END),2) AS total_remaining_alayh,
  ROUND(SUM(CASE WHEN balance_side='LAH'   THEN balance_abs ELSE 0 END),2) AS total_remaining_lah
FROM v_party_balance GROUP BY party_type, currency_code;

CREATE VIEW v_expiry_radar AS
SELECT b.id AS batch_id, p.id AS product_id, p.name AS product_name, b.batch_no, b.expiry_date, b.qty_base,
  CAST(julianday(b.expiry_date) - julianday(date('now')) AS INTEGER) AS days_left,
  CASE
    WHEN b.expiry_date < date('now') THEN 'EXPIRED'
    WHEN b.expiry_date <= date('now','+30 day') THEN 'CRITICAL'
    WHEN b.expiry_date <= date('now','+90 day') THEN 'WARNING'
    ELSE 'OK'
  END AS status
FROM stock_batches b JOIN products p ON p.id = b.product_id
WHERE b.qty_base > 0 AND b.expiry_date IS NOT NULL AND p.deleted_at IS NULL;

CREATE VIEW v_low_stock AS
SELECT id AS product_id, code, name, stock_base_qty, min_stock_qty,
       (min_stock_qty - stock_base_qty) AS shortage_qty
FROM products
WHERE deleted_at IS NULL AND is_active = 1 AND min_stock_qty > 0 AND stock_base_qty <= min_stock_qty;

CREATE VIEW v_daily_sales_by_payment AS
SELECT date(si.invoice_date,'+3 hours') AS sale_date,   -- توقيت عدن UTC+3
  ca.name_ar AS payment_account, sp.method, sp.currency_code,
  COUNT(DISTINCT si.id) AS invoices_count,
  ROUND(SUM(sp.amount),2) AS total_amount
FROM sales_invoices si
JOIN sales_payments sp ON sp.invoice_id = si.id
JOIN cash_accounts ca ON ca.id = sp.cash_account_id
WHERE si.status = 'POSTED' AND si.deleted_at IS NULL
GROUP BY 1, 2, 3, 4;

CREATE VIEW v_debt_radar AS
SELECT p.id AS party_id, p.name, p.phone, p.credit_limit, p.payment_due_days,
  pb.balance_abs AS remaining_alayh, pb.currency_code,
  CASE WHEN p.credit_limit > 0 AND pb.currency_code=p.credit_limit_currency_code AND pb.balance_abs > p.credit_limit THEN 1 ELSE 0 END AS over_credit_limit,
  (SELECT MIN(l.entry_date) FROM lah_alayh_ledger l WHERE l.party_id = p.id AND l.currency_code=pb.currency_code AND l.alayh_amount > 0) AS oldest_alayh_entry,
  (SELECT MAX(l.entry_date) FROM lah_alayh_ledger l WHERE l.party_id = p.id AND l.currency_code=pb.currency_code AND l.lah_amount > 0)  AS last_payment_at
FROM parties p JOIN v_party_balance pb ON pb.party_id = p.id
WHERE p.party_type IN ('CUSTOMER','BOTH') AND pb.balance_side = 'ALAYH' AND pb.balance_abs > 0;

CREATE VIEW v_branch_kpis AS
SELECT b.id AS branch_id, b.name AS branch_name,
  COALESCE((SELECT SUM(si.net_total) FROM sales_invoices si
            WHERE si.branch_id = b.id AND si.status='POSTED' AND si.deleted_at IS NULL
              AND si.currency_code = COALESCE((SELECT setting_value FROM system_settings WHERE setting_key='general.base_currency' AND branch_id IS NULL LIMIT 1),'YER')
              AND date(si.invoice_date,'+3 hours') = date('now','+3 hours')),0) AS sales_today,
  COALESCE((SELECT SUM(pb.balance_abs) FROM v_party_balance pb JOIN parties p ON p.id = pb.party_id
            WHERE p.branch_id = b.id AND p.party_type IN ('CUSTOMER','BOTH') AND pb.balance_side='ALAYH'
              AND pb.currency_code = COALESCE((SELECT setting_value FROM system_settings WHERE setting_key='general.base_currency' AND branch_id IS NULL LIMIT 1),'YER')),0) AS total_remaining_alayh,
  COALESCE((SELECT SUM(pb.balance_abs) FROM v_party_balance pb JOIN parties p ON p.id = pb.party_id
            WHERE p.branch_id = b.id AND p.party_type IN ('SUPPLIER','BOTH') AND pb.balance_side='LAH'
              AND pb.currency_code = COALESCE((SELECT setting_value FROM system_settings WHERE setting_key='general.base_currency' AND branch_id IS NULL LIMIT 1),'YER')),0) AS total_remaining_lah,
  (SELECT COUNT(*) FROM products pr WHERE pr.branch_id = b.id AND pr.deleted_at IS NULL
     AND pr.min_stock_qty > 0 AND pr.stock_base_qty <= pr.min_stock_qty) AS low_stock_count,
  (SELECT MAX(sb.received_at) FROM sync_batches sb WHERE sb.branch_id = b.id) AS last_sync_at
FROM branches b WHERE b.deleted_at IS NULL;

CREATE VIEW v_inter_branch_variance AS
SELECT t.id AS transfer_id, t.transfer_no, i.product_id, i.unit_name,
       i.qty_sent_base, i.qty_received_base,
       (i.qty_received_base - i.qty_sent_base) AS variance_base
FROM inter_branch_transfers t JOIN inter_branch_transfer_items i ON i.transfer_id = t.id;

-- قيود غير متوازنة أو غير مكتملة (للفحص الدوري)
CREATE VIEW v_unbalanced_journal_entries AS
SELECT e.id AS journal_entry_id, e.entry_no,
  ROUND(COALESCE(SUM(l.dr_amount),0),2) AS total_dr,
  ROUND(COALESCE(SUM(l.cr_amount),0),2) AS total_cr
FROM journal_entries e LEFT JOIN journal_lines l ON l.journal_entry_id = e.id
WHERE e.is_posted = 1
GROUP BY e.id, e.entry_no
HAVING ROUND(COALESCE(SUM(l.dr_amount),0),2) <> ROUND(COALESCE(SUM(l.cr_amount),0),2);

-- مواضع انكسار سلسلة الرقابة (التحقق من محتوى SHA-256 يتم في AuditService)
CREATE VIEW v_audit_chain_breaks AS
SELECT a.seq, a.id, 'prev_hash لا يطابق السجل السابق' AS problem
FROM audit_logs a
WHERE a.prev_hash IS NOT COALESCE(
  (SELECT b.row_hash FROM audit_logs b WHERE b.seq < a.seq ORDER BY b.seq DESC LIMIT 1),
  '0000000000000000000000000000000000000000000000000000000000000000');

-- =====================================================================
-- 13) المشغّلات (Triggers) التي تعوّض ميزات PostgreSQL غير المتوفرة في SQLite
-- =====================================================================

-- القيد المزدوج المخفي: التحقق من التوازن عند الترحيل، ثم قفل السطور
CREATE TRIGGER trg_je_balance_on_post
BEFORE UPDATE OF is_posted ON journal_entries
WHEN NEW.is_posted = 1 AND OLD.is_posted = 0
BEGIN
  SELECT RAISE(ABORT, 'قيد غير متوازن أو بلا سطور')
  WHERE (SELECT COUNT(*) FROM journal_lines WHERE journal_entry_id = NEW.id) < 2
     OR ROUND((SELECT COALESCE(SUM(dr_amount),0) FROM journal_lines WHERE journal_entry_id = NEW.id),2)
     <> ROUND((SELECT COALESCE(SUM(cr_amount),0) FROM journal_lines WHERE journal_entry_id = NEW.id),2);
END;

CREATE TRIGGER trg_je_no_unpost
BEFORE UPDATE OF is_posted ON journal_entries
WHEN OLD.is_posted = 1 AND NEW.is_posted = 0
BEGIN SELECT RAISE(ABORT, 'لا يمكن إلغاء ترحيل قيد مرحَّل'); END;

CREATE TRIGGER trg_je_no_delete_posted
BEFORE DELETE ON journal_entries WHEN OLD.is_posted = 1
BEGIN SELECT RAISE(ABORT, 'لا يمكن حذف قيد مرحَّل'); END;

CREATE TRIGGER trg_jl_locked_insert
BEFORE INSERT ON journal_lines
WHEN (SELECT is_posted FROM journal_entries WHERE id = NEW.journal_entry_id) = 1
BEGIN SELECT RAISE(ABORT, 'القيد مرحَّل: لا يمكن إضافة سطور'); END;

CREATE TRIGGER trg_jl_locked_update
BEFORE UPDATE ON journal_lines
WHEN (SELECT is_posted FROM journal_entries WHERE id = OLD.journal_entry_id) = 1
BEGIN SELECT RAISE(ABORT, 'القيد مرحَّل: لا يمكن تعديل السطور'); END;

CREATE TRIGGER trg_jl_locked_delete
BEFORE DELETE ON journal_lines
WHEN (SELECT is_posted FROM journal_entries WHERE id = OLD.journal_entry_id) = 1
BEGIN SELECT RAISE(ABORT, 'القيد مرحَّل: لا يمكن حذف السطور'); END;

-- سجل الرقابة: ربط السلسلة + منع التعديل والحذف
CREATE TRIGGER trg_audit_chain_link
BEFORE INSERT ON audit_logs
BEGIN
  SELECT RAISE(ABORT, 'prev_hash لا يطابق آخر سجل في سلسلة الرقابة')
  WHERE NEW.prev_hash IS NOT COALESCE(
    (SELECT row_hash FROM audit_logs ORDER BY seq DESC LIMIT 1),
    '0000000000000000000000000000000000000000000000000000000000000000');
END;
CREATE TRIGGER trg_audit_no_update BEFORE UPDATE ON audit_logs
BEGIN SELECT RAISE(ABORT, 'سجل الرقابة غير قابل للتعديل'); END;
CREATE TRIGGER trg_audit_no_delete BEFORE DELETE ON audit_logs
BEGIN SELECT RAISE(ABORT, 'سجل الرقابة غير قابل للحذف'); END;

-- قفل نظام الشراكة بعد إنشاء العقد
CREATE TRIGGER trg_partner_mode_immutable
BEFORE UPDATE OF profit_mode ON partner_contracts
WHEN NEW.profit_mode <> OLD.profit_mode
BEGIN SELECT RAISE(ABORT, 'لا يمكن تغيير نظام الشراكة بعد إنشاء العقد (القفل مفعّل)'); END;

-- الكتالوج المركزي المحلي: حماية المراجع ومنع تراجع الإصدار
CREATE TRIGGER trg_catalog_cache_protect_delete
BEFORE DELETE ON catalog_cache
WHEN EXISTS (SELECT 1 FROM products WHERE catalog_uuid = OLD.catalog_uuid AND deleted_at IS NULL)
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER trg_catalog_cache_no_version_regress
BEFORE UPDATE ON catalog_cache
WHEN NEW.catalog_version < OLD.catalog_version
BEGIN SELECT RAISE(IGNORE); END;

-- الأصناف المنسوخة من الكتالوج المركزي تبدأ بمخزون صفري
CREATE TRIGGER trg_product_from_catalog_zero_stock
BEFORE INSERT ON products
WHEN NEW.catalog_uuid IS NOT NULL AND NEW.stock_base_qty <> 0
BEGIN SELECT RAISE(ABORT, 'صنف من الكتالوج المركزي يجب أن يبدأ بمخزون صفري'); END;


-- مشغّلات تحديث updated_at تلقائياً
CREATE TRIGGER trg_branches_updated_at AFTER UPDATE ON branches
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE branches SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_roles_updated_at AFTER UPDATE ON roles
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE roles SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_users_updated_at AFTER UPDATE ON users
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE users SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_devices_updated_at AFTER UPDATE ON devices
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE devices SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_feature_flags_updated_at AFTER UPDATE ON feature_flags
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE feature_flags SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_system_settings_updated_at AFTER UPDATE ON system_settings
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE system_settings SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_central_reference_catalog_updated_at AFTER UPDATE ON central_reference_catalog
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE central_reference_catalog SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_product_categories_updated_at AFTER UPDATE ON product_categories
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE product_categories SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_products_updated_at AFTER UPDATE ON products
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE products SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_product_units_barcodes_updated_at AFTER UPDATE ON product_units_barcodes
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE product_units_barcodes SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_chart_of_accounts_updated_at AFTER UPDATE ON chart_of_accounts
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE chart_of_accounts SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_cash_accounts_updated_at AFTER UPDATE ON cash_accounts
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE cash_accounts SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_parties_updated_at AFTER UPDATE ON parties
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE parties SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_employees_updated_at AFTER UPDATE ON employees
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE employees SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_shifts_updated_at AFTER UPDATE ON shifts
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE shifts SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_promotions_updated_at AFTER UPDATE ON promotions
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE promotions SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_sales_invoices_updated_at AFTER UPDATE ON sales_invoices
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE sales_invoices SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_vouchers_updated_at AFTER UPDATE ON vouchers
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE vouchers SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_warehouses_updated_at AFTER UPDATE ON warehouses
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE warehouses SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_storage_locations_updated_at AFTER UPDATE ON storage_locations
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE storage_locations SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_purchase_invoices_updated_at AFTER UPDATE ON purchase_invoices
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE purchase_invoices SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_stock_batches_updated_at AFTER UPDATE ON stock_batches
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE stock_batches SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_stocktakes_updated_at AFTER UPDATE ON stocktakes
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE stocktakes SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_purchase_orders_updated_at AFTER UPDATE ON purchase_orders
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE purchase_orders SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_partners_updated_at AFTER UPDATE ON partners
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE partners SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_partner_contracts_updated_at AFTER UPDATE ON partner_contracts
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE partner_contracts SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_inter_branch_transfers_updated_at AFTER UPDATE ON inter_branch_transfers
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE inter_branch_transfers SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_tenant_licenses_updated_at AFTER UPDATE ON tenant_licenses
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE tenant_licenses SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_loyalty_programs_updated_at AFTER UPDATE ON loyalty_programs
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE loyalty_programs SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_supplier_visit_schedules_updated_at AFTER UPDATE ON supplier_visit_schedules
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE supplier_visit_schedules SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_catalog_submissions_pending_updated_at AFTER UPDATE ON catalog_submissions_pending
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE catalog_submissions_pending SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_fiscal_periods_updated_at AFTER UPDATE ON fiscal_periods
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE fiscal_periods SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;
CREATE TRIGGER trg_catalog_sync_state_updated_at AFTER UPDATE ON catalog_sync_state
FOR EACH ROW WHEN NEW.updated_at = OLD.updated_at
BEGIN UPDATE catalog_sync_state SET updated_at = (strftime('%Y-%m-%dT%H:%M:%fZ','now')) WHERE rowid = NEW.rowid; END;

-- حارس الفترات المالية (PeriodGuard): يمنع الكتابة داخل فترة مغلقة
CREATE TRIGGER pg_sales_invoices_ins BEFORE INSERT ON sales_invoices
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.invoice_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_sales_invoices_upd BEFORE UPDATE ON sales_invoices
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.invoice_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)) OR EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.invoice_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_sales_invoices_del BEFORE DELETE ON sales_invoices
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.invoice_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)); END;
CREATE TRIGGER pg_purchase_invoices_ins BEFORE INSERT ON purchase_invoices
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.invoice_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_purchase_invoices_upd BEFORE UPDATE ON purchase_invoices
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.invoice_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)) OR EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.invoice_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_purchase_invoices_del BEFORE DELETE ON purchase_invoices
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.invoice_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)); END;
CREATE TRIGGER pg_vouchers_ins BEFORE INSERT ON vouchers
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.voucher_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_vouchers_upd BEFORE UPDATE ON vouchers
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.voucher_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)) OR EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.voucher_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_vouchers_del BEFORE DELETE ON vouchers
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.voucher_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)); END;
CREATE TRIGGER pg_expenses_ins BEFORE INSERT ON expenses
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.expense_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_expenses_upd BEFORE UPDATE ON expenses
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.expense_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)) OR EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.expense_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_expenses_del BEFORE DELETE ON expenses
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.expense_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)); END;
CREATE TRIGGER pg_stocktakes_ins BEFORE INSERT ON stocktakes
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.started_at) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_stocktakes_upd BEFORE UPDATE ON stocktakes
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.started_at) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)) OR EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.started_at) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_stocktakes_del BEFORE DELETE ON stocktakes
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.started_at) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)); END;
CREATE TRIGGER pg_profit_distributions_ins BEFORE INSERT ON profit_distributions
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.period_to) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_profit_distributions_upd BEFORE UPDATE ON profit_distributions
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.period_to) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)) OR EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.period_to) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_profit_distributions_del BEFORE DELETE ON profit_distributions
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.period_to) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)); END;
CREATE TRIGGER pg_journal_entries_ins BEFORE INSERT ON journal_entries
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.entry_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_journal_entries_upd BEFORE UPDATE ON journal_entries
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.entry_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)) OR EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(NEW.entry_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS NEW.branch_id)); END;
CREATE TRIGGER pg_journal_entries_del BEFORE DELETE ON journal_entries
BEGIN SELECT RAISE(ABORT, 'الفترة المالية مغلقة: لا يمكن الكتابة فيها') WHERE EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status = 'CLOSED' AND date(OLD.entry_date) BETWEEN fp.period_from AND fp.period_to AND (fp.branch_id IS NULL OR fp.branch_id IS OLD.branch_id)); END;

-- =====================================================================
-- بيانات التأسيس فقط (تثبيت نظيف: لا عملاء ولا موردين ولا أصناف ولا شركاء ولا حركات)
-- =====================================================================
INSERT INTO branches (code, name, governorate, is_main) VALUES ('BR01','الفرع الرئيسي','صنعاء',1);
INSERT INTO roles (code, name_ar) VALUES ('OWNER','المالك');
INSERT INTO roles (code, name_ar) VALUES ('MANAGER','مدير');
INSERT INTO roles (code, name_ar) VALUES ('ACCOUNTANT','محاسب');
INSERT INTO roles (code, name_ar) VALUES ('CASHIER','كاشير');
INSERT INTO roles (code, name_ar) VALUES ('STOREKEEPER','أمين مخزن');
INSERT INTO roles (code, name_ar) VALUES ('SUPERVISOR','مشرف');
INSERT INTO roles (code, name_ar) VALUES ('AUDITOR','مدقق / مراقب');
INSERT INTO role_permissions (role_id, permission_key) SELECT id, '*' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.view' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.cost.view' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'settings.manage' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'audit.view' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'period.close' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'backup.manage' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'catalog.import' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'catalog.central.adopt' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'branches.hub' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'license.manage' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'fx.manage' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'loyalty.manage' FROM roles WHERE code='OWNER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'pos.sell' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'catalog.manage' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.view' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.cost.view' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'settings.manage' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'backup.manage' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'catalog.import' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'catalog.central.adopt' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'branches.hub' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'fx.manage' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'loyalty.manage' FROM roles WHERE code='MANAGER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'ledger.manage' FROM roles WHERE code='ACCOUNTANT';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.view' FROM roles WHERE code='ACCOUNTANT';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.cost.view' FROM roles WHERE code='ACCOUNTANT';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'period.close' FROM roles WHERE code='ACCOUNTANT';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'audit.view' FROM roles WHERE code='ACCOUNTANT';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'fx.manage' FROM roles WHERE code='ACCOUNTANT';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'pos.sell' FROM roles WHERE code='CASHIER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'ledger.voucher.create' FROM roles WHERE code='CASHIER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'loyalty.redeem' FROM roles WHERE code='CASHIER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'inventory.manage' FROM roles WHERE code='STOREKEEPER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'purchases.manage' FROM roles WHERE code='STOREKEEPER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'catalog.central.adopt' FROM roles WHERE code='STOREKEEPER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.view' FROM roles WHERE code='STOREKEEPER';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'pos.sell' FROM roles WHERE code='SUPERVISOR';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'inventory.manage' FROM roles WHERE code='SUPERVISOR';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.view' FROM roles WHERE code='SUPERVISOR';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'loyalty.manage' FROM roles WHERE code='SUPERVISOR';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.view' FROM roles WHERE code='AUDITOR';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'reports.cost.view' FROM roles WHERE code='AUDITOR';
INSERT INTO role_permissions (role_id, permission_key) SELECT id, 'audit.view' FROM roles WHERE code='AUDITOR';
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1000','الأصول','ASSET',0);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1100','النقدية والمحافظ','ASSET',0);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1110','الصندوق الرئيسي','ASSET',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1120','درج الكاشير','ASSET',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1130','محفظة جوالي','ASSET',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1140','محفظة جيب','ASSET',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1150','محفظة فلوسك','ASSET',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1160','محفظة كريمي','ASSET',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1200','ذمم العملاء','ASSET',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('1300','المخزون','ASSET',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('2000','الخصوم','LIABILITY',0);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('2100','ذمم الموردين','LIABILITY',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('2200','رواتب مستحقة','LIABILITY',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('3000','حقوق الملكية','EQUITY',0);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('3100','رأس المال','EQUITY',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('3200','جاري الشركاء','EQUITY',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('3300','الأرباح المحتجزة','EQUITY',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('4000','الإيرادات','REVENUE',0);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('4100','إيرادات المبيعات','REVENUE',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('4200','مردودات المبيعات','REVENUE',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('5000','المصروفات','EXPENSE',0);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('5100','تكلفة البضاعة المباعة','EXPENSE',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('5200','مصروفات تشغيلية','EXPENSE',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('5300','رواتب وأجور','EXPENSE',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('5400','هالك وإعدام مخزون','EXPENSE',1);
INSERT INTO chart_of_accounts (code,name_ar,account_type,is_postable) VALUES ('5500','فروقات الجرد والصندوق','EXPENSE',1);
INSERT INTO currencies (code,name_ar,symbol) VALUES ('YER','ريال يمني','ر.ي');
INSERT INTO currencies (code,name_ar,symbol) VALUES ('SAR','ريال سعودي','ر.س');
INSERT INTO currencies (code,name_ar,symbol) VALUES ('USD','دولار أمريكي','$');
INSERT INTO cash_accounts (branch_id, account_id, code, name_ar, kind) SELECT (SELECT id FROM branches WHERE code='BR01'), id, 'MAIN_CASH', 'الصندوق الرئيسي', 'MAIN_CASH' FROM chart_of_accounts WHERE code='1110';
INSERT INTO cash_accounts (branch_id, account_id, code, name_ar, kind) SELECT (SELECT id FROM branches WHERE code='BR01'), id, 'DRAWER_1', 'درج الكاشير 1', 'DRAWER' FROM chart_of_accounts WHERE code='1120';
INSERT INTO cash_accounts (branch_id, account_id, code, name_ar, kind) SELECT (SELECT id FROM branches WHERE code='BR01'), id, 'JAWALI', 'محفظة جوالي', 'WALLET' FROM chart_of_accounts WHERE code='1130';
INSERT INTO cash_accounts (branch_id, account_id, code, name_ar, kind) SELECT (SELECT id FROM branches WHERE code='BR01'), id, 'JEEB', 'محفظة جيب', 'WALLET' FROM chart_of_accounts WHERE code='1140';
INSERT INTO cash_accounts (branch_id, account_id, code, name_ar, kind) SELECT (SELECT id FROM branches WHERE code='BR01'), id, 'FLOOSAK', 'محفظة فلوسك', 'WALLET' FROM chart_of_accounts WHERE code='1150';
INSERT INTO cash_accounts (branch_id, account_id, code, name_ar, kind) SELECT (SELECT id FROM branches WHERE code='BR01'), id, 'KURAIMI', 'محفظة كريمي', 'WALLET' FROM chart_of_accounts WHERE code='1160';
INSERT INTO expense_categories (name, account_id) SELECT 'إيجار', id FROM chart_of_accounts WHERE code='5200';
INSERT INTO expense_categories (name, account_id) SELECT 'كهرباء وماء', id FROM chart_of_accounts WHERE code='5200';
INSERT INTO expense_categories (name, account_id) SELECT 'نقل وتوصيل', id FROM chart_of_accounts WHERE code='5200';
INSERT INTO expense_categories (name, account_id) SELECT 'صيانة', id FROM chart_of_accounts WHERE code='5200';
INSERT INTO expense_categories (name, account_id) SELECT 'نثريات', id FROM chart_of_accounts WHERE code='5200';
INSERT INTO expense_categories (name, account_id) SELECT 'اتصالات وإنترنت', id FROM chart_of_accounts WHERE code='5200';
INSERT INTO warehouses (branch_id, code, name, is_sales_floor) SELECT id,'WH-MAIN','المخزن الرئيسي',0 FROM branches WHERE code='BR01';
INSERT INTO warehouses (branch_id, code, name, is_sales_floor) SELECT id,'WH-FLOOR','صالة البيع',1 FROM branches WHERE code='BR01';
INSERT INTO currency_exchange_rates (currency_code, rate_to_base) VALUES ('YER', 1.0);
INSERT INTO feature_flags (flag_key, is_enabled) VALUES ('pos.scale_barcode',1);
INSERT INTO feature_flags (flag_key, is_enabled) VALUES ('pos.wallet_payments',1);
INSERT INTO feature_flags (flag_key, is_enabled) VALUES ('inventory.auto_unpack',1);
INSERT INTO feature_flags (flag_key, is_enabled) VALUES ('reports.official_pdf',1);
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (1,'general.business_name','','STRING','GENERAL',0,'اسم السوبر ماركت');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (2,'general.base_currency','YER','STRING','GENERAL',1,'العملة الأساسية');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (3,'general.report_header_line1','الجمهورية اليمنية','STRING','GENERAL',0,'ترويسة التقرير 1');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (4,'general.report_header_line2','','STRING','GENERAL',0,'ترويسة التقرير 2');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (5,'general.report_header_line3','','STRING','GENERAL',0,'ترويسة التقرير 3');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (6,'general.timezone','Asia/Aden','STRING','GENERAL',0,'المنطقة الزمنية');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (7,'sales.show_cost_to_cashier','false','BOOL','SALES_POS',1,'إظهار التكلفة والربح للكاشير');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (8,'sales.default_price_mode','RETAIL','STRING','SALES_POS',0,'نمط التسعير الافتراضي');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (9,'sales.allow_credit_sales','true','BOOL','SALES_POS',0,'السماح بالبيع الآجل');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (10,'sales.enforce_credit_limit','true','BOOL','SALES_POS',1,'إلزام سقف الائتمان');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (11,'sales.max_discount_percent','10','NUMBER','SALES_POS',1,'أقصى خصم للكاشير %');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (12,'sales.manager_pin_above_discount','5','NUMBER','SALES_POS',1,'خصم يتطلب رمز المدير %');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (13,'sales.max_open_tabs','8','NUMBER','SALES_POS',0,'أقصى عدد فواتير مفتوحة');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (14,'sales.allow_negative_stock','false','BOOL','SALES_POS',1,'السماح بالبيع بالسالب');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (15,'scale.enabled','true','BOOL','PROMO_SCALE',0,'تفعيل الميزان الإلكتروني');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (16,'scale.barcode_prefixes','20,21','STRING','PROMO_SCALE',0,'بادئات باركود الميزان');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (17,'promo.enabled','true','BOOL','PROMO_SCALE',0,'تفعيل العروض والسلال');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (18,'promo.allow_stacking','false','BOOL','PROMO_SCALE',1,'السماح بتراكم العروض');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (19,'inventory.expiry_warning_days','90','NUMBER','INVENTORY_FEFO',0,'أيام تحذير الصلاحية');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (20,'inventory.expiry_critical_days','30','NUMBER','INVENTORY_FEFO',0,'أيام الصلاحية الحرجة');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (21,'inventory.auto_unpack','true','BOOL','INVENTORY_FEFO',0,'فك الكرتون التلقائي');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (22,'inventory.fefo_enforced','true','BOOL','INVENTORY_FEFO',1,'إلزام الأقرب انتهاءً أولاً');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (23,'inventory.blind_stocktake','true','BOOL','INVENTORY_FEFO',1,'الجرد الأعمى');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (24,'inventory.low_stock_alerts','true','BOOL','INVENTORY_FEFO',0,'تنبيهات النواقص');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (25,'accounting.pin_voucher_above','0','NUMBER','ACCOUNTING_PARTNERS',1,'سندات تتطلب رمز المدير فوق مبلغ');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (26,'accounting.aging_buckets_days','30,60,90','STRING','ACCOUNTING_PARTNERS',0,'شرائح أعمار الديون');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (27,'accounting.partner_distribution_mode','percentage','STRING','ACCOUNTING_PARTNERS',1,'نظام توزيع الأرباح: shares | percentage');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (28,'accounting.fiscal_year_start_month','1','NUMBER','ACCOUNTING_PARTNERS',1,'شهر بداية السنة المالية');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (29,'accounting.expense_budget_enforce','false','BOOL','ACCOUNTING_PARTNERS',0,'إلزام سقف ميزانية المصروفات');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (30,'accounting.wallet_receipt_min_length','6','NUMBER','ACCOUNTING_PARTNERS',1,'أدنى طول لرقم إشعار المحفظة');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (31,'print.paper_size','A4','STRING','PRINT_BACKUP_SYNC',0,'حجم ورق التقارير');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (32,'print.thermal_width_mm','80','NUMBER','PRINT_BACKUP_SYNC',0,'عرض الإيصال الحراري 58/80');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (33,'backup.auto_enabled','true','BOOL','PRINT_BACKUP_SYNC',0,'نسخ احتياطي تلقائي');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (34,'backup.retention_days','30','NUMBER','PRINT_BACKUP_SYNC',0,'مدة الاحتفاظ بالنسخ');
INSERT INTO system_settings (setting_no,setting_key,setting_value,value_type,group_code,requires_manager_pin,description) VALUES (35,'sync.batch_interval_seconds','30','NUMBER','PRINT_BACKUP_SYNC',0,'فاصل المزامنة المجمعة');

-- =====================================================================
-- اختياري (نفّذه من التطبيق داخل try/catch؛ إذا فشل استخدم LIKE):
--   CREATE VIRTUAL TABLE catalog_cache_fts USING fts5(name_ar, name_en, brand, barcodes,
--       content='catalog_cache', content_rowid='rowid');
-- =====================================================================


-- =====================================================================
-- 14) إصلاحات سلامة البيانات: عضويات الفروع والجلسات والقيود والفترات
-- =====================================================================

-- المستخدم قد ينتمي إلى أكثر من فرع. branch_id في users يبقى للتوافق القديم فقط.
CREATE TABLE user_branch_memberships (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE CASCADE,
  membership_role_id TEXT REFERENCES roles(id),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  granted_by TEXT REFERENCES users(id),
  granted_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  revoked_at TEXT,
  UNIQUE(user_id, branch_id),
  CHECK ((is_active=1 AND revoked_at IS NULL) OR is_active=0)
);
CREATE INDEX idx_ubm_branch_active ON user_branch_memberships(branch_id,is_active,user_id);
CREATE TRIGGER trg_user_default_branch_membership_ins AFTER INSERT ON users
WHEN NEW.branch_id IS NOT NULL
BEGIN
  INSERT OR IGNORE INTO user_branch_memberships(user_id,branch_id,membership_role_id)
  VALUES(NEW.id,NEW.branch_id,NEW.role_id);
END;
CREATE TRIGGER trg_user_default_branch_membership_upd AFTER UPDATE OF branch_id,role_id ON users
WHEN NEW.branch_id IS NOT NULL
BEGIN
  INSERT OR IGNORE INTO user_branch_memberships(user_id,branch_id,membership_role_id)
  VALUES(NEW.id,NEW.branch_id,NEW.role_id);
END;

INSERT OR IGNORE INTO user_branch_memberships(user_id,branch_id,membership_role_id)
SELECT id, branch_id, role_id FROM users WHERE branch_id IS NOT NULL;

-- هذه الجلسة مرجع حالة محلي للتطبيق وليست بديلاً عن تفويض الخادم.
CREATE TABLE active_branch_sessions (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  branch_id TEXT NOT NULL REFERENCES branches(id),
  device_id TEXT REFERENCES devices(id),
  started_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  last_seen_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  ended_at TEXT,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
  CHECK ((is_active=1 AND ended_at IS NULL) OR is_active=0)
);
CREATE UNIQUE INDEX uq_active_branch_session_per_user ON active_branch_sessions(user_id) WHERE is_active=1;
CREATE INDEX idx_active_session_branch ON active_branch_sessions(branch_id,is_active);
CREATE TRIGGER trg_session_requires_membership_ins BEFORE INSERT ON active_branch_sessions
WHEN NEW.is_active=1
BEGIN
  SELECT RAISE(ABORT,'لا توجد عضوية فعالة لهذا المستخدم في الفرع')
  WHERE NOT EXISTS (SELECT 1 FROM user_branch_memberships m JOIN users u ON u.id=m.user_id JOIN branches b ON b.id=m.branch_id
    WHERE m.user_id=NEW.user_id AND m.branch_id=NEW.branch_id AND m.is_active=1 AND u.is_active=1 AND u.deleted_at IS NULL AND b.is_active=1 AND b.deleted_at IS NULL);
END;
CREATE TRIGGER trg_session_requires_membership_upd BEFORE UPDATE OF user_id,branch_id,is_active ON active_branch_sessions
WHEN NEW.is_active=1
BEGIN
  SELECT RAISE(ABORT,'لا توجد عضوية فعالة لهذا المستخدم في الفرع')
  WHERE NOT EXISTS (SELECT 1 FROM user_branch_memberships m JOIN users u ON u.id=m.user_id JOIN branches b ON b.id=m.branch_id
    WHERE m.user_id=NEW.user_id AND m.branch_id=NEW.branch_id AND m.is_active=1 AND u.is_active=1 AND u.deleted_at IS NULL AND b.is_active=1 AND b.deleted_at IS NULL);
END;
CREATE TRIGGER trg_membership_revoke_ends_sessions AFTER UPDATE OF is_active ON user_branch_memberships
WHEN NEW.is_active=0 AND OLD.is_active=1
BEGIN
  UPDATE active_branch_sessions SET is_active=0, ended_at=strftime('%Y-%m-%dT%H:%M:%fZ','now')
  WHERE user_id=NEW.user_id AND branch_id=NEW.branch_id AND is_active=1;
END;

-- إصلاح نقل سطر من قيد مرحّل إلى قيد آخر: افحص OLD وNEW.
DROP TRIGGER IF EXISTS trg_jl_locked_update;
CREATE TRIGGER trg_jl_locked_update BEFORE UPDATE ON journal_lines
WHEN EXISTS (SELECT 1 FROM journal_entries e WHERE e.id=OLD.journal_entry_id AND e.is_posted=1)
  OR EXISTS (SELECT 1 FROM journal_entries e WHERE e.id=NEW.journal_entry_id AND e.is_posted=1)
BEGIN SELECT RAISE(ABORT,'لا يمكن تعديل سطر مرتبط بقيد مرحّل'); END;
DROP TRIGGER IF EXISTS trg_jl_locked_delete;
CREATE TRIGGER trg_jl_locked_delete BEFORE DELETE ON journal_lines
WHEN EXISTS (SELECT 1 FROM journal_entries e WHERE e.id=OLD.journal_entry_id AND e.is_posted=1)
BEGIN SELECT RAISE(ABORT,'لا يمكن حذف سطر مرتبط بقيد مرحّل'); END;
DROP TRIGGER IF EXISTS trg_jl_locked_insert;
CREATE TRIGGER trg_jl_locked_insert BEFORE INSERT ON journal_lines
WHEN EXISTS (SELECT 1 FROM journal_entries WHERE id=NEW.journal_entry_id AND is_posted=1)
BEGIN SELECT RAISE(ABORT,'القيد مرحّل: لا يمكن إضافة سطور'); END;
CREATE TRIGGER trg_je_no_update_posted BEFORE UPDATE ON journal_entries
WHEN OLD.is_posted=1 AND (
  NEW.branch_id IS NOT OLD.branch_id OR NEW.entry_date IS NOT OLD.entry_date OR
  NEW.source_type IS NOT OLD.source_type OR NEW.source_id IS NOT OLD.source_id OR
  NEW.description IS NOT OLD.description OR NEW.is_posted<>OLD.is_posted)
BEGIN SELECT RAISE(ABORT,'لا يمكن تعديل بيانات قيد مرحّل'); END;

-- منع ربط مستندات تشغيلية بأطراف/مخازن/صناديق/ورديات من فرع آخر.
CREATE TRIGGER trg_sales_branch_integrity_ins BEFORE INSERT ON sales_invoices
BEGIN
 SELECT RAISE(ABORT,'الطرف لا يتبع فرع الفاتورة') WHERE NEW.party_id IS NOT NULL AND EXISTS
  (SELECT 1 FROM parties p WHERE p.id=NEW.party_id AND p.branch_id IS NOT NULL AND p.branch_id<>NEW.branch_id);
 SELECT RAISE(ABORT,'الوردية لا تتبع فرع الفاتورة') WHERE NEW.shift_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM shifts s WHERE s.id=NEW.shift_id AND s.branch_id=NEW.branch_id);
 SELECT RAISE(ABORT,'الكاشير لا يملك عضوية فعالة في الفرع') WHERE NEW.cashier_user_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM user_branch_memberships m WHERE m.user_id=NEW.cashier_user_id AND m.branch_id=NEW.branch_id AND m.is_active=1);
END;
CREATE TRIGGER trg_sales_branch_integrity_upd BEFORE UPDATE OF branch_id,party_id,shift_id,cashier_user_id ON sales_invoices
BEGIN
 SELECT RAISE(ABORT,'الطرف لا يتبع فرع الفاتورة') WHERE NEW.party_id IS NOT NULL AND EXISTS
  (SELECT 1 FROM parties p WHERE p.id=NEW.party_id AND p.branch_id IS NOT NULL AND p.branch_id<>NEW.branch_id);
 SELECT RAISE(ABORT,'الوردية لا تتبع فرع الفاتورة') WHERE NEW.shift_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM shifts s WHERE s.id=NEW.shift_id AND s.branch_id=NEW.branch_id);
 SELECT RAISE(ABORT,'الكاشير لا يملك عضوية فعالة في الفرع') WHERE NEW.cashier_user_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM user_branch_memberships m WHERE m.user_id=NEW.cashier_user_id AND m.branch_id=NEW.branch_id AND m.is_active=1);
END;
CREATE TRIGGER trg_purchase_branch_integrity_ins BEFORE INSERT ON purchase_invoices
BEGIN
 SELECT RAISE(ABORT,'المورد لا يتبع فرع الفاتورة') WHERE EXISTS
  (SELECT 1 FROM parties p WHERE p.id=NEW.party_id AND p.branch_id IS NOT NULL AND p.branch_id<>NEW.branch_id);
 SELECT RAISE(ABORT,'المخزن لا يتبع فرع الفاتورة') WHERE NEW.warehouse_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM warehouses w WHERE w.id=NEW.warehouse_id AND w.branch_id=NEW.branch_id);
 SELECT RAISE(ABORT,'الصندوق لا يتبع فرع الفاتورة') WHERE NEW.cash_account_id IS NOT NULL AND EXISTS
  (SELECT 1 FROM cash_accounts c WHERE c.id=NEW.cash_account_id AND c.branch_id IS NOT NULL AND c.branch_id<>NEW.branch_id);
END;
CREATE TRIGGER trg_voucher_branch_integrity_ins BEFORE INSERT ON vouchers
BEGIN
 SELECT RAISE(ABORT,'الطرف لا يتبع فرع السند') WHERE EXISTS
  (SELECT 1 FROM parties p WHERE p.id=NEW.party_id AND p.branch_id IS NOT NULL AND p.branch_id<>NEW.branch_id);
 SELECT RAISE(ABORT,'الصندوق لا يتبع فرع السند') WHERE NEW.cash_account_id IS NOT NULL AND EXISTS
  (SELECT 1 FROM cash_accounts c WHERE c.id=NEW.cash_account_id AND c.branch_id IS NOT NULL AND c.branch_id<>NEW.branch_id);
END;
CREATE TRIGGER trg_expense_branch_integrity_ins BEFORE INSERT ON expenses
BEGIN
 SELECT RAISE(ABORT,'الصندوق لا يتبع فرع المصروف') WHERE NOT EXISTS
  (SELECT 1 FROM cash_accounts c WHERE c.id=NEW.cash_account_id AND (c.branch_id IS NULL OR c.branch_id=NEW.branch_id));
 SELECT RAISE(ABORT,'الوردية لا تتبع فرع المصروف') WHERE NEW.shift_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM shifts s WHERE s.id=NEW.shift_id AND s.branch_id=NEW.branch_id);
END;

-- حارس الفترات للدفتر والسطور التابعة للقيد؛ لا يكفي حراسة رؤوس المستندات فقط.
CREATE TRIGGER pg_lah_ledger_ins BEFORE INSERT ON lah_alayh_ledger
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: دفتر الطرف') WHERE EXISTS
  (SELECT 1 FROM fiscal_periods fp JOIN parties p ON p.id=NEW.party_id
   WHERE fp.status='CLOSED' AND date(NEW.entry_date) BETWEEN fp.period_from AND fp.period_to
    AND (fp.branch_id IS NULL OR fp.branch_id IS p.branch_id));
END;
CREATE TRIGGER pg_lah_ledger_upd BEFORE UPDATE ON lah_alayh_ledger
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: دفتر الطرف') WHERE EXISTS
  (SELECT 1 FROM fiscal_periods fp JOIN parties p ON p.id=OLD.party_id
   WHERE fp.status='CLOSED' AND date(OLD.entry_date) BETWEEN fp.period_from AND fp.period_to
    AND (fp.branch_id IS NULL OR fp.branch_id IS p.branch_id)) OR EXISTS
  (SELECT 1 FROM fiscal_periods fp JOIN parties p ON p.id=NEW.party_id
   WHERE fp.status='CLOSED' AND date(NEW.entry_date) BETWEEN fp.period_from AND fp.period_to
    AND (fp.branch_id IS NULL OR fp.branch_id IS p.branch_id));
END;
CREATE TRIGGER pg_lah_ledger_del BEFORE DELETE ON lah_alayh_ledger
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: دفتر الطرف') WHERE EXISTS
  (SELECT 1 FROM fiscal_periods fp JOIN parties p ON p.id=OLD.party_id
   WHERE fp.status='CLOSED' AND date(OLD.entry_date) BETWEEN fp.period_from AND fp.period_to
    AND (fp.branch_id IS NULL OR fp.branch_id IS p.branch_id));
END;
CREATE TRIGGER pg_journal_lines_ins BEFORE INSERT ON journal_lines
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: سطور القيد') WHERE EXISTS
  (SELECT 1 FROM journal_entries e JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=e.branch_id)
   WHERE e.id=NEW.journal_entry_id AND fp.status='CLOSED' AND date(e.entry_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_journal_lines_upd BEFORE UPDATE ON journal_lines
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: سطور القيد') WHERE EXISTS
  (SELECT 1 FROM journal_entries e JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=e.branch_id)
   WHERE e.id IN (OLD.journal_entry_id,NEW.journal_entry_id) AND fp.status='CLOSED' AND date(e.entry_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_journal_lines_del BEFORE DELETE ON journal_lines
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: سطور القيد') WHERE EXISTS
  (SELECT 1 FROM journal_entries e JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=e.branch_id)
   WHERE e.id=OLD.journal_entry_id AND fp.status='CLOSED' AND date(e.entry_date) BETWEEN fp.period_from AND fp.period_to);
END;

-- امتداد عزل الفروع إلى تفاصيل الفواتير والدفعات والمخزون.
CREATE TRIGGER trg_sales_item_product_branch_ins BEFORE INSERT ON sales_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الصنف لا يتبع فرع الفاتورة') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si JOIN products p ON p.id=NEW.product_id
   WHERE si.id=NEW.invoice_id AND p.branch_id IS NOT NULL AND p.branch_id<>si.branch_id);
END;
CREATE TRIGGER trg_sales_item_product_branch_upd BEFORE UPDATE OF invoice_id,product_id ON sales_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الصنف لا يتبع فرع الفاتورة') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si JOIN products p ON p.id=NEW.product_id
   WHERE si.id=NEW.invoice_id AND p.branch_id IS NOT NULL AND p.branch_id<>si.branch_id);
END;
CREATE TRIGGER trg_purchase_item_product_branch_ins BEFORE INSERT ON purchase_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الصنف لا يتبع فرع فاتورة الشراء') WHERE EXISTS
  (SELECT 1 FROM purchase_invoices pi JOIN products p ON p.id=NEW.product_id
   WHERE pi.id=NEW.invoice_id AND p.branch_id IS NOT NULL AND p.branch_id<>pi.branch_id);
END;
CREATE TRIGGER trg_purchase_item_product_branch_upd BEFORE UPDATE OF invoice_id,product_id ON purchase_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الصنف لا يتبع فرع فاتورة الشراء') WHERE EXISTS
  (SELECT 1 FROM purchase_invoices pi JOIN products p ON p.id=NEW.product_id
   WHERE pi.id=NEW.invoice_id AND p.branch_id IS NOT NULL AND p.branch_id<>pi.branch_id);
END;
CREATE TRIGGER trg_stock_batch_branch_ins BEFORE INSERT ON stock_batches
BEGIN
 SELECT RAISE(ABORT,'الصنف والمخزن لا يتبعان الفرع نفسه') WHERE EXISTS
  (SELECT 1 FROM products p JOIN warehouses w ON w.id=NEW.warehouse_id
   WHERE p.id=NEW.product_id AND p.branch_id IS NOT NULL AND p.branch_id<>w.branch_id);
 SELECT RAISE(ABORT,'موقع التخزين لا يتبع المخزن المحدد') WHERE NEW.location_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM storage_locations sl WHERE sl.id=NEW.location_id AND sl.warehouse_id=NEW.warehouse_id);
END;
CREATE TRIGGER trg_stock_batch_branch_upd BEFORE UPDATE OF product_id,warehouse_id,location_id ON stock_batches
BEGIN
 SELECT RAISE(ABORT,'الصنف والمخزن لا يتبعان الفرع نفسه') WHERE EXISTS
  (SELECT 1 FROM products p JOIN warehouses w ON w.id=NEW.warehouse_id
   WHERE p.id=NEW.product_id AND p.branch_id IS NOT NULL AND p.branch_id<>w.branch_id);
 SELECT RAISE(ABORT,'موقع التخزين لا يتبع المخزن المحدد') WHERE NEW.location_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM storage_locations sl WHERE sl.id=NEW.location_id AND sl.warehouse_id=NEW.warehouse_id);
END;
CREATE TRIGGER trg_stock_movement_branch_ins BEFORE INSERT ON stock_movements
BEGIN
 SELECT RAISE(ABORT,'الصنف والمخزن لا يتبعان الفرع نفسه') WHERE NEW.warehouse_id IS NOT NULL AND EXISTS
  (SELECT 1 FROM products p JOIN warehouses w ON w.id=NEW.warehouse_id
   WHERE p.id=NEW.product_id AND p.branch_id IS NOT NULL AND p.branch_id<>w.branch_id);
 SELECT RAISE(ABORT,'دفعة المخزون لا تطابق الصنف والمخزن') WHERE NEW.batch_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM stock_batches sb WHERE sb.id=NEW.batch_id AND sb.product_id=NEW.product_id
    AND (NEW.warehouse_id IS NULL OR sb.warehouse_id=NEW.warehouse_id));
END;
CREATE TRIGGER trg_stock_movement_branch_upd BEFORE UPDATE OF product_id,warehouse_id,batch_id ON stock_movements
BEGIN
 SELECT RAISE(ABORT,'الصنف والمخزن لا يتبعان الفرع نفسه') WHERE NEW.warehouse_id IS NOT NULL AND EXISTS
  (SELECT 1 FROM products p JOIN warehouses w ON w.id=NEW.warehouse_id
   WHERE p.id=NEW.product_id AND p.branch_id IS NOT NULL AND p.branch_id<>w.branch_id);
 SELECT RAISE(ABORT,'دفعة المخزون لا تطابق الصنف والمخزن') WHERE NEW.batch_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM stock_batches sb WHERE sb.id=NEW.batch_id AND sb.product_id=NEW.product_id
    AND (NEW.warehouse_id IS NULL OR sb.warehouse_id=NEW.warehouse_id));
END;

-- لا تسمح بتغيير تفاصيل حركة مستند داخل فترة مالية مغلقة.
CREATE TRIGGER pg_sales_items_ins BEFORE INSERT ON sales_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: تفاصيل المبيعات') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=si.branch_id)
   WHERE si.id=NEW.invoice_id AND fp.status='CLOSED' AND date(si.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_sales_items_upd BEFORE UPDATE ON sales_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: تفاصيل المبيعات') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=si.branch_id)
   WHERE si.id IN (OLD.invoice_id,NEW.invoice_id) AND fp.status='CLOSED' AND date(si.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_sales_items_del BEFORE DELETE ON sales_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: تفاصيل المبيعات') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=si.branch_id)
   WHERE si.id=OLD.invoice_id AND fp.status='CLOSED' AND date(si.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_sales_payments_ins BEFORE INSERT ON sales_payments
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: دفعات المبيعات') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=si.branch_id)
   WHERE si.id=NEW.invoice_id AND fp.status='CLOSED' AND date(si.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_sales_payments_upd BEFORE UPDATE ON sales_payments
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: دفعات المبيعات') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=si.branch_id)
   WHERE si.id IN (OLD.invoice_id,NEW.invoice_id) AND fp.status='CLOSED' AND date(si.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_sales_payments_del BEFORE DELETE ON sales_payments
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: دفعات المبيعات') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=si.branch_id)
   WHERE si.id=OLD.invoice_id AND fp.status='CLOSED' AND date(si.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_purchase_items_ins BEFORE INSERT ON purchase_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: تفاصيل المشتريات') WHERE EXISTS
  (SELECT 1 FROM purchase_invoices pi JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=pi.branch_id)
   WHERE pi.id=NEW.invoice_id AND fp.status='CLOSED' AND date(pi.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_purchase_items_upd BEFORE UPDATE ON purchase_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: تفاصيل المشتريات') WHERE EXISTS
  (SELECT 1 FROM purchase_invoices pi JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=pi.branch_id)
   WHERE pi.id IN (OLD.invoice_id,NEW.invoice_id) AND fp.status='CLOSED' AND date(pi.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;
CREATE TRIGGER pg_purchase_items_del BEFORE DELETE ON purchase_invoice_items
BEGIN
 SELECT RAISE(ABORT,'الفترة المالية مغلقة: تفاصيل المشتريات') WHERE EXISTS
  (SELECT 1 FROM purchase_invoices pi JOIN fiscal_periods fp ON (fp.branch_id IS NULL OR fp.branch_id=pi.branch_id)
   WHERE pi.id=OLD.invoice_id AND fp.status='CLOSED' AND date(pi.invoice_date) BETWEEN fp.period_from AND fp.period_to);
END;

-- منع تداخل الفترات لنفس الفرع أو الفترة العامة.
CREATE TRIGGER trg_fiscal_period_no_overlap_ins BEFORE INSERT ON fiscal_periods
WHEN EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.status='CLOSED'
 AND (fp.branch_id IS NEW.branch_id OR fp.branch_id IS NULL OR NEW.branch_id IS NULL)
 AND NEW.period_from<=fp.period_to AND NEW.period_to>=fp.period_from)
BEGIN SELECT RAISE(ABORT,'تتداخل الفترة المالية مع فترة مغلقة موجودة'); END;
CREATE TRIGGER trg_fiscal_period_no_overlap_upd BEFORE UPDATE OF branch_id,period_from,period_to,status ON fiscal_periods
WHEN NEW.status='CLOSED' AND EXISTS (SELECT 1 FROM fiscal_periods fp WHERE fp.id<>NEW.id AND fp.status='CLOSED'
 AND (fp.branch_id IS NEW.branch_id OR fp.branch_id IS NULL OR NEW.branch_id IS NULL)
 AND NEW.period_from<=fp.period_to AND NEW.period_to>=fp.period_from)
BEGIN SELECT RAISE(ABORT,'تتداخل الفترة المالية مع فترة مغلقة موجودة'); END;

-- العملات: لا تُجمع أرصدة مختلفة. تحويل العملة يجب أن يستخدم سعر الصرف الساري وقت الحركة
-- ويُحفظ سعر الصرف التاريخي في الحركة؛ لا تستبدله بسعر اليوم عند إعادة التقرير.
-- تحقق من تطابق عملة الفاتورة والمدفوعات وحساب التحصيل.
CREATE TRIGGER trg_sales_payment_currency_ins BEFORE INSERT ON sales_payments
BEGIN
 SELECT RAISE(ABORT,'عملة الدفعة لا تطابق عملة الفاتورة') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si WHERE si.id=NEW.invoice_id AND si.currency_code<>NEW.currency_code);
 SELECT RAISE(ABORT,'عملة الدفعة لا تطابق عملة الصندوق/المحفظة') WHERE EXISTS
  (SELECT 1 FROM cash_accounts ca WHERE ca.id=NEW.cash_account_id AND ca.currency_code<>NEW.currency_code);
END;
CREATE TRIGGER trg_sales_payment_currency_upd BEFORE UPDATE OF invoice_id,cash_account_id,currency_code ON sales_payments
BEGIN
 SELECT RAISE(ABORT,'عملة الدفعة لا تطابق عملة الفاتورة') WHERE EXISTS
  (SELECT 1 FROM sales_invoices si WHERE si.id=NEW.invoice_id AND si.currency_code<>NEW.currency_code);
 SELECT RAISE(ABORT,'عملة الدفعة لا تطابق عملة الصندوق/المحفظة') WHERE EXISTS
  (SELECT 1 FROM cash_accounts ca WHERE ca.id=NEW.cash_account_id AND ca.currency_code<>NEW.currency_code);
END;
CREATE TRIGGER trg_voucher_cash_currency_ins BEFORE INSERT ON vouchers
WHEN NEW.cash_account_id IS NOT NULL
BEGIN
 SELECT RAISE(ABORT,'عملة السند لا تطابق عملة الصندوق/المحفظة') WHERE EXISTS
  (SELECT 1 FROM cash_accounts ca WHERE ca.id=NEW.cash_account_id AND ca.currency_code<>NEW.currency_code);
END;
CREATE TRIGGER trg_expense_cash_currency_ins BEFORE INSERT ON expenses
BEGIN
 SELECT RAISE(ABORT,'عملة المصروف لا تطابق عملة الصندوق/المحفظة') WHERE EXISTS
  (SELECT 1 FROM cash_accounts ca WHERE ca.id=NEW.cash_account_id AND ca.currency_code<>NEW.currency_code);
END;

CREATE VIEW v_currency_rates_latest AS
SELECT r.currency_code,r.rate_to_base,r.effective_at
FROM currency_exchange_rates r
WHERE r.effective_at=(SELECT MAX(r2.effective_at) FROM currency_exchange_rates r2 WHERE r2.currency_code=r.currency_code);

-- تنبيه دقة مالية: REAL محفوظ للتوافق مع التطبيق الحالي. لا تُحوّل إلى INTEGER minor units
-- قبل ترحيل منسق لكل الأسعار والضرائب والعملات والـ API والتقارير.

PRAGMA user_version = 8;   -- إصدار المخطط = رقم إصدار المخطط
COMMIT;

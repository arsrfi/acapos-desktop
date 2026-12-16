import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Satu langkah migration. Versi saat ini: 1.
class DbMigration {
  const DbMigration(this.version, this.up);
  final int version;
  final Future<void> Function(DatabaseExecutor db) up;
}

final List<DbMigration> kMigrations = [
  DbMigration(1, (db) async {
    for (final sql in _schemaV1) {
      await db.execute(sql);
    }
  }),
];

Future<void> runMigrations(DatabaseExecutor db, int fromVersion, int toVersion) async {
  for (final m in kMigrations) {
    if (m.version > fromVersion && m.version <= toVersion) {
      await m.up(db);
    }
  }
}

/// Skema lengkap versi 1. Semua nominal INTEGER (sen), qty INTEGER (satuan dasar),
/// persentase INTEGER basis poin, tanggal ISO-8601 waktu Jakarta.
const List<String> _schemaV1 = [
  // ---------------------------------------------------------------- SYSTEM
  '''CREATE TABLE roles (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    description TEXT NOT NULL DEFAULT '',
    is_system INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE permissions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    group_name TEXT NOT NULL DEFAULT 'Umum'
  )''',
  '''CREATE TABLE role_permissions (
    role_id INTEGER NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    permission_id INTEGER NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
    PRIMARY KEY (role_id, permission_id)
  )''',
  '''CREATE TABLE users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT NOT NULL UNIQUE COLLATE NOCASE,
    password_hash TEXT NOT NULL,
    full_name TEXT NOT NULL DEFAULT '',
    role_id INTEGER NOT NULL REFERENCES roles(id),
    customer_id INTEGER,
    is_active INTEGER NOT NULL DEFAULT 1,
    must_change_password INTEGER NOT NULL DEFAULT 0,
    failed_attempts INTEGER NOT NULL DEFAULT 0,
    locked_until TEXT,
    last_login_at TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE user_permissions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    permission_id INTEGER NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
    effect TEXT NOT NULL CHECK(effect IN ('allow','deny')),
    UNIQUE(user_id, permission_id)
  )''',
  '''CREATE TABLE login_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER,
    username TEXT NOT NULL,
    success INTEGER NOT NULL,
    message TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE settings (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL DEFAULT '',
    group_name TEXT NOT NULL DEFAULT 'umum',
    updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE audit_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER,
    username TEXT NOT NULL DEFAULT 'system',
    action TEXT NOT NULL,
    module TEXT NOT NULL,
    reference TEXT NOT NULL DEFAULT '',
    before_value TEXT,
    after_value TEXT,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE number_sequences (
    prefix_key TEXT NOT NULL,
    period TEXT NOT NULL,
    last_number INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (prefix_key, period)
  )''',

  // ---------------------------------------------------------------- MASTER
  '''CREATE TABLE item_types (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE COLLATE NOCASE,
    name TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    stock_effect TEXT NOT NULL DEFAULT 'inventory' CHECK(stock_effect IN ('inventory','non_inventory','service','bundle')),
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE brands (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE COLLATE NOCASE,
    name TEXT NOT NULL,
    logo_path TEXT,
    description TEXT NOT NULL DEFAULT '',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE units (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE COLLATE NOCASE,
    name TEXT NOT NULL,
    symbol TEXT NOT NULL DEFAULT '',
    description TEXT NOT NULL DEFAULT '',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE items (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE COLLATE NOCASE,
    sku TEXT NOT NULL DEFAULT '',
    barcode TEXT,
    name TEXT NOT NULL,
    item_type_id INTEGER NOT NULL REFERENCES item_types(id),
    brand_id INTEGER REFERENCES brands(id),
    unit_id INTEGER NOT NULL REFERENCES units(id),
    model TEXT NOT NULL DEFAULT '',
    description TEXT NOT NULL DEFAULT '',
    image_path TEXT,
    buy_price INTEGER NOT NULL DEFAULT 0 CHECK(buy_price >= 0),
    sell_price INTEGER NOT NULL DEFAULT 0 CHECK(sell_price >= 0),
    wholesale_price INTEGER NOT NULL DEFAULT 0 CHECK(wholesale_price >= 0),
    special_price INTEGER NOT NULL DEFAULT 0 CHECK(special_price >= 0),
    min_stock INTEGER NOT NULL DEFAULT 0,
    max_stock INTEGER NOT NULL DEFAULT 0,
    location TEXT NOT NULL DEFAULT '',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
  )''',
  'CREATE INDEX idx_items_name ON items(name)',
  'CREATE INDEX idx_items_barcode ON items(barcode)',
  'CREATE INDEX idx_items_type ON items(item_type_id)',
  'CREATE INDEX idx_items_brand ON items(brand_id)',
  '''CREATE TABLE item_images (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
    path TEXT NOT NULL,
    is_primary INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE item_components (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
    component_item_id INTEGER NOT NULL REFERENCES items(id),
    qty INTEGER NOT NULL CHECK(qty > 0),
    UNIQUE(item_id, component_item_id)
  )''',
  '''CREATE TABLE unit_conversions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
    unit_id INTEGER NOT NULL REFERENCES units(id),
    conversion_qty INTEGER NOT NULL CHECK(conversion_qty > 0),
    sell_price INTEGER NOT NULL DEFAULT 0,
    UNIQUE(item_id, unit_id)
  )''',
  '''CREATE TABLE item_price_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
    field TEXT NOT NULL,
    old_value INTEGER NOT NULL,
    new_value INTEGER NOT NULL,
    user_id INTEGER,
    username TEXT NOT NULL DEFAULT '',
    changed_at TEXT NOT NULL
  )''',
  '''CREATE TABLE customers (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE COLLATE NOCASE,
    name TEXT NOT NULL,
    phone TEXT NOT NULL DEFAULT '',
    whatsapp TEXT NOT NULL DEFAULT '',
    email TEXT NOT NULL DEFAULT '',
    address TEXT NOT NULL DEFAULT '',
    city TEXT NOT NULL DEFAULT '',
    province TEXT NOT NULL DEFAULT '',
    postal_code TEXT NOT NULL DEFAULT '',
    npwp TEXT NOT NULL DEFAULT '',
    credit_limit INTEGER NOT NULL DEFAULT 0,
    receivable_balance INTEGER NOT NULL DEFAULT 0,
    notes TEXT NOT NULL DEFAULT '',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE suppliers (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE COLLATE NOCASE,
    name TEXT NOT NULL,
    contact_person TEXT NOT NULL DEFAULT '',
    phone TEXT NOT NULL DEFAULT '',
    whatsapp TEXT NOT NULL DEFAULT '',
    email TEXT NOT NULL DEFAULT '',
    address TEXT NOT NULL DEFAULT '',
    city TEXT NOT NULL DEFAULT '',
    province TEXT NOT NULL DEFAULT '',
    npwp TEXT NOT NULL DEFAULT '',
    payable_balance INTEGER NOT NULL DEFAULT 0,
    notes TEXT NOT NULL DEFAULT '',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
  )''',

  // ---------------------------------------------------------------- SALES
  '''CREATE TABLE sales (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    date TEXT NOT NULL,
    user_id INTEGER NOT NULL,
    cashier_name TEXT NOT NULL DEFAULT '',
    customer_id INTEGER REFERENCES customers(id),
    customer_name TEXT NOT NULL DEFAULT 'Pelanggan Umum',
    shift_id INTEGER,
    subtotal INTEGER NOT NULL DEFAULT 0,
    discount INTEGER NOT NULL DEFAULT 0,
    tax_rate INTEGER NOT NULL DEFAULT 0,
    tax INTEGER NOT NULL DEFAULT 0,
    extra_fee INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL DEFAULT 0,
    paid INTEGER NOT NULL DEFAULT 0,
    change INTEGER NOT NULL DEFAULT 0,
    due INTEGER NOT NULL DEFAULT 0,
    payment_summary TEXT NOT NULL DEFAULT '',
    notes TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'posted' CHECK(status IN ('posted','cancelled')),
    sale_order_id INTEGER,
    created_at TEXT NOT NULL,
    cancelled_at TEXT,
    cancelled_by INTEGER,
    cancel_reason TEXT
  )''',
  'CREATE INDEX idx_sales_date ON sales(date)',
  'CREATE INDEX idx_sales_customer ON sales(customer_id)',
  'CREATE INDEX idx_sales_status ON sales(status)',
  '''CREATE TABLE sales_details (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sale_id INTEGER NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
    item_id INTEGER NOT NULL REFERENCES items(id),
    item_code TEXT NOT NULL DEFAULT '',
    item_name TEXT NOT NULL,
    stock_effect TEXT NOT NULL DEFAULT 'inventory',
    unit_id INTEGER NOT NULL,
    unit_name TEXT NOT NULL DEFAULT '',
    qty INTEGER NOT NULL CHECK(qty > 0),
    conversion INTEGER NOT NULL DEFAULT 1,
    base_qty INTEGER NOT NULL DEFAULT 0,
    price INTEGER NOT NULL DEFAULT 0,
    subtotal INTEGER NOT NULL DEFAULT 0,
    discount INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL DEFAULT 0,
    cost_per_base INTEGER NOT NULL DEFAULT 0,
    cogs INTEGER NOT NULL DEFAULT 0,
    returned_qty INTEGER NOT NULL DEFAULT 0,
    notes TEXT NOT NULL DEFAULT '',
    sale_order_detail_id INTEGER
  )''',
  'CREATE INDEX idx_sales_details_sale ON sales_details(sale_id)',
  'CREATE INDEX idx_sales_details_item ON sales_details(item_id)',
  '''CREATE TABLE sale_line_components (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sale_detail_id INTEGER NOT NULL REFERENCES sales_details(id) ON DELETE CASCADE,
    component_item_id INTEGER NOT NULL,
    qty INTEGER NOT NULL DEFAULT 0,
    cost_per_base INTEGER NOT NULL DEFAULT 0
  )''',
  '''CREATE TABLE sales_payments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sale_id INTEGER NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
    method TEXT NOT NULL,
    account_code TEXT NOT NULL DEFAULT '1001',
    amount INTEGER NOT NULL CHECK(amount >= 0),
    reference TEXT NOT NULL DEFAULT '',
    is_initial INTEGER NOT NULL DEFAULT 1,
    paid_at TEXT NOT NULL,
    created_by INTEGER
  )''',
  'CREATE INDEX idx_sales_payments_sale ON sales_payments(sale_id)',
  '''CREATE TABLE sales_returns (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    sale_id INTEGER NOT NULL REFERENCES sales(id),
    customer_id INTEGER,
    date TEXT NOT NULL,
    total INTEGER NOT NULL DEFAULT 0,
    account_code TEXT NOT NULL DEFAULT '1001',
    note TEXT NOT NULL DEFAULT '',
    created_by INTEGER NOT NULL,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE sales_return_details (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    return_id INTEGER NOT NULL REFERENCES sales_returns(id) ON DELETE CASCADE,
    sale_detail_id INTEGER NOT NULL REFERENCES sales_details(id),
    item_id INTEGER NOT NULL,
    item_name TEXT NOT NULL,
    qty INTEGER NOT NULL CHECK(qty > 0),
    base_qty INTEGER NOT NULL DEFAULT 0,
    price INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL DEFAULT 0,
    cost_per_base INTEGER NOT NULL DEFAULT 0,
    cogs INTEGER NOT NULL DEFAULT 0
  )''',
  '''CREATE TABLE sales_orders (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    date TEXT NOT NULL,
    customer_id INTEGER REFERENCES customers(id),
    customer_name TEXT NOT NULL DEFAULT 'Pelanggan Umum',
    status TEXT NOT NULL DEFAULT 'draft',
    subtotal INTEGER NOT NULL DEFAULT 0,
    discount INTEGER NOT NULL DEFAULT 0,
    tax_rate INTEGER NOT NULL DEFAULT 0,
    tax INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL DEFAULT 0,
    delivery_date TEXT,
    notes TEXT NOT NULL DEFAULT '',
    created_by INTEGER,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE sales_order_details (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    order_id INTEGER NOT NULL REFERENCES sales_orders(id) ON DELETE CASCADE,
    item_id INTEGER NOT NULL REFERENCES items(id),
    item_name TEXT NOT NULL,
    unit_id INTEGER NOT NULL,
    unit_name TEXT NOT NULL DEFAULT '',
    qty INTEGER NOT NULL CHECK(qty > 0),
    fulfilled_qty INTEGER NOT NULL DEFAULT 0,
    conversion INTEGER NOT NULL DEFAULT 1,
    price INTEGER NOT NULL DEFAULT 0,
    discount INTEGER NOT NULL DEFAULT 0,
    subtotal INTEGER NOT NULL DEFAULT 0
  )''',
  '''CREATE TABLE customer_payments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    customer_id INTEGER NOT NULL REFERENCES customers(id),
    date TEXT NOT NULL,
    amount INTEGER NOT NULL CHECK(amount > 0),
    account_code TEXT NOT NULL DEFAULT '1001',
    note TEXT NOT NULL DEFAULT '',
    sale_id INTEGER,
    created_by INTEGER,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE held_sales (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    label TEXT NOT NULL DEFAULT '',
    payload TEXT NOT NULL,
    user_id INTEGER NOT NULL,
    created_at TEXT NOT NULL
  )''',

  // ---------------------------------------------------------------- PURCHASE
  '''CREATE TABLE purchases (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    date TEXT NOT NULL,
    supplier_id INTEGER REFERENCES suppliers(id),
    supplier_name TEXT NOT NULL DEFAULT 'Supplier Umum',
    user_id INTEGER NOT NULL,
    purchase_order_id INTEGER,
    payment_type TEXT NOT NULL DEFAULT 'cash' CHECK(payment_type IN ('cash','credit')),
    due_date TEXT,
    subtotal INTEGER NOT NULL DEFAULT 0,
    discount INTEGER NOT NULL DEFAULT 0,
    tax_rate INTEGER NOT NULL DEFAULT 0,
    tax INTEGER NOT NULL DEFAULT 0,
    extra_fee INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL DEFAULT 0,
    paid INTEGER NOT NULL DEFAULT 0,
    due INTEGER NOT NULL DEFAULT 0,
    payment_summary TEXT NOT NULL DEFAULT '',
    notes TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'posted' CHECK(status IN ('posted','cancelled')),
    created_at TEXT NOT NULL,
    cancelled_at TEXT,
    cancelled_by INTEGER,
    cancel_reason TEXT
  )''',
  'CREATE INDEX idx_purchases_date ON purchases(date)',
  'CREATE INDEX idx_purchases_supplier ON purchases(supplier_id)',
  '''CREATE TABLE purchase_details (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    purchase_id INTEGER NOT NULL REFERENCES purchases(id) ON DELETE CASCADE,
    item_id INTEGER NOT NULL REFERENCES items(id),
    item_code TEXT NOT NULL DEFAULT '',
    item_name TEXT NOT NULL,
    stock_effect TEXT NOT NULL DEFAULT 'inventory',
    unit_id INTEGER NOT NULL,
    unit_name TEXT NOT NULL DEFAULT '',
    qty INTEGER NOT NULL CHECK(qty > 0),
    received_qty INTEGER NOT NULL DEFAULT 0,
    conversion INTEGER NOT NULL DEFAULT 1,
    base_qty INTEGER NOT NULL DEFAULT 0,
    returned_qty INTEGER NOT NULL DEFAULT 0,
    price INTEGER NOT NULL DEFAULT 0,
    subtotal INTEGER NOT NULL DEFAULT 0,
    discount INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL DEFAULT 0,
    cost_per_base INTEGER NOT NULL DEFAULT 0,
    purchase_order_detail_id INTEGER
  )''',
  '''CREATE TABLE purchase_payments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    purchase_id INTEGER NOT NULL REFERENCES purchases(id) ON DELETE CASCADE,
    supplier_id INTEGER,
    number TEXT NOT NULL DEFAULT '',
    amount INTEGER NOT NULL CHECK(amount > 0),
    account_code TEXT NOT NULL DEFAULT '1001',
    method TEXT NOT NULL DEFAULT 'cash',
    reference TEXT NOT NULL DEFAULT '',
    is_initial INTEGER NOT NULL DEFAULT 1,
    paid_at TEXT NOT NULL,
    created_by INTEGER
  )''',
  '''CREATE TABLE purchase_returns (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    purchase_id INTEGER NOT NULL REFERENCES purchases(id),
    supplier_id INTEGER,
    date TEXT NOT NULL,
    total INTEGER NOT NULL DEFAULT 0,
    net_total INTEGER NOT NULL DEFAULT 0,
    tax_total INTEGER NOT NULL DEFAULT 0,
    account_code TEXT NOT NULL DEFAULT '1001',
    note TEXT NOT NULL DEFAULT '',
    created_by INTEGER NOT NULL,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE purchase_return_details (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    return_id INTEGER NOT NULL REFERENCES purchase_returns(id) ON DELETE CASCADE,
    purchase_detail_id INTEGER NOT NULL REFERENCES purchase_details(id),
    item_id INTEGER NOT NULL,
    item_name TEXT NOT NULL,
    qty INTEGER NOT NULL CHECK(qty > 0),
    base_qty INTEGER NOT NULL DEFAULT 0,
    price INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL DEFAULT 0,
    cost_per_base INTEGER NOT NULL DEFAULT 0
  )''',
  '''CREATE TABLE purchase_orders (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    date TEXT NOT NULL,
    supplier_id INTEGER REFERENCES suppliers(id),
    supplier_name TEXT NOT NULL DEFAULT 'Supplier Umum',
    status TEXT NOT NULL DEFAULT 'draft',
    subtotal INTEGER NOT NULL DEFAULT 0,
    discount INTEGER NOT NULL DEFAULT 0,
    tax_rate INTEGER NOT NULL DEFAULT 0,
    tax INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL DEFAULT 0,
    expected_date TEXT,
    notes TEXT NOT NULL DEFAULT '',
    created_by INTEGER,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE purchase_order_details (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    order_id INTEGER NOT NULL REFERENCES purchase_orders(id) ON DELETE CASCADE,
    item_id INTEGER NOT NULL REFERENCES items(id),
    item_name TEXT NOT NULL,
    unit_id INTEGER NOT NULL,
    unit_name TEXT NOT NULL DEFAULT '',
    qty INTEGER NOT NULL CHECK(qty > 0),
    received_qty INTEGER NOT NULL DEFAULT 0,
    conversion INTEGER NOT NULL DEFAULT 1,
    price INTEGER NOT NULL DEFAULT 0,
    discount INTEGER NOT NULL DEFAULT 0,
    subtotal INTEGER NOT NULL DEFAULT 0
  )''',

  // ---------------------------------------------------------------- INVENTORY
  '''CREATE TABLE stock_balances (
    item_id INTEGER PRIMARY KEY REFERENCES items(id) ON DELETE CASCADE,
    qty INTEGER NOT NULL DEFAULT 0,
    avg_cost INTEGER NOT NULL DEFAULT 0,
    updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE stock_movements (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id INTEGER NOT NULL REFERENCES items(id),
    date TEXT NOT NULL,
    document_no TEXT NOT NULL DEFAULT '',
    type TEXT NOT NULL,
    reference_type TEXT NOT NULL DEFAULT '',
    reference_id INTEGER,
    qty_in INTEGER NOT NULL DEFAULT 0,
    qty_out INTEGER NOT NULL DEFAULT 0,
    balance INTEGER NOT NULL DEFAULT 0,
    cost_per_base INTEGER NOT NULL DEFAULT 0,
    value_change INTEGER NOT NULL DEFAULT 0,
    note TEXT NOT NULL DEFAULT '',
    user_id INTEGER,
    created_at TEXT NOT NULL
  )''',
  'CREATE INDEX idx_stock_movements_item_date ON stock_movements(item_id, date)',
  'CREATE INDEX idx_stock_movements_ref ON stock_movements(reference_type, reference_id)',
  '''CREATE TABLE stock_adjustments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    date TEXT NOT NULL,
    type TEXT NOT NULL,
    reference TEXT NOT NULL DEFAULT '',
    note TEXT NOT NULL DEFAULT '',
    total_cost INTEGER NOT NULL DEFAULT 0,
    user_id INTEGER NOT NULL,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE stock_adjustment_details (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    adjustment_id INTEGER NOT NULL REFERENCES stock_adjustments(id) ON DELETE CASCADE,
    item_id INTEGER NOT NULL REFERENCES items(id),
    item_name TEXT NOT NULL DEFAULT '',
    unit_id INTEGER,
    unit_name TEXT NOT NULL DEFAULT '',
    qty INTEGER NOT NULL DEFAULT 0,
    conversion INTEGER NOT NULL DEFAULT 1,
    base_qty INTEGER NOT NULL DEFAULT 0,
    system_qty INTEGER NOT NULL DEFAULT 0,
    counted_qty INTEGER NOT NULL DEFAULT 0,
    diff_qty INTEGER NOT NULL DEFAULT 0,
    cost_per_base INTEGER NOT NULL DEFAULT 0,
    note TEXT NOT NULL DEFAULT ''
  )''',
  '''CREATE TABLE stock_opnames (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    date TEXT NOT NULL,
    adjustment_id INTEGER NOT NULL REFERENCES stock_adjustments(id),
    note TEXT NOT NULL DEFAULT '',
    user_id INTEGER NOT NULL,
    created_at TEXT NOT NULL
  )''',

  // ---------------------------------------------------------------- ACCOUNTING
  '''CREATE TABLE accounts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE COLLATE NOCASE,
    name TEXT NOT NULL,
    type TEXT NOT NULL CHECK(type IN ('asset','liability','equity','revenue','expense')),
    category TEXT NOT NULL DEFAULT '',
    normal_balance TEXT NOT NULL CHECK(normal_balance IN ('debit','credit')),
    parent_id INTEGER REFERENCES accounts(id),
    is_cash INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE journals (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    number TEXT NOT NULL UNIQUE,
    date TEXT NOT NULL,
    reference TEXT NOT NULL DEFAULT '',
    description TEXT NOT NULL DEFAULT '',
    source_type TEXT NOT NULL DEFAULT 'manual',
    source_id INTEGER,
    status TEXT NOT NULL DEFAULT 'posted' CHECK(status IN ('posted','reversed')),
    reversal_of INTEGER,
    reversed_by INTEGER,
    created_by INTEGER,
    username TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
  )''',
  'CREATE INDEX idx_journals_date ON journals(date)',
  'CREATE INDEX idx_journals_source ON journals(source_type, source_id)',
  '''CREATE TABLE journal_details (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    journal_id INTEGER NOT NULL REFERENCES journals(id) ON DELETE CASCADE,
    account_id INTEGER NOT NULL REFERENCES accounts(id),
    account_code TEXT NOT NULL DEFAULT '',
    account_name TEXT NOT NULL DEFAULT '',
    description TEXT NOT NULL DEFAULT '',
    debit INTEGER NOT NULL DEFAULT 0 CHECK(debit >= 0),
    credit INTEGER NOT NULL DEFAULT 0 CHECK(credit >= 0)
  )''',
  'CREATE INDEX idx_journal_details_journal ON journal_details(journal_id)',
  'CREATE INDEX idx_journal_details_account ON journal_details(account_id)',
  '''CREATE TABLE fiscal_periods (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    start_date TEXT NOT NULL,
    end_date TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'open'
  )''',
  '''CREATE TABLE cash_accounts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id INTEGER NOT NULL UNIQUE REFERENCES accounts(id),
    name TEXT NOT NULL,
    is_default INTEGER NOT NULL DEFAULT 0
  )''',

  // ---------------------------------------------------------------- CASHIER
  '''CREATE TABLE cashier_shifts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL REFERENCES users(id),
    username TEXT NOT NULL DEFAULT '',
    opened_at TEXT NOT NULL,
    closed_at TEXT,
    opening_cash INTEGER NOT NULL DEFAULT 0,
    closing_cash INTEGER,
    expected_cash INTEGER,
    difference INTEGER,
    notes TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open','closed'))
  )''',
  '''CREATE TABLE cashier_shift_transactions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    shift_id INTEGER NOT NULL REFERENCES cashier_shifts(id) ON DELETE CASCADE,
    sale_id INTEGER NOT NULL REFERENCES sales(id),
    amount INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL
  )''',

  // ---------------------------------------------------------------- PRINTER
  '''CREATE TABLE printer_settings (
    id INTEGER PRIMARY KEY CHECK(id = 1),
    printer_name TEXT NOT NULL DEFAULT '',
    paper_width TEXT NOT NULL DEFAULT '80',
    margin_left REAL NOT NULL DEFAULT 2,
    margin_right REAL NOT NULL DEFAULT 2,
    copies INTEGER NOT NULL DEFAULT 1,
    header_text TEXT NOT NULL DEFAULT '',
    footer_text TEXT NOT NULL DEFAULT 'Terima kasih telah berbelanja',
    show_logo INTEGER NOT NULL DEFAULT 1,
    show_company INTEGER NOT NULL DEFAULT 1,
    show_address INTEGER NOT NULL DEFAULT 1,
    show_phone INTEGER NOT NULL DEFAULT 1,
    show_customer INTEGER NOT NULL DEFAULT 1,
    show_customer_address INTEGER NOT NULL DEFAULT 0,
    show_customer_phone INTEGER NOT NULL DEFAULT 0,
    show_cashier INTEGER NOT NULL DEFAULT 1,
    show_date INTEGER NOT NULL DEFAULT 1,
    show_time INTEGER NOT NULL DEFAULT 1,
    show_receipt_no INTEGER NOT NULL DEFAULT 1,
    show_barcode INTEGER NOT NULL DEFAULT 0,
    show_qr INTEGER NOT NULL DEFAULT 0,
    show_discount INTEGER NOT NULL DEFAULT 1,
    show_tax INTEGER NOT NULL DEFAULT 1,
    show_payment INTEGER NOT NULL DEFAULT 1,
    show_change INTEGER NOT NULL DEFAULT 1,
    auto_cutter TEXT NOT NULL DEFAULT 'auto' CHECK(auto_cutter IN ('auto','on','off')),
    cash_drawer TEXT NOT NULL DEFAULT 'none' CHECK(cash_drawer IN ('none','on')),
    drawer_pin INTEGER NOT NULL DEFAULT 0,
    use_escpos INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT
  )''',

  // ---------------------------------------------------------------- BACKUP
  '''CREATE TABLE backup_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    file_name TEXT NOT NULL,
    file_path TEXT NOT NULL,
    size_bytes INTEGER NOT NULL DEFAULT 0,
    type TEXT NOT NULL DEFAULT 'manual',
    db_id TEXT NOT NULL DEFAULT '',
    db_name TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'success',
    notes TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
  )''',
];

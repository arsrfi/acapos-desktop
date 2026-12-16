/// Model dan entity domain ACAPOS.
library;

class DatabaseInfo {
  DatabaseInfo({
    required this.id,
    required this.name,
    required this.fileName,
    required this.createdAt,
    required this.path,
    this.sizeBytes = 0,
    this.status = 'unknown',
  });

  final String id;
  final String name;
  final String fileName;
  final DateTime createdAt;
  final String path;
  final int sizeBytes;
  final String status;

  Map<String, dynamic> toRegistry() => {
        'id': id,
        'name': name,
        'fileName': fileName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory DatabaseInfo.fromRegistry(Map<String, dynamic> j, String path) => DatabaseInfo(
        id: j['id'] as String,
        name: j['name'] as String,
        fileName: j['fileName'] as String,
        createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? '') ?? DateTime.now(),
        path: path,
      );

  DatabaseInfo copyWith({String? name, int? sizeBytes, String? status, String? path}) => DatabaseInfo(
        id: id,
        name: name ?? this.name,
        fileName: fileName,
        createdAt: createdAt,
        path: path ?? this.path,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        status: status ?? this.status,
      );
}

class User {
  User({
    required this.id,
    required this.username,
    required this.fullName,
    required this.roleId,
    required this.roleName,
    this.customerId,
    this.isActive = true,
    this.mustChangePassword = false,
    this.lastLoginAt,
  });

  final int id;
  final String username;
  final String fullName;
  final int roleId;
  final String roleName;
  final int? customerId;
  final bool isActive;
  final bool mustChangePassword;
  final String? lastLoginAt;

  factory User.fromRow(Map<String, dynamic> r) => User(
        id: r['id'] as int,
        username: r['username'] as String,
        fullName: (r['full_name'] ?? '') as String,
        roleId: r['role_id'] as int,
        roleName: (r['role_name'] ?? '') as String,
        customerId: r['customer_id'] as int?,
        isActive: (r['is_active'] ?? 1) == 1,
        mustChangePassword: (r['must_change_password'] ?? 0) == 1,
        lastLoginAt: r['last_login_at'] as String?,
      );
}

class SessionUser {
  SessionUser({required this.user, required this.permissions});
  final User user;
  final Set<String> permissions;

  bool can(String permission) => permissions.contains(permission);
}

class CartLine {
  CartLine({
    required this.itemId,
    required this.code,
    required this.name,
    required this.stockEffect,
    required this.unitId,
    required this.unitName,
    required this.qty,
    required this.conversion,
    required this.price,
    this.discount = 0,
    this.availableStock = 0,
    this.costPerBase = 0,
    this.notes = '',
    this.orderDetailId,
    this.imagePath,
    this.maxQty,
  });

  final int itemId;
  final String code;
  final String name;
  final String stockEffect;
  final int unitId;
  final String unitName;
  int qty;
  final int conversion;
  int price;
  int discount;
  int availableStock;
  int costPerBase;
  String notes;
  final int? orderDetailId;
  final String? imagePath;
  int? maxQty;

  int get gross => qty * price;
  int get net => gross - discount;
  int get baseQty => qty * conversion;

  CartLine copyWith({int? qty, int? price, int? discount, int? unitId, String? unitName, int? conversion, int? availableStock}) => CartLine(
        itemId: itemId, code: code, name: name, stockEffect: stockEffect, unitId: unitId ?? this.unitId,
        unitName: unitName ?? this.unitName, qty: qty ?? this.qty, conversion: conversion ?? this.conversion,
        price: price ?? this.price, discount: discount ?? this.discount, availableStock: availableStock ?? this.availableStock,
        costPerBase: costPerBase, notes: notes, orderDetailId: orderDetailId, imagePath: imagePath, maxQty: maxQty,
      );
}

class Tender {
  Tender({required this.method, required this.amount, this.reference = ''});
  final String method;
  final int amount;
  final String reference;
}

class SaleLineRequest {
  SaleLineRequest({
    required this.itemId,
    required this.unitId,
    required this.qty,
    required this.price,
    this.discount = 0,
    this.notes = '',
    this.orderDetailId,
  });
  final int itemId;
  final int unitId;
  final int qty;
  final int price;
  final int discount;
  final String notes;
  final int? orderDetailId;
}

class SaleRequest {
  SaleRequest({
    required this.lines,
    required this.tenders,
    this.customerId,
    this.billDiscount = 0,
    this.taxRateBp = 0,
    this.extraFee = 0,
    this.notes = '',
    this.saleOrderId,
    this.shiftId,
  });
  final List<SaleLineRequest> lines;
  final List<Tender> tenders;
  final int? customerId;
  final int billDiscount;
  final int taxRateBp;
  final int extraFee;
  final String notes;
  final int? saleOrderId;
  final int? shiftId;
}

class PurchaseLineRequest {
  PurchaseLineRequest({
    required this.itemId,
    required this.unitId,
    required this.qty,
    required this.price,
    this.discount = 0,
    this.orderDetailId,
  });
  final int itemId;
  final int unitId;
  final int qty;
  final int price;
  final int discount;
  final int? orderDetailId;
}

class PurchaseRequest {
  PurchaseRequest({
    required this.lines,
    required this.supplierId,
    required this.paymentType,
    required this.paidAmount,
    this.billDiscount = 0,
    this.taxRateBp = 0,
    this.extraFee = 0,
    this.dueDate,
    this.notes = '',
    this.accountCode = '1001',
    this.purchaseOrderId,
    this.reference = '',
  });
  final List<PurchaseLineRequest> lines;
  final int? supplierId;
  final String paymentType; // cash | credit
  final int paidAmount;
  final int billDiscount;
  final int taxRateBp;
  final int extraFee;
  final String? dueDate;
  final String notes;
  final String accountCode;
  final int? purchaseOrderId;
  final String reference;
}

class OrderLineRequest {
  OrderLineRequest({
    required this.itemId,
    required this.unitId,
    required this.qty,
    required this.price,
    this.discount = 0,
  });
  final int itemId;
  final int unitId;
  final int qty;
  final int price;
  final int discount;
}

class OrderRequest {
  OrderRequest({
    required this.lines,
    this.partnerId,
    this.date,
    this.deliveryDate,
    this.taxRateBp = 0,
    this.billDiscount = 0,
    this.notes = '',
  });
  final List<OrderLineRequest> lines;
  final int? partnerId;
  final String? date;
  final String? deliveryDate;
  final int taxRateBp;
  final int billDiscount;
  final String notes;
}

class BackupInfo {
  BackupInfo({
    required this.fileName,
    required this.path,
    required this.sizeBytes,
    required this.type,
    required this.dbId,
    required this.dbName,
    required this.createdAt,
    this.status = 'success',
    this.notes = '',
  });
  final String fileName;
  final String path;
  final int sizeBytes;
  final String type;
  final String dbId;
  final String dbName;
  final DateTime createdAt;
  final String status;
  final String notes;
}

class ReportTable {
  ReportTable({
    required this.title,
    required this.columns,
    required this.rows,
    this.numericColumns = const {},
    this.subtitle,
    this.footer,
  });
  final String title;
  final String? subtitle;
  final List<String> columns;
  final List<List<String>> rows;
  final Set<int> numericColumns;
  final String? footer;
}

class PrinterConfig {
  PrinterConfig(Map<String, dynamic> raw) : values = Map<String, dynamic>.from(raw);
  final Map<String, dynamic> values;

  String get printerName => (values['printer_name'] ?? '') as String;
  String get paperWidth => (values['paper_width'] ?? '80') as String;
  double get marginLeft => ((values['margin_left'] ?? 2) as num).toDouble();
  double get marginRight => ((values['margin_right'] ?? 2) as num).toDouble();
  int get copies => (values['copies'] ?? 1) as int;
  String get headerText => (values['header_text'] ?? '') as String;
  String get footerText => (values['footer_text'] ?? '') as String;
  String get autoCutter => (values['auto_cutter'] ?? 'auto') as String;
  String get cashDrawer => (values['cash_drawer'] ?? 'none') as String;
  int get drawerPin => (values['drawer_pin'] ?? 0) as int;
  bool get useEscPos => (values['use_escpos'] ?? 1) == 1;
  bool flag(String key) => (values[key] ?? 0) == 1;
  bool get showLogo => flag('show_logo');
  bool get showCompany => flag('show_company');
  bool get showAddress => flag('show_address');
  bool get showPhone => flag('show_phone');
  bool get showCustomer => flag('show_customer');
  bool get showCustomerAddress => flag('show_customer_address');
  bool get showCustomerPhone => flag('show_customer_phone');
  bool get showCashier => flag('show_cashier');
  bool get showDate => flag('show_date');
  bool get showTime => flag('show_time');
  bool get showReceiptNo => flag('show_receipt_no');
  bool get showBarcode => flag('show_barcode');
  bool get showQr => flag('show_qr');
  bool get showDiscount => flag('show_discount');
  bool get showTax => flag('show_tax');
  bool get showPayment => flag('show_payment');
  bool get showChange => flag('show_change');
}

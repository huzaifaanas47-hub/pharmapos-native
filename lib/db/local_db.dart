import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      final path = p.join(dir.path, 'pharmapos_offline.db');
      return databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 2, onCreate: _onCreate, onUpgrade: _onUpgrade),
      );
    }
    final dir = await sqflite.getDatabasesPath();
    final path = p.join(dir, 'pharmapos_offline.db');
    return sqflite.openDatabase(
      path,
      version: 2,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE medicines (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        generic_name TEXT NOT NULL DEFAULT '',
        strength TEXT NOT NULL DEFAULT '',
        manufacturer TEXT NOT NULL DEFAULT '',
        dosage_form TEXT NOT NULL DEFAULT 'Tablet',
        rack TEXT NOT NULL DEFAULT '',
        gtin TEXT NOT NULL DEFAULT '',
        drap_reg_no TEXT NOT NULL DEFAULT '',
        base_unit TEXT NOT NULL DEFAULT 'Tablet',
        units_per_strip INTEGER NOT NULL DEFAULT 1,
        strips_per_box INTEGER NOT NULL DEFAULT 1,
        mrp REAL NOT NULL DEFAULT 0,
        cost REAL NOT NULL DEFAULT 0,
        tax_rate REAL NOT NULL DEFAULT 0,
        stock INTEGER NOT NULL DEFAULT 0,
        reorder_level INTEGER NOT NULL DEFAULT 0,
        fefo_batch TEXT NOT NULL DEFAULT '',
        fefo_expiry TEXT NOT NULL DEFAULT '',
        is_schedule_b INTEGER NOT NULL DEFAULT 0,
        is_schedule_d INTEGER NOT NULL DEFAULT 0,
        is_schedule_e INTEGER NOT NULL DEFAULT 0,
        is_schedule_g INTEGER NOT NULL DEFAULT 0,
        requires_cold_chain INTEGER NOT NULL DEFAULT 0,
        needs_rx INTEGER NOT NULL DEFAULT 0,
        sync_status TEXT NOT NULL DEFAULT 'SYNCED'
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_uuid TEXT NOT NULL UNIQUE,
        kind TEXT NOT NULL,
        summary TEXT NOT NULL,
        total REAL NOT NULL DEFAULT 0,
        discount REAL NOT NULL DEFAULT 0,
        payment_method TEXT NOT NULL DEFAULT 'CASH',
        customer_name TEXT NOT NULL DEFAULT 'Walk-in Customer',
        payload TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        server_ref TEXT,
        error_msg TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await _createV2Tables(db);

    await db.execute('''
      CREATE TABLE temperature_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_uuid TEXT NOT NULL UNIQUE,
        zone TEXT NOT NULL,
        reading_c REAL NOT NULL,
        is_excursion INTEGER NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'PENDING',
        error_msg TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldV, int newV) async {
    if (oldV < 2) {
      Future<void> addCol(String table, String col, String def) async {
        try {
          await db.execute('ALTER TABLE $table ADD COLUMN $col $def');
        } catch (_) {}
      }

      await addCol('medicines', 'manufacturer', "TEXT NOT NULL DEFAULT ''");
      await addCol('medicines', 'dosage_form', "TEXT NOT NULL DEFAULT 'Tablet'");
      await addCol('medicines', 'drap_reg_no', "TEXT NOT NULL DEFAULT ''");
      await addCol('medicines', 'cost', 'REAL NOT NULL DEFAULT 0');
      await addCol('medicines', 'tax_rate', 'REAL NOT NULL DEFAULT 0');
      await addCol('medicines', 'requires_cold_chain', 'INTEGER NOT NULL DEFAULT 0');
      await addCol('medicines', 'sync_status', "TEXT NOT NULL DEFAULT 'SYNCED'");

      await addCol('sync_queue', 'discount', 'REAL NOT NULL DEFAULT 0');
      await addCol('sync_queue', 'payment_method', "TEXT NOT NULL DEFAULT 'CASH'");
      await addCol('sync_queue', 'customer_name', "TEXT NOT NULL DEFAULT 'Walk-in Customer'");

      await addCol('temperature_logs', 'is_excursion', 'INTEGER NOT NULL DEFAULT 0');

      await _createV2Tables(db);
    }
  }

  Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_medicines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_uuid TEXT NOT NULL UNIQUE,
        local_med_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        payload TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        error_msg TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        balance REAL NOT NULL DEFAULT 0,
        sync_status TEXT NOT NULL DEFAULT 'PENDING',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS customer_ledger (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category TEXT NOT NULL,
        amount REAL NOT NULL,
        spent_on TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS receiving_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_uuid TEXT NOT NULL UNIQUE,
        supplier_name TEXT NOT NULL,
        invoice_no TEXT NOT NULL,
        purchase_date TEXT NOT NULL,
        total REAL NOT NULL DEFAULT 0,
        payload TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        error_msg TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS returns_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_uuid TEXT NOT NULL,
        invoice_ref TEXT NOT NULL,
        medicine_id INTEGER NOT NULL,
        item_name TEXT NOT NULL,
        qty_base INTEGER NOT NULL,
        refund REAL NOT NULL,
        reason TEXT NOT NULL,
        restock INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');
  }

  /* ---------------- MEDICINES ---------------- */
  Future<void> replaceMedicines(List<Map<String, dynamic>> items) async {
    final d = await db;
    await d.transaction((txn) async {
      // Preserve locally created medicines that have not synced yet.
      await txn.delete('medicines', where: "sync_status = 'SYNCED'");
      final batch = txn.batch();
      for (final m in items) {
        batch.insert(
          'medicines',
          {
            'id': _asInt(m['id']),
            'name': (m['name'] ?? '').toString(),
            'generic_name': (m['generic_name'] ?? '').toString(),
            'strength': (m['strength'] ?? '').toString(),
            'manufacturer': (m['manufacturer'] ?? '').toString(),
            'dosage_form': (m['dosage_form'] ?? 'Tablet').toString(),
            'rack': (m['rack'] ?? '').toString(),
            'gtin': (m['gtin'] ?? '').toString(),
            'drap_reg_no': (m['drap_reg_no'] ?? '').toString(),
            'base_unit': (m['base_unit'] ?? 'Tablet').toString(),
            'units_per_strip': _asInt(m['units_per_strip'], 1),
            'strips_per_box': _asInt(m['strips_per_box'], 1),
            'mrp': _asDouble(m['mrp']),
            'cost': _asDouble(m['cost']),
            'tax_rate': _asDouble(m['tax_rate']),
            'stock': _asInt(m['stock']),
            'reorder_level': _asInt(m['reorder_level']),
            'fefo_batch': (m['fefo_batch'] ?? '').toString(),
            'fefo_expiry': (m['fefo_expiry'] ?? '').toString(),
            'is_schedule_b': _asBoolInt(m['is_schedule_b']),
            'is_schedule_d': _asBoolInt(m['is_schedule_d']),
            'is_schedule_e': _asBoolInt(m['is_schedule_e']),
            'is_schedule_g': _asBoolInt(m['is_schedule_g']),
            'requires_cold_chain': _asBoolInt(m['requires_cold_chain']),
            'needs_rx': _asBoolInt(m['needs_rx']),
            'sync_status': 'SYNCED',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<int> saveLocalMedicine({
    int? existingId,
    required Map<String, dynamic> med,
    required String clientUuid,
    required Map<String, dynamic> apiPayload,
  }) async {
    final d = await db;
    var localId = existingId;
    if (localId == null) {
      // Negative IDs keep unsynced offline products from colliding with server IDs.
      final res = await d.rawQuery('SELECT MIN(id) AS m FROM medicines');
      final minId = _asInt(res.first['m'], 0);
      localId = minId < 0 ? minId - 1 : -1;
    }

    await d.insert(
      'medicines',
      {
        'id': localId,
        'name': (med['name'] ?? '').toString(),
        'generic_name': (med['generic_name'] ?? '').toString(),
        'strength': (med['strength'] ?? '').toString(),
        'manufacturer': (med['manufacturer'] ?? 'General').toString(),
        'dosage_form': (med['dosage_form'] ?? 'Tablet').toString(),
        'rack': (med['rack'] ?? '').toString(),
        'gtin': (med['gtin'] ?? '').toString(),
        'drap_reg_no': (med['drap_reg_no'] ?? '').toString(),
        'base_unit': (med['base_unit'] ?? 'Tablet').toString(),
        'units_per_strip': _asInt(med['units_per_strip'], 1),
        'strips_per_box': _asInt(med['strips_per_box'], 1),
        'mrp': _asDouble(med['mrp']),
        'cost': _asDouble(med['cost']),
        'tax_rate': _asDouble(med['tax_rate']),
        'stock': _asInt(med['stock']),
        'reorder_level': _asInt(med['reorder_level']),
        'fefo_batch': (med['fefo_batch'] ?? '').toString(),
        'fefo_expiry': (med['fefo_expiry'] ?? '').toString(),
        'is_schedule_b': _asBoolInt(med['is_schedule_b']),
        'is_schedule_d': _asBoolInt(med['is_schedule_d']),
        'is_schedule_e': _asBoolInt(med['is_schedule_e']),
        'is_schedule_g': _asBoolInt(med['is_schedule_g']),
        'requires_cold_chain': _asBoolInt(med['requires_cold_chain']),
        'needs_rx': _asBoolInt(med['needs_rx']),
        'sync_status': 'PENDING',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    await d.insert(
      'pending_medicines',
      {
        'client_uuid': clientUuid,
        'local_med_id': localId,
        'name': '${med['name']} ${med['strength'] ?? ''}'.trim(),
        'payload': jsonEncode(apiPayload),
        'status': 'PENDING',
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return localId;
  }

  Future<List<Map<String, dynamic>>> getMedicines({String query = ''}) async {
    final d = await db;
    final q = query.trim();
    if (q.isEmpty) {
      return d.query('medicines', orderBy: 'name ASC');
    }
    final like = '%$q%';
    return d.query(
      'medicines',
      where: 'name LIKE ? OR generic_name LIKE ? OR strength LIKE ? OR gtin LIKE ? OR rack LIKE ? OR fefo_batch LIKE ?',
      whereArgs: [like, like, like, like, like, like],
      orderBy: 'name ASC',
    );
  }

  Future<List<Map<String, dynamic>>> getPendingMedicines({String? status}) async {
    final d = await db;
    if (status == null) return d.query('pending_medicines', orderBy: 'id DESC');
    return d.query('pending_medicines', where: 'status = ?', whereArgs: [status], orderBy: 'id ASC');
  }

  Future<void> markMedicineSynced(String uuid, int localId, int? serverId) async {
    final d = await db;
    await d.update('pending_medicines', {'status': 'SYNCED', 'error_msg': null}, where: 'client_uuid = ?', whereArgs: [uuid]);
    if (serverId != null && localId < 0) {
      await d.delete('medicines', where: 'id = ?', whereArgs: [localId]);
    } else {
      await d.update('medicines', {'sync_status': 'SYNCED'}, where: 'id = ?', whereArgs: [localId]);
    }
  }

  Future<void> markMedicineError(String uuid, String err) async {
    final d = await db;
    await d.update('pending_medicines', {'status': 'ERROR', 'error_msg': err}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  Future<void> seedDemoCatalog() async {
    await replaceMedicines([
      {
        'id': 1, 'name': 'Panadol Extended', 'strength': '665mg', 'generic_name': 'Paracetamol',
        'manufacturer': 'GSK', 'dosage_form': 'Tablet', 'rack': 'A-1', 'gtin': '08964000010011',
        'base_unit': 'Tablet', 'units_per_strip': 10, 'strips_per_box': 2, 'mrp': 1530.10, 'cost': 1280.00,
        'stock': 40, 'reorder_level': 15, 'fefo_batch': 'PND-2601', 'fefo_expiry': '2028-06-30',
      },
      {
        'id': 2, 'name': 'Glucophage XR', 'strength': '500mg', 'generic_name': 'Metformin Hydrochloride',
        'manufacturer': 'Merck', 'dosage_form': 'Tablet', 'rack': 'B-2', 'gtin': '08964000010028',
        'base_unit': 'Tablet', 'units_per_strip': 10, 'strips_per_box': 3, 'mrp': 450.00, 'cost': 365.00,
        'stock': 35, 'reorder_level': 15, 'fefo_batch': 'GLU-2604', 'fefo_expiry': '2027-12-31',
      },
      {
        'id': 3, 'name': 'Rigix Tab', 'strength': '10mg', 'generic_name': 'Cetirizine',
        'manufacturer': 'AGP', 'dosage_form': 'Tablet', 'rack': 'A-3', 'gtin': '08964000010035',
        'base_unit': 'Tablet', 'units_per_strip': 10, 'strips_per_box': 1, 'mrp': 220.00, 'cost': 180.00,
        'stock': 8, 'reorder_level': 12, 'fefo_batch': 'RGX-2608', 'fefo_expiry': '2027-02-28', 'is_schedule_b': 1,
      },
      {
        'id': 4, 'name': 'Xobix', 'strength': '7.5mg', 'generic_name': 'Meloxicam',
        'manufacturer': 'Hilton', 'dosage_form': 'Tablet', 'rack': 'A-1', 'gtin': '08964000010042',
        'base_unit': 'Tablet', 'units_per_strip': 10, 'strips_per_box': 2, 'mrp': 397.00, 'cost': 320.00,
        'stock': 19, 'reorder_level': 10, 'fefo_batch': 'XBX-2511', 'fefo_expiry': '2028-02-28',
      },
      {
        'id': 5, 'name': 'Hand Sanitizer', 'strength': '60ml', 'generic_name': 'Antiseptic Gel',
        'manufacturer': 'General', 'dosage_form': 'Sanitizer', 'rack': 'A-2', 'gtin': '08964000010059',
        'base_unit': 'Piece', 'units_per_strip': 1, 'strips_per_box': 1, 'mrp': 150.00, 'cost': 105.00,
        'stock': 3, 'reorder_level': 10, 'fefo_batch': 'HS-2602', 'fefo_expiry': '2028-11-30',
      },
      {
        'id': 6, 'name': 'Insulin Mixtard', 'strength': '100IU', 'generic_name': 'Human Insulin',
        'manufacturer': 'Novo Nordisk', 'dosage_form': 'Injection', 'rack': 'F-1', 'gtin': '08964000010066',
        'base_unit': 'Vial', 'units_per_strip': 1, 'strips_per_box': 1, 'mrp': 980.00, 'cost': 840.00,
        'stock': 6, 'reorder_level': 4, 'fefo_batch': 'INS-2610', 'fefo_expiry': '2027-03-15',
        'requires_cold_chain': 1, 'needs_rx': 1,
      },
    ]);
  }

  /* ---------------- SALES / INVOICES ---------------- */
  Future<void> queueSale({
    required String clientUuid,
    required String summary,
    required double total,
    required double discount,
    required String paymentMethod,
    required String customerName,
    required Map<String, dynamic> payload,
  }) async {
    final d = await db;
    await d.insert('sync_queue', {
      'client_uuid': clientUuid,
      'kind': 'sale',
      'summary': summary,
      'total': total,
      'discount': discount,
      'payment_method': paymentMethod,
      'customer_name': customerName,
      'payload': jsonEncode(payload),
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> deductLocalStock(List<Map<String, dynamic>> items) async {
    final d = await db;
    await d.transaction((txn) async {
      for (final item in items) {
        final id = _asInt(item['medicine_id']);
        final baseQty = _asInt(item['base_qty']);
        if (baseQty > 0) {
          await txn.rawUpdate('UPDATE medicines SET stock = MAX(0, stock - ?) WHERE id = ?', [baseQty, id]);
        }
      }
    });
  }

  Future<void> addLocalStock(int medId, int baseQty, {String? batchNo, String? expiry, double? mrp, double? cost}) async {
    final d = await db;
    final updates = <String, dynamic>{};
    if (batchNo != null && batchNo.isNotEmpty) updates['fefo_batch'] = batchNo;
    if (expiry != null && expiry.isNotEmpty) updates['fefo_expiry'] = expiry;
    if (mrp != null && mrp > 0) updates['mrp'] = mrp;
    if (cost != null && cost > 0) updates['cost'] = cost;
    await d.rawUpdate('UPDATE medicines SET stock = stock + ? WHERE id = ?', [baseQty, medId]);
    if (updates.isNotEmpty) {
      await d.update('medicines', updates, where: 'id = ?', whereArgs: [medId]);
    }
  }

  Future<List<Map<String, dynamic>>> getQueue({String? status}) async {
    final d = await db;
    if (status == null) return d.query('sync_queue', orderBy: 'id DESC');
    return d.query('sync_queue', where: 'status = ?', whereArgs: [status], orderBy: 'id ASC');
  }

  Future<void> markSaleSynced(String uuid, String? invoiceNo) async {
    final d = await db;
    await d.update('sync_queue', {'status': 'SYNCED', 'server_ref': invoiceNo, 'error_msg': null}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  Future<void> markSaleError(String uuid, String err) async {
    final d = await db;
    await d.update('sync_queue', {'status': 'ERROR', 'error_msg': err}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  /* ---------------- RETURNS ---------------- */
  Future<void> recordReturn({
    required String saleUuid,
    required String invoiceRef,
    required int medicineId,
    required String itemName,
    required int qtyBase,
    required double refund,
    required String reason,
    required bool restock,
  }) async {
    final d = await db;
    await d.insert('returns_log', {
      'sale_uuid': saleUuid,
      'invoice_ref': invoiceRef,
      'medicine_id': medicineId,
      'item_name': itemName,
      'qty_base': qtyBase,
      'refund': refund,
      'reason': reason,
      'restock': restock ? 1 : 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    if (restock && qtyBase > 0) {
      await d.rawUpdate('UPDATE medicines SET stock = stock + ? WHERE id = ?', [qtyBase, medicineId]);
    }
  }

  Future<List<Map<String, dynamic>>> getReturns() async {
    final d = await db;
    return d.query('returns_log', orderBy: 'id DESC', limit: 100);
  }

  /* ---------------- CUSTOMERS & UDHAR ---------------- */
  Future<int> addCustomer({required String name, String phone = '', double opening = 0}) async {
    final d = await db;
    final id = await d.insert('customers', {
      'name': name.trim(),
      'phone': phone.trim(),
      'balance': opening,
      'sync_status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    });
    if (opening > 0) {
      await d.insert('customer_ledger', {
        'customer_id': id,
        'amount': opening,
        'note': 'Opening balance',
        'created_at': DateTime.now().toIso8601String(),
      });
    }
    return id;
  }

  Future<void> addLedgerEntry({required int customerId, required double amount, required String note}) async {
    final d = await db;
    await d.insert('customer_ledger', {
      'customer_id': customerId,
      'amount': amount,
      'note': note.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
    await d.rawUpdate('UPDATE customers SET balance = balance + ? WHERE id = ?', [amount, customerId]);
  }

  Future<List<Map<String, dynamic>>> getCustomers({String? syncStatus}) async {
    final d = await db;
    if (syncStatus != null) {
      return d.query('customers', where: 'sync_status = ?', whereArgs: [syncStatus], orderBy: 'id ASC');
    }
    return d.query('customers', orderBy: 'balance DESC, name ASC');
  }

  Future<List<Map<String, dynamic>>> getCustomerLedger(int customerId) async {
    final d = await db;
    return d.query('customer_ledger', where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'id DESC', limit: 30);
  }

  Future<void> markCustomerSynced(int localId, int serverId) async {
    final d = await db;
    await d.update('customers', {'server_id': serverId, 'sync_status': 'SYNCED'}, where: 'id = ?', whereArgs: [localId]);
  }

  /* ---------------- EXPENSES ---------------- */
  Future<void> addExpense({required String category, required double amount, required String spentOn, required String note}) async {
    final d = await db;
    await d.insert('expenses', {
      'category': category,
      'amount': amount,
      'spent_on': spentOn,
      'note': note.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> deleteExpense(int id) async {
    final d = await db;
    await d.delete('expenses', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> getExpenses() async {
    final d = await db;
    return d.query('expenses', orderBy: 'spent_on DESC, id DESC', limit: 100);
  }

  /* ---------------- STOCK RECEIVING ---------------- */
  Future<void> queueReceiving({
    required String clientUuid,
    required String supplierName,
    required String invoiceNo,
    required String purchaseDate,
    required double total,
    required Map<String, dynamic> payload,
  }) async {
    final d = await db;
    await d.insert('receiving_queue', {
      'client_uuid': clientUuid,
      'supplier_name': supplierName,
      'invoice_no': invoiceNo,
      'purchase_date': purchaseDate,
      'total': total,
      'payload': jsonEncode(payload),
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getReceivingQueue({String? status}) async {
    final d = await db;
    if (status == null) return d.query('receiving_queue', orderBy: 'id DESC');
    return d.query('receiving_queue', where: 'status = ?', whereArgs: [status], orderBy: 'id ASC');
  }

  Future<void> markReceivingSynced(String uuid) async {
    final d = await db;
    await d.update('receiving_queue', {'status': 'SYNCED', 'error_msg': null}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  Future<void> markReceivingError(String uuid, String err) async {
    final d = await db;
    await d.update('receiving_queue', {'status': 'ERROR', 'error_msg': err}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  /* ---------------- COLD CHAIN ---------------- */
  Future<void> addTemperature({
    required String clientUuid,
    required String zone,
    required double readingC,
    required String note,
  }) async {
    final excursion = zone == 'FRIDGE' ? (readingC < 2 || readingC > 8) : (readingC < 15 || readingC > 30);
    final d = await db;
    await d.insert('temperature_logs', {
      'client_uuid': clientUuid,
      'zone': zone,
      'reading_c': readingC,
      'is_excursion': excursion ? 1 : 0,
      'note': note,
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getTemperatureLogs({String? status}) async {
    final d = await db;
    if (status == null) return d.query('temperature_logs', orderBy: 'id DESC', limit: 100);
    return d.query('temperature_logs', where: 'status = ?', whereArgs: [status], orderBy: 'id ASC');
  }

  Future<void> markTempSynced(String uuid) async {
    final d = await db;
    await d.update('temperature_logs', {'status': 'SYNCED', 'error_msg': null}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  Future<void> markTempError(String uuid, String err) async {
    final d = await db;
    await d.update('temperature_logs', {'status': 'ERROR', 'error_msg': err}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  /* ---------------- COUNTS & DASHBOARD STATS ---------------- */
  Future<int> pendingCount() async {
    final d = await db;
    Future<int> cnt(String table, String col) async =>
        sqflite.Sqflite.firstIntValue(await d.rawQuery("SELECT COUNT(*) FROM $table WHERE $col = 'PENDING'")) ?? 0;
    return await cnt('sync_queue', 'status') +
        await cnt('pending_medicines', 'status') +
        await cnt('receiving_queue', 'status') +
        await cnt('customers', 'sync_status') +
        await cnt('temperature_logs', 'status');
  }

  Future<void> retryErrors() async {
    final d = await db;
    await d.update('sync_queue', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
    await d.update('pending_medicines', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
    await d.update('receiving_queue', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
    await d.update('temperature_logs', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
  }

  Future<void> clearSyncedHistory() async {
    final d = await db;
    await d.delete('sync_queue', where: "status = 'SYNCED'");
    await d.delete('pending_medicines', where: "status = 'SYNCED'");
    await d.delete('receiving_queue', where: "status = 'SYNCED'");
    await d.delete('temperature_logs', where: "status = 'SYNCED'");
  }

  Future<Map<String, dynamic>> dashboardStats() async {
    final d = await db;
    final todayPrefix = DateTime.now().toIso8601String().substring(0, 10);
    final monthPrefix = todayPrefix.substring(0, 7);

    final sales = await d.query('sync_queue');
    var todayRev = 0.0;
    var todayBills = 0;
    var monthRev = 0.0;
    final daily = <String, double>{};
    for (var i = 6; i >= 0; i--) {
      final dt = DateTime.now().subtract(Duration(days: i));
      daily[dt.toIso8601String().substring(0, 10)] = 0.0;
    }
    for (final s in sales) {
      final day = s['created_at'].toString().substring(0, 10);
      final tot = _asDouble(s['total']);
      if (day == todayPrefix) {
        todayRev += tot;
        todayBills++;
      }
      if (day.startsWith(monthPrefix)) monthRev += tot;
      if (daily.containsKey(day)) daily[day] = daily[day]! + tot;
    }

    final exps = await d.query('expenses');
    var todayExp = 0.0;
    var monthExp = 0.0;
    for (final e in exps) {
      final dt = e['spent_on'].toString();
      final amt = _asDouble(e['amount']);
      if (dt == todayPrefix) todayExp += amt;
      if (dt.startsWith(monthPrefix)) monthExp += amt;
    }

    final rets = await d.query('returns_log');
    var totalRefunds = 0.0;
    for (final r in rets) {
      totalRefunds += _asDouble(r['refund']);
    }

    final custs = await d.query('customers');
    var totalUdhar = 0.0;
    for (final c in custs) {
      final b = _asDouble(c['balance']);
      if (b > 0) totalUdhar += b;
    }

    final meds = await d.query('medicines');
    var lowStock = 0;
    var outStock = 0;
    var expiring = 0;
    final soonCutoff = DateTime.now().add(const Duration(days: 90));
    for (final m in meds) {
      final st = _asInt(m['stock']);
      final rl = _asInt(m['reorder_level']);
      if (st <= 0) {
        outStock++;
      } else if (rl > 0 && st <= rl) {
        lowStock++;
      }
      final expStr = (m['fefo_expiry'] ?? '').toString();
      if (expStr.length >= 10) {
        final exp = DateTime.tryParse(expStr.substring(0, 10));
        if (exp != null && exp.isBefore(soonCutoff)) expiring++;
      }
    }

    return {
      'today_rev': todayRev,
      'today_bills': todayBills,
      'month_rev': monthRev,
      'today_exp': todayExp,
      'month_exp': monthExp,
      'refunds': totalRefunds,
      'udhar': totalUdhar,
      'med_count': meds.length,
      'low_stock': lowStock,
      'out_stock': outStock,
      'expiring': expiring,
      'daily': daily,
    };
  }

  static int _asInt(dynamic v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is double) return v.round();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }

  static double _asDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0.0;
  }

  static int _asBoolInt(dynamic v) {
    if (v == true || v == 1 || v == '1') return 1;
    return 0;
  }
}

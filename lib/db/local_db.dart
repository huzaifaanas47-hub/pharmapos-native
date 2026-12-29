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
        options: OpenDatabaseOptions(version: 4, onCreate: _onCreate, onUpgrade: _onUpgrade),
      );
    }
    final dir = await sqflite.getDatabasesPath();
    final path = p.join(dir, 'pharmapos_offline.db');
    return sqflite.openDatabase(path, version: 4, onCreate: _onCreate, onUpgrade: _onUpgrade);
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
        is_quarantined INTEGER NOT NULL DEFAULT 0,
        recall_ref TEXT NOT NULL DEFAULT '',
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
        buyer_ntn_cnic TEXT NOT NULL DEFAULT '',
        payload TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        server_ref TEXT,
        error_msg TEXT,
        created_at TEXT NOT NULL
      )
    ''');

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

    await _createV2Tables(db);
    await _createV3Tables(db);
    await _createV4Tables(db);
  }

  Future<void> _onUpgrade(Database db, int oldV, int newV) async {
    Future<void> addCol(String table, String col, String def) async {
      try {
        await db.execute('ALTER TABLE $table ADD COLUMN $col $def');
      } catch (_) {}
    }

    if (oldV < 2) {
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
    if (oldV < 3) {
      await addCol('medicines', 'is_quarantined', 'INTEGER NOT NULL DEFAULT 0');
      await addCol('medicines', 'recall_ref', "TEXT NOT NULL DEFAULT ''");
      await addCol('sync_queue', 'buyer_ntn_cnic', "TEXT NOT NULL DEFAULT ''");
      await _createV3Tables(db);
    }
    if (oldV < 4) {
      await _createV4Tables(db);
      await addCol('expenses', 'server_id', 'INTEGER');
      await addCol('customers', 'opening_balance', 'REAL NOT NULL DEFAULT 0');
      await addCol('staff_users', 'username', "TEXT NOT NULL DEFAULT ''");
      await addCol('patients', 'server_id', 'INTEGER');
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
        opening_balance REAL NOT NULL DEFAULT 0,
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
        server_id INTEGER,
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

  Future<void> _createV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        name TEXT NOT NULL,
        drug_license_no TEXT NOT NULL DEFAULT '',
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS controlled_register (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_type TEXT NOT NULL DEFAULT 'SALE',
        invoice_ref TEXT NOT NULL DEFAULT '',
        schedules TEXT NOT NULL DEFAULT '',
        doctor_name TEXT NOT NULL DEFAULT '',
        doctor_pmdc TEXT NOT NULL DEFAULT '',
        patient_name TEXT NOT NULL DEFAULT '',
        patient_contact TEXT NOT NULL DEFAULT '',
        medicine_name TEXT NOT NULL,
        manufacturer TEXT NOT NULL DEFAULT '',
        batch_no TEXT NOT NULL DEFAULT '',
        qty_label TEXT NOT NULL,
        balance_after INTEGER NOT NULL DEFAULT 0,
        approved_by TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS staff_users (
        id INTEGER PRIMARY KEY,
        username TEXT NOT NULL DEFAULT '',
        full_name TEXT NOT NULL,
        role TEXT NOT NULL DEFAULT 'QUALIFIED_PERSON',
        pin TEXT NOT NULL DEFAULT '',
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_adjustments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        medicine_id INTEGER NOT NULL,
        medicine_name TEXT NOT NULL,
        mode TEXT NOT NULL,
        old_qty INTEGER NOT NULL,
        new_qty INTEGER NOT NULL,
        reason TEXT NOT NULL,
        approved_by TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS store_settings (
        id INTEGER PRIMARY KEY,
        store_name TEXT NOT NULL DEFAULT 'PharmaPOS',
        address TEXT NOT NULL DEFAULT '',
        phone TEXT NOT NULL DEFAULT '',
        drug_license_no TEXT NOT NULL DEFAULT '',
        license_expiry TEXT NOT NULL DEFAULT '',
        license_type TEXT NOT NULL DEFAULT 'FORM_9_PHARMACY',
        receipt_footer TEXT NOT NULL DEFAULT 'Thank you for visiting!',
        max_discount REAL NOT NULL DEFAULT 10,
        require_scan INTEGER NOT NULL DEFAULT 0,
        refund_approval INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.rawInsert("INSERT OR IGNORE INTO store_settings (id, store_name) VALUES (1, 'PharmaPOS')");
  }

  Future<void> _createV4Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_mutations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_uuid TEXT NOT NULL UNIQUE,
        endpoint TEXT NOT NULL,
        kind TEXT NOT NULL,
        summary TEXT NOT NULL,
        payload TEXT NOT NULL,
        meta TEXT NOT NULL DEFAULT '{}',
        status TEXT NOT NULL DEFAULT 'PENDING',
        error_msg TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS patients (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        store TEXT,
        name TEXT,
        phone TEXT,
        doctor TEXT,
        valid_until TEXT,
        meds TEXT
      )
    ''');
  }

  /* ---------------- GENERIC APP->WEB MUTATION QUEUE ---------------- */
  Future<void> queueMutation({
    required String clientUuid,
    required String endpoint,
    required String kind,
    required String summary,
    required Map<String, dynamic> payload,
    Map<String, dynamic>? meta,
  }) async {
    final d = await db;
    await d.insert(
      'sync_mutations',
      {
        'client_uuid': clientUuid,
        'endpoint': endpoint,
        'kind': kind,
        'summary': summary,
        'payload': jsonEncode(payload),
        'meta': jsonEncode(meta ?? {}),
        'status': 'PENDING',
        'error_msg': null,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getMutations({String? status}) async {
    final d = await db;
    if (status == null) return d.query('sync_mutations', orderBy: 'id DESC');
    return d.query('sync_mutations', where: 'status = ?', whereArgs: [status], orderBy: 'id ASC');
  }

  Future<void> markMutationSynced(String uuid) async {
    final d = await db;
    await d.update('sync_mutations', {'status': 'SYNCED', 'error_msg': null}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  Future<void> markMutationError(String uuid, String err) async {
    final d = await db;
    await d.update('sync_mutations', {'status': 'ERROR', 'error_msg': err}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  Future<void> setExpenseServerId(int localId, int serverId) async {
    final d = await db;
    await d.update('expenses', {'server_id': serverId}, where: 'id = ?', whereArgs: [localId]);
  }

  Future<void> setSupplierServerId(int localId, int serverId) async {
    final d = await db;
    await d.update('suppliers', {'server_id': serverId}, where: 'id = ?', whereArgs: [localId]);
  }

  Future<void> setPatientServerId(int localId, int serverId) async {
    final d = await db;
    await d.update('patients', {'server_id': serverId}, where: 'id = ?', whereArgs: [localId]);
  }

  /* ---------------- STORE SETTINGS ---------------- */
  Future<Map<String, dynamic>> getStoreSettings() async {
    final d = await db;
    final rows = await d.query('store_settings', where: 'id = 1', limit: 1);
    if (rows.isNotEmpty) return rows.first;
    return {'id': 1, 'store_name': 'PharmaPOS', 'address': '', 'phone': '', 'drug_license_no': '', 'license_expiry': '', 'license_type': 'FORM_9_PHARMACY', 'receipt_footer': 'Thank you for visiting!', 'max_discount': 10.0, 'require_scan': 0, 'refund_approval': 1};
  }

  Future<void> saveStoreSettings(Map<String, dynamic> s) async {
    final d = await db;
    await d.insert(
      'store_settings',
      {
        'id': 1,
        'store_name': (s['store_name'] ?? 'PharmaPOS').toString(),
        'address': (s['address'] ?? '').toString(),
        'phone': (s['phone'] ?? '').toString(),
        'drug_license_no': (s['drug_license_no'] ?? '').toString(),
        'license_expiry': (s['license_expiry'] ?? '').toString(),
        'license_type': (s['license_type'] ?? 'FORM_9_PHARMACY').toString(),
        'receipt_footer': (s['receipt_footer'] ?? 'Thank you for visiting!').toString(),
        'max_discount': _asDouble(s['max_discount'], 10),
        'require_scan': _asBoolInt(s['require_scan']),
        'refund_approval': _asBoolInt(s['refund_approval']),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /* ---------------- STAFF / QUALIFIED PERSONS ---------------- */
  Future<void> replaceQualifiedPersons(List<Map<String, dynamic>> qps) async {
    final d = await db;
    for (final q in qps) {
      final uid = _asInt(q['id']);
      final uname = (q['username'] ?? '').toString();
      await d.insert(
        'staff_users',
        {
          'id': uid,
          'username': uname,
          'full_name': (q['full_name'] ?? '').toString(),
          'role': (q['role'] ?? 'QUALIFIED_PERSON').toString(),
          'is_active': q.containsKey('is_active') ? _asBoolInt(q['is_active']) : 1,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await d.update(
        'staff_users',
        {
          if (uname.isNotEmpty) 'username': uname,
          'full_name': (q['full_name'] ?? '').toString(),
          'role': (q['role'] ?? 'QUALIFIED_PERSON').toString(),
          'is_active': q.containsKey('is_active') ? _asBoolInt(q['is_active']) : 1,
        },
        where: 'id = ?',
        whereArgs: [uid],
      );
    }
  }

  Future<List<Map<String, dynamic>>> getQualifiedPersons() async {
    final d = await db;
    return d.query('staff_users', where: "is_active = 1 AND role IN ('QUALIFIED_PERSON','ADMIN')", orderBy: 'full_name ASC');
  }

  Future<List<Map<String, dynamic>>> getAllStaff() async {
    final d = await db;
    return d.query('staff_users', orderBy: 'full_name ASC');
  }

  Future<int> saveLocalStaff({int? id, String username = '', required String fullName, required String role, required String pin, bool active = true}) async {
    final d = await db;
    var uid = id;
    if (uid == null) {
      final r = await d.rawQuery('SELECT MIN(id) AS m FROM staff_users');
      final minId = _asInt(r.first['m']);
      uid = minId < 0 ? minId - 1 : -1;
    }
    await d.insert(
      'staff_users',
      {'id': uid, 'username': username.trim(), 'full_name': fullName.trim(), 'role': role, 'pin': pin.trim(), 'is_active': active ? 1 : 0},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return uid;
  }

  /* ---------------- SUPPLIERS ---------------- */
  Future<void> replaceSuppliers(List<Map<String, dynamic>> list) async {
    final d = await db;
    for (final s in list) {
      final sid = _asInt(s['id']);
      final exist = await d.query('suppliers', where: 'server_id = ?', whereArgs: [sid], limit: 1);
      final row = {
        'server_id': sid,
        'name': (s['name'] ?? '').toString(),
        'drug_license_no': (s['drug_license_no'] ?? '').toString(),
        'phone': (s['phone'] ?? '').toString(),
        'address': (s['address'] ?? '').toString(),
        'created_at': DateTime.now().toIso8601String(),
      };
      if (exist.isEmpty) {
        await d.insert('suppliers', row);
      } else {
        await d.update('suppliers', row, where: 'id = ?', whereArgs: [exist.first['id']]);
      }
    }
  }

  Future<List<Map<String, dynamic>>> getSuppliers() async {
    final d = await db;
    return d.query('suppliers', orderBy: 'name ASC');
  }

  Future<int> saveSupplier({int? id, required String name, String license = '', String phone = '', String address = ''}) async {
    final d = await db;
    final row = {'name': name.trim(), 'drug_license_no': license.trim(), 'phone': phone.trim(), 'address': address.trim(), 'created_at': DateTime.now().toIso8601String()};
    if (id != null) {
      await d.update('suppliers', row, where: 'id = ?', whereArgs: [id]);
      return id;
    }
    return d.insert('suppliers', row);
  }

  /* ---------------- MEDICINES & QUARANTINE ---------------- */
  Future<void> replaceMedicines(List<Map<String, dynamic>> items) async {
    final d = await db;
    await d.transaction((txn) async {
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
            'is_quarantined': _asBoolInt(m['is_quarantined']),
            'recall_ref': (m['recall_ref'] ?? '').toString(),
            'sync_status': 'SYNCED',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<int> saveLocalMedicine({int? existingId, required Map<String, dynamic> med, required String clientUuid, required Map<String, dynamic> apiPayload}) async {
    final d = await db;
    var localId = existingId;
    if (localId == null) {
      final res = await d.rawQuery('SELECT MIN(id) AS m FROM medicines');
      final minId = _asInt(res.first['m']);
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

  Future<void> deleteLocalMedicine(int id) async {
    final d = await db;
    await d.delete('medicines', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> adjustStock({
    required int medicineId,
    required String medicineName,
    required String mode,
    required int oldQty,
    required int newQty,
    required String reason,
    String approvedBy = '',
  }) async {
    final d = await db;
    await d.update('medicines', {'stock': newQty < 0 ? 0 : newQty}, where: 'id = ?', whereArgs: [medicineId]);
    await d.insert('stock_adjustments', {
      'medicine_id': medicineId,
      'medicine_name': medicineName,
      'mode': mode,
      'old_qty': oldQty,
      'new_qty': newQty < 0 ? 0 : newQty,
      'reason': reason,
      'approved_by': approvedBy,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getStockAdjustments() async {
    final d = await db;
    return d.query('stock_adjustments', orderBy: 'id DESC', limit: 100);
  }

  Future<void> setQuarantine(int medicineId, bool quarantined, String ref) async {
    final d = await db;
    await d.update('medicines', {'is_quarantined': quarantined ? 1 : 0, 'recall_ref': ref}, where: 'id = ?', whereArgs: [medicineId]);
  }

  Future<List<Map<String, dynamic>>> getMedicines({String query = ''}) async {
    final d = await db;
    final q = query.trim();
    if (q.isEmpty) return d.query('medicines', orderBy: 'name ASC');
    final like = '%$q%';
    return d.query(
      'medicines',
      where: 'name LIKE ? OR generic_name LIKE ? OR strength LIKE ? OR gtin LIKE ? OR rack LIKE ? OR fefo_batch LIKE ? OR manufacturer LIKE ?',
      whereArgs: [like, like, like, like, like, like, like],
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
      // Rewrite any queued sales or receiving entries that referenced the temporary negative ID.
      await _rewritePendingMedId(d, localId, serverId);
    } else {
      await d.update('medicines', {'sync_status': 'SYNCED'}, where: 'id = ?', whereArgs: [localId]);
    }
  }

  Future<void> _rewritePendingMedId(Database d, int localId, int serverId) async {
    for (final s in await d.query('sync_queue', where: "status = 'PENDING'")) {
      try {
        final payload = jsonDecode(s['payload'].toString()) as Map<String, dynamic>;
        final items = payload['items'] as List?;
        var changed = false;
        if (items != null) {
          for (final it in items) {
            if (it is Map && _asInt(it['medicine_id']) == localId) {
              it['medicine_id'] = serverId;
              changed = true;
            }
          }
        }
        if (changed) {
          await d.update('sync_queue', {'payload': jsonEncode(payload)}, where: 'id = ?', whereArgs: [s['id']]);
        }
      } catch (_) {}
    }
    for (final r in await d.query('receiving_queue', where: "status = 'PENDING'")) {
      try {
        final payload = jsonDecode(r['payload'].toString()) as Map<String, dynamic>;
        final lines = payload['lines'] as List?;
        var changed = false;
        if (lines != null) {
          for (final ln in lines) {
            if (ln is Map && _asInt(ln['medicine_id']) == localId) {
              ln['medicine_id'] = serverId;
              changed = true;
            }
          }
        }
        if (changed) {
          await d.update('receiving_queue', {'payload': jsonEncode(payload)}, where: 'id = ?', whereArgs: [r['id']]);
        }
      } catch (_) {}
    }
    for (final m in await d.query('sync_mutations', where: "status = 'PENDING'")) {
      try {
        final payload = jsonDecode(m['payload'].toString()) as Map<String, dynamic>;
        var changed = false;
        if (_asInt(payload['medicine_id']) == localId) {
          payload['medicine_id'] = serverId;
          changed = true;
        }
        if (m['endpoint'] == '/api/medicines/delete' && _asInt(payload['id']) == localId) {
          payload['id'] = serverId;
          changed = true;
        }
        if (changed) {
          await d.update('sync_mutations', {'payload': jsonEncode(payload)}, where: 'id = ?', whereArgs: [m['id']]);
        }
      } catch (_) {}
    }
  }

  Future<int> errorCount() async {
    final d = await db;
    Future<int> cnt(String table, String col) async =>
        sqflite.Sqflite.firstIntValue(await d.rawQuery("SELECT COUNT(*) FROM $table WHERE $col = 'ERROR'")) ?? 0;
    return await cnt('sync_queue', 'status') +
        await cnt('pending_medicines', 'status') +
        await cnt('receiving_queue', 'status') +
        await cnt('temperature_logs', 'status') +
        await cnt('sync_mutations', 'status');
  }

  Future<void> markMedicineError(String uuid, String err) async {
    final d = await db;
    await d.update('pending_medicines', {'status': 'ERROR', 'error_msg': err}, where: 'client_uuid = ?', whereArgs: [uuid]);
  }

  /* ---------------- CONTROLLED DRUG REGISTER ---------------- */
  Future<void> logControlledEntry(Map<String, dynamic> row) async {
    final d = await db;
    await d.insert('controlled_register', {
      'entry_type': (row['entry_type'] ?? 'SALE').toString(),
      'invoice_ref': (row['invoice_ref'] ?? '').toString(),
      'schedules': (row['schedules'] ?? '').toString(),
      'doctor_name': (row['doctor_name'] ?? '').toString(),
      'doctor_pmdc': (row['doctor_pmdc'] ?? '').toString(),
      'patient_name': (row['patient_name'] ?? '').toString(),
      'patient_contact': (row['patient_contact'] ?? '').toString(),
      'medicine_name': (row['medicine_name'] ?? '').toString(),
      'manufacturer': (row['manufacturer'] ?? '').toString(),
      'batch_no': (row['batch_no'] ?? '').toString(),
      'qty_label': (row['qty_label'] ?? '').toString(),
      'balance_after': _asInt(row['balance_after']),
      'approved_by': (row['approved_by'] ?? '').toString(),
      'note': (row['note'] ?? '').toString(),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getControlledRegister({String query = ''}) async {
    final d = await db;
    if (query.trim().isEmpty) return d.query('controlled_register', orderBy: 'id DESC', limit: 200);
    final like = '%${query.trim()}%';
    return d.query(
      'controlled_register',
      where: 'medicine_name LIKE ? OR patient_name LIKE ? OR doctor_name LIKE ? OR batch_no LIKE ?',
      whereArgs: [like, like, like, like],
      orderBy: 'id DESC',
    );
  }

  Future<void> seedDemoCatalog() async {
    await replaceMedicines([
      {'id': 1, 'name': 'Panadol Extended', 'strength': '665mg', 'generic_name': 'Paracetamol', 'manufacturer': 'GSK', 'dosage_form': 'Tablet', 'rack': 'A-1', 'gtin': '08964000010011', 'base_unit': 'Tablet', 'units_per_strip': 10, 'strips_per_box': 2, 'mrp': 1530.10, 'cost': 1280.00, 'stock': 40, 'reorder_level': 15, 'fefo_batch': 'PND-2601', 'fefo_expiry': '2028-06-30'},
      {'id': 2, 'name': 'Glucophage XR', 'strength': '500mg', 'generic_name': 'Metformin Hydrochloride', 'manufacturer': 'Merck', 'dosage_form': 'Tablet', 'rack': 'B-2', 'gtin': '08964000010028', 'base_unit': 'Tablet', 'units_per_strip': 10, 'strips_per_box': 3, 'mrp': 450.00, 'cost': 365.00, 'stock': 35, 'reorder_level': 15, 'fefo_batch': 'GLU-2604', 'fefo_expiry': '2027-12-31'},
      {'id': 3, 'name': 'Rigix Tab', 'strength': '10mg', 'generic_name': 'Cetirizine', 'manufacturer': 'AGP', 'dosage_form': 'Tablet', 'rack': 'A-3', 'gtin': '08964000010035', 'base_unit': 'Tablet', 'units_per_strip': 10, 'strips_per_box': 1, 'mrp': 220.00, 'cost': 180.00, 'stock': 8, 'reorder_level': 12, 'fefo_batch': 'RGX-2608', 'fefo_expiry': '2027-02-28', 'is_schedule_b': 1},
      {'id': 4, 'name': 'Xobix', 'strength': '7.5mg', 'generic_name': 'Meloxicam', 'manufacturer': 'Hilton', 'dosage_form': 'Tablet', 'rack': 'A-1', 'gtin': '08964000010042', 'base_unit': 'Tablet', 'units_per_strip': 10, 'strips_per_box': 2, 'mrp': 397.00, 'cost': 320.00, 'stock': 19, 'reorder_level': 10, 'fefo_batch': 'XBX-2511', 'fefo_expiry': '2028-02-28'},
      {'id': 5, 'name': 'Hand Sanitizer', 'strength': '60ml', 'generic_name': 'Antiseptic Gel', 'manufacturer': 'General', 'dosage_form': 'Sanitizer', 'rack': 'A-2', 'gtin': '08964000010059', 'base_unit': 'Piece', 'units_per_strip': 1, 'strips_per_box': 1, 'mrp': 150.00, 'cost': 105.00, 'stock': 3, 'reorder_level': 10, 'fefo_batch': 'HS-2602', 'fefo_expiry': '2028-11-30'},
      {'id': 6, 'name': 'Insulin Mixtard', 'strength': '100IU', 'generic_name': 'Human Insulin', 'manufacturer': 'Novo Nordisk', 'dosage_form': 'Injection', 'rack': 'F-1', 'gtin': '08964000010066', 'base_unit': 'Vial', 'units_per_strip': 1, 'strips_per_box': 1, 'mrp': 980.00, 'cost': 840.00, 'stock': 6, 'reorder_level': 4, 'fefo_batch': 'INS-2610', 'fefo_expiry': '2027-03-15', 'requires_cold_chain': 1, 'needs_rx': 1},
    ]);
    await saveLocalStaff(id: 1, fullName: 'Demo Pharmacist', role: 'QUALIFIED_PERSON', pin: '1234');
    await saveSupplier(name: 'Allied Distributors', license: 'DL-45210', phone: '0300-1234567', address: 'Lahore');
  }

  /* ---------------- SERVER SNAPSHOT ---------------- */
  Future<void> importServerData(Map<String, dynamic> data) async {
    final d = await db;
    List<Map<String, dynamic>> list(String k) => ((data[k] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    await d.transaction((txn) async {
      for (final s in list('sales')) {
        final uuid = (s['client_uuid'] ?? 'srv-${s['id']}').toString();
        final items = ((s['items'] as List?) ?? []).map((e) {
          final i = Map<String, dynamic>.from(e as Map);
          final label = (i['qty_label'] ?? '').toString();
          final m = RegExp(r'^(\d+)\s*x?\s*(.*)$').firstMatch(label);
          return {
            'medicine_id': _asInt(i['medicine_id']),
            'name': '${i['name']} ${i['strength'] ?? ''}'.trim(),
            'qty': m == null ? _asInt(i['qty_base']) : int.parse(m.group(1)!),
            'unit': m == null ? label : m.group(2),
            'base_qty': _asInt(i['qty_base']),
            'line_total': _asDouble(i['line_total']),
          };
        }).toList();
        final row = {
          'client_uuid': uuid,
          'kind': 'sale',
          'summary': items.map((i) => i['name']).join(', '),
          'total': _asDouble(s['total']),
          'discount': _asDouble(s['discount']),
          'payment_method': (s['payment_method'] ?? 'CASH').toString(),
          'customer_name': (s['customer_name'] ?? 'Walk-in Customer').toString(),
          'status': 'SYNCED',
          'server_ref': s['invoice_no']?.toString(),
          'created_at': s['created_at'].toString().replaceFirst(' ', 'T'),
        };
        // Bills made on this device keep their own line details.
        final old = await txn.query('sync_queue', where: 'client_uuid = ?', whereArgs: [uuid], limit: 1);
        if (old.isEmpty) {
          await txn.insert('sync_queue', {...row, 'payload': jsonEncode({'items': items, 'paid': s['paid']})});
        } else {
          await txn.update('sync_queue', {'status': 'SYNCED', 'server_ref': row['server_ref'], 'error_msg': null}, where: 'client_uuid = ?', whereArgs: [uuid]);
        }
      }

      final seen = <String, int>{};
      String key(Object? inv, Object? med, Object? qty) => '$inv|${_asInt(med)}|${_asInt(qty)}';
      for (final r in await txn.query('returns_log')) {
        final k = key(r['invoice_ref'], r['medicine_id'], r['qty_base']);
        seen[k] = (seen[k] ?? 0) + 1;
      }
      for (final r in list('returns')) {
        final k = key(r['invoice_no'], r['medicine_id'], r['qty_base']);
        if ((seen[k] ?? 0) > 0) {
          seen[k] = seen[k]! - 1;
          continue;
        }
        await txn.insert('returns_log', {
          'sale_uuid': 'srv',
          'invoice_ref': r['invoice_no'].toString(),
          'medicine_id': _asInt(r['medicine_id']),
          'item_name': r['name'].toString(),
          'qty_base': _asInt(r['qty_base']),
          'refund': _asDouble(r['refund_amount']),
          'reason': (r['reason'] ?? '').toString(),
          'restock': 1,
          'created_at': r['created_at'].toString().replaceFirst(' ', 'T'),
        });
      }

      // Existing customers must also get the server's current udhar balance, name & phone.
      for (final c in list('customers')) {
        await txn.update(
          'customers',
          {'name': (c['name'] ?? '').toString(), 'phone': (c['phone'] ?? '').toString(), 'balance': _asDouble(c['balance']), 'sync_status': 'SYNCED'},
          where: 'server_id = ?',
          whereArgs: [_asInt(c['id'])],
        );
      }

      // Sync expenses from web DB cleanly (matching by server_id first, then by category+amount+spent_on+note).
      final srvExpenses = list('expenses');
      if (srvExpenses.isNotEmpty) {
        final bySrv = <int, int>{};
        final byKey = <String, int>{};
        for (final ex in await txn.query('expenses')) {
          final sid = _asInt(ex['server_id']);
          if (sid > 0) bySrv[sid] = _asInt(ex['id']);
          final k = '${ex['category']}|${_asDouble(ex['amount']).toStringAsFixed(2)}|${ex['spent_on']}|${ex['note']}';
          byKey[k] = _asInt(ex['id']);
        }
        for (final ex in srvExpenses) {
          final sid = _asInt(ex['id']);
          final cat = (ex['category'] ?? 'Other').toString();
          final amt = _asDouble(ex['amount']);
          final spent = (ex['spent_on'] ?? '').toString();
          final note = (ex['note'] ?? '').toString();
          final k = '$cat|${amt.toStringAsFixed(2)}|$spent|$note';
          final row = {'server_id': sid > 0 ? sid : null, 'category': cat, 'amount': amt, 'spent_on': spent, 'note': note};
          if (sid > 0 && bySrv.containsKey(sid)) {
            await txn.update('expenses', row, where: 'id = ?', whereArgs: [bySrv[sid]]);
          } else if (byKey.containsKey(k)) {
            await txn.update('expenses', row, where: 'id = ?', whereArgs: [byKey[k]]);
            if (sid > 0) bySrv[sid] = byKey[k]!;
          } else {
            final newId = await txn.insert('expenses', {...row, 'created_at': DateTime.now().toIso8601String()});
            if (sid > 0) bySrv[sid] = newId;
            byKey[k] = newId;
          }
        }
      }

      // Sync controlled drug register entries from web DB cleanly.
      final srvReg = list('controlled_register');
      if (srvReg.isNotEmpty) {
        final regKeys = <String>{};
        for (final r in await txn.query('controlled_register')) {
          regKeys.add('${r['invoice_ref']}|${r['medicine_name']}|${r['batch_no']}|${r['qty_label']}|${r['created_at']}');
        }
        for (final r in srvReg) {
          final inv = (r['invoice_no'] ?? '').toString();
          final medName = (r['medicine_name'] ?? '').toString();
          final batch = (r['batch_no'] ?? '').toString();
          final qtyLbl = (r['qty_label'] ?? '').toString();
          final soldAt = (r['sold_at'] ?? '').toString().replaceFirst(' ', 'T');
          final k = '$inv|$medName|$batch|$qtyLbl|$soldAt';
          if (regKeys.add(k)) {
            await txn.insert('controlled_register', {
              'entry_type': (r['entry_type'] ?? 'SALE').toString(),
              'invoice_ref': inv,
              'schedules': (r['schedules'] ?? '').toString(),
              'doctor_name': (r['prescriber_name'] ?? '').toString(),
              'doctor_pmdc': (r['prescriber_reg_no'] ?? '').toString(),
              'patient_name': (r['patient_name'] ?? '').toString(),
              'patient_contact': (r['patient_contact'] ?? '').toString(),
              'medicine_name': medName,
              'manufacturer': (r['manufacturer'] ?? '').toString(),
              'batch_no': batch,
              'qty_label': qtyLbl,
              'balance_after': _asInt(r['balance_after']),
              'approved_by': (r['approved_by'] ?? '').toString(),
              'note': (r['note'] ?? '').toString(),
              'created_at': soldAt.isEmpty ? DateTime.now().toIso8601String() : soldAt,
            });
          }
        }
      }
    });
    await mergeServerCustomers(list('customers'));

    // Sync customer_ledger entries after customers exist locally so server_id maps cleanly.
    final srvLedger = list('customer_ledger');
    if (srvLedger.isNotEmpty) {
      final custRows = await d.query('customers', where: 'server_id IS NOT NULL');
      final mapId = <int, int>{for (final c in custRows) _asInt(c['server_id']): _asInt(c['id'])};
      final existingKeys = <String>{};
      for (final l in await d.query('customer_ledger')) {
        existingKeys.add('${l['customer_id']}|${_asDouble(l['amount']).toStringAsFixed(2)}|${l['note']}|${l['created_at'].toString().substring(0, l['created_at'].toString().length >= 16 ? 16 : l['created_at'].toString().length)}');
      }
      for (final l in srvLedger) {
        final localCid = mapId[_asInt(l['customer_id'])];
        if (localCid == null) continue;
        final at = (l['created_at'] ?? '').toString().replaceFirst(' ', 'T');
        final atKey = at.length >= 16 ? at.substring(0, 16) : at;
        final note = (l['note'] ?? '').toString();
        final amt = _asDouble(l['amount']);
        final k = '$localCid|${amt.toStringAsFixed(2)}|$note|$atKey';
        if (existingKeys.add(k)) {
          await d.insert('customer_ledger', {'customer_id': localCid, 'amount': amt, 'note': note, 'created_at': at});
        }
      }
    }

    await replaceSuppliers(list('suppliers'));
    if (data['users'] is List && (data['users'] as List).isNotEmpty) {
      await replaceQualifiedPersons(list('users'));
    } else {
      await replaceQualifiedPersons(list('qps'));
    }
    if (data['store'] is Map) await saveStoreSettings(Map<String, dynamic>.from(data['store'] as Map));

    // Sync patients from web DB cleanly.
    final srvPatients = list('patients');
    if (srvPatients.isNotEmpty) {
      final storeName = ((data['store'] as Map?)?['store_name'] ?? 'PharmaPOS').toString();
      for (final pt in srvPatients) {
        final sid = _asInt(pt['id']);
        if (sid <= 0) continue;
        final row = {
          'server_id': sid,
          'store': storeName,
          'name': (pt['name'] ?? '').toString(),
          'phone': (pt['phone'] ?? '').toString(),
          'doctor': (pt['doctor_name'] ?? '').toString(),
          'valid_until': (pt['valid_until'] ?? '').toString(),
          'meds': jsonEncode(pt['meds'] is Map ? pt['meds'] : {}),
        };
        final exist = await d.query('patients', where: 'server_id = ?', whereArgs: [sid], limit: 1);
        if (exist.isEmpty) {
          await d.insert('patients', row);
        } else {
          await d.update('patients', row, where: 'id = ?', whereArgs: [exist.first['id']]);
        }
      }
    }
  }

  /* ---------------- SALES / RETURNS ---------------- */
  Future<void> queueSale({
    required String clientUuid,
    required String summary,
    required double total,
    required double discount,
    required String paymentMethod,
    required String customerName,
    String buyerNtn = '',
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
      'buyer_ntn_cnic': buyerNtn,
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
        if (baseQty > 0) await txn.rawUpdate('UPDATE medicines SET stock = MAX(0, stock - ?) WHERE id = ?', [baseQty, id]);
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
    if (updates.isNotEmpty) await d.update('medicines', updates, where: 'id = ?', whereArgs: [medId]);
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
    if (restock && qtyBase > 0) await d.rawUpdate('UPDATE medicines SET stock = stock + ? WHERE id = ?', [qtyBase, medicineId]);
  }

  Future<List<Map<String, dynamic>>> getReturns() async {
    final d = await db;
    return d.query('returns_log', orderBy: 'id DESC', limit: 200);
  }

  /* ---------------- CUSTOMERS & UDHAR ---------------- */
  Future<void> mergeServerCustomers(List<Map<String, dynamic>> list) async {
    final d = await db;
    for (final c in list) {
      final sid = _asInt(c['id']);
      if (sid <= 0) continue;
      final row = {
        'server_id': sid,
        'name': (c['name'] ?? '').toString(),
        'phone': (c['phone'] ?? '').toString(),
        'balance': _asDouble(c['balance']),
        'sync_status': 'SYNCED',
      };
      final exist = await d.query('customers', where: 'server_id = ?', whereArgs: [sid], limit: 1);
      if (exist.isEmpty) {
        await d.insert('customers', {...row, 'created_at': DateTime.now().toIso8601String()});
      } else {
        await d.update('customers', row, where: 'id = ?', whereArgs: [exist.first['id']]);
      }
    }
  }

  Future<int> addCustomer({required String name, String phone = '', double opening = 0}) async {
    final d = await db;
    final id = await d.insert('customers', {
      'name': name.trim(),
      'phone': phone.trim(),
      'balance': opening,
      'opening_balance': opening,
      'sync_status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    });
    if (opening > 0) {
      await d.insert('customer_ledger', {'customer_id': id, 'amount': opening, 'note': 'Previous balance', 'created_at': DateTime.now().toIso8601String()});
    }
    return id;
  }

  Future<void> addLedgerEntry({required int customerId, required double amount, required String note}) async {
    final d = await db;
    await d.insert('customer_ledger', {'customer_id': customerId, 'amount': amount, 'note': note.trim(), 'created_at': DateTime.now().toIso8601String()});
    await d.rawUpdate('UPDATE customers SET balance = balance + ? WHERE id = ?', [amount, customerId]);
  }

  Future<List<Map<String, dynamic>>> getCustomers({String? syncStatus}) async {
    final d = await db;
    if (syncStatus != null) return d.query('customers', where: 'sync_status = ?', whereArgs: [syncStatus], orderBy: 'id ASC');
    return d.query('customers', orderBy: 'balance DESC, name ASC');
  }

  Future<List<Map<String, dynamic>>> getCustomerLedger(int customerId) async {
    final d = await db;
    return d.query('customer_ledger', where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'id DESC', limit: 30);
  }

  Future<void> markCustomerSynced(int localId, int serverId) async {
    final d = await db;
    await d.update('customers', {'server_id': serverId, 'sync_status': 'SYNCED'}, where: 'id = ?', whereArgs: [localId]);
    // Rewrite any queued offline Udhar sales referencing this local customer ID.
    for (final s in await d.query('sync_queue', where: "status = 'PENDING'")) {
      try {
        final payload = jsonDecode(s['payload'].toString()) as Map<String, dynamic>;
        if (_asInt(payload['local_customer_id']) == localId) {
          payload['customer_id'] = serverId.toString();
          await d.update('sync_queue', {'payload': jsonEncode(payload)}, where: 'id = ?', whereArgs: [s['id']]);
        }
      } catch (_) {}
    }
    // Rewrite any queued customer ledger mutations referencing this local customer ID.
    for (final m in await d.query('sync_mutations', where: "status = 'PENDING'")) {
      try {
        final meta = jsonDecode(m['meta'].toString()) as Map<String, dynamic>;
        if (_asInt(meta['local_customer_id']) == localId) {
          final payload = jsonDecode(m['payload'].toString()) as Map<String, dynamic>;
          payload['customer_id'] = serverId;
          await d.update('sync_mutations', {'payload': jsonEncode(payload)}, where: 'id = ?', whereArgs: [m['id']]);
        }
      } catch (_) {}
    }
  }

  /* ---------------- EXPENSES & RECEIVING ---------------- */
  Future<int> addExpense({required String category, required double amount, required String spentOn, required String note, int? serverId}) async {
    final d = await db;
    return d.insert('expenses', {'server_id': serverId, 'category': category, 'amount': amount, 'spent_on': spentOn, 'note': note.trim(), 'created_at': DateTime.now().toIso8601String()});
  }

  Future<void> deleteExpense(int id) async {
    final d = await db;
    await d.delete('expenses', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> getExpenses() async {
    final d = await db;
    return d.query('expenses', orderBy: 'spent_on DESC, id DESC', limit: 200);
  }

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
  Future<void> addTemperature({required String clientUuid, required String zone, required double readingC, required String note}) async {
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
    if (status == null) return d.query('temperature_logs', orderBy: 'id DESC', limit: 200);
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

  /* ---------------- REPORTS & BACKUP ---------------- */
  Future<Map<String, dynamic>> profitReport(String monthPrefix, {bool compare = true}) async {
    final products = <String, Map<String, double>>{};
    final d = await db;
    final sales = await d.query('sync_queue');
    final meds = {for (final m in await d.query('medicines')) _asInt(m['id']): m};
    var totalSales = 0.0;
    var estCost = 0.0;
    final byCompany = <String, double>{};
    final byPayment = <String, double>{};
    final topMeds = <String, double>{};

    for (final s in sales) {
      if (!s['created_at'].toString().startsWith(monthPrefix)) continue;
      final tot = _asDouble(s['total']);
      totalSales += tot;
      final pm = (s['payment_method'] ?? 'CASH').toString();
      byPayment[pm] = (byPayment[pm] ?? 0) + tot;
      try {
        final p = jsonDecode(s['payload'].toString()) as Map<String, dynamic>;
        for (final raw in (p['items'] as List? ?? [])) {
          final it = raw as Map<String, dynamic>;
          final mid = _asInt(it['medicine_id']);
          final m = meds[mid];
          final baseQty = _asInt(it['base_qty'], 1);
          final ups = _asInt(m?['units_per_strip'], 1);
          final spb = _asInt(m?['strips_per_box'], 1);
          final unitCost = (ups * spb) > 0 ? _asDouble(m?['cost']) / (ups * spb) : 0.0;
          final unitMrp = (ups * spb) > 0 ? _asDouble(m?['mrp']) / (ups * spb) : 0.0;
          estCost += unitCost * baseQty;
          final co = (m?['manufacturer'] ?? 'General').toString();
          final nm = (it['name'] ?? m?['name'] ?? 'Item').toString();
          final rev = unitMrp * baseQty;
          byCompany[co] = (byCompany[co] ?? 0) + rev;
          topMeds[nm] = (topMeds[nm] ?? 0) + rev;
          final own = products.putIfAbsent(co, () => <String, double>{});
          own[nm] = (own[nm] ?? 0) + rev;
        }
      } catch (_) {}
    }

    var expenses = 0.0;
    for (final e in await d.query('expenses')) {
      if (e['spent_on'].toString().startsWith(monthPrefix)) expenses += _asDouble(e['amount']);
    }

    var previous = <String, double>{};
    final month = DateTime.tryParse('$monthPrefix-01');
    if (compare && month != null) {
      final before = DateTime(month.year, month.month - 1).toIso8601String().substring(0, 7);
      previous = (await profitReport(before, compare: false))['by_company'] as Map<String, double>;
    }

    return {
      'company_products': products,
      'previous_by_company': previous,
      'sales': totalSales,
      'cost': estCost,
      'gross': totalSales - estCost,
      'expenses': expenses,
      'net': totalSales - estCost - expenses,
      'by_company': byCompany,
      'by_payment': byPayment,
      'top_meds': topMeds,
    };
  }

  Future<String> exportFullBackupJson() async {
    final d = await db;
    final out = <String, dynamic>{
      'exported_at': DateTime.now().toIso8601String(),
      'store_settings': await d.query('store_settings'),
      'medicines': await d.query('medicines'),
      'suppliers': await d.query('suppliers'),
      'customers': await d.query('customers'),
      'customer_ledger': await d.query('customer_ledger'),
      'expenses': await d.query('expenses'),
      'sales': await d.query('sync_queue'),
      'returns': await d.query('returns_log'),
      'receiving': await d.query('receiving_queue'),
      'controlled_register': await d.query('controlled_register'),
      'stock_adjustments': await d.query('stock_adjustments'),
      'temperature_logs': await d.query('temperature_logs'),
    };
    return const JsonEncoder.withIndent('  ').convert(out);
  }

  Future<int> pendingCount() async {
    final d = await db;
    Future<int> cnt(String table, String col) async =>
        sqflite.Sqflite.firstIntValue(await d.rawQuery("SELECT COUNT(*) FROM $table WHERE $col = 'PENDING'")) ?? 0;
    return await cnt('sync_queue', 'status') +
        await cnt('pending_medicines', 'status') +
        await cnt('receiving_queue', 'status') +
        await cnt('customers', 'sync_status') +
        await cnt('temperature_logs', 'status') +
        await cnt('sync_mutations', 'status');
  }

  Future<void> retryErrors() async {
    final d = await db;
    await d.update('sync_queue', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
    await d.update('pending_medicines', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
    await d.update('receiving_queue', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
    await d.update('temperature_logs', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
    await d.update('sync_mutations', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
  }

  Future<void> clearSyncedHistory() async {
    final d = await db;
    await d.delete('sync_queue', where: "status = 'SYNCED'");
    await d.delete('pending_medicines', where: "status = 'SYNCED'");
    await d.delete('receiving_queue', where: "status = 'SYNCED'");
    await d.delete('temperature_logs', where: "status = 'SYNCED'");
    await d.delete('sync_mutations', where: "status = 'SYNCED'");
  }

  Future<Map<String, dynamic>> dashboardStats({int periodDays = 1}) async {
    final d = await db;
    final cutoff = DateTime.now().subtract(Duration(days: periodDays - 1));
    final cutoffStr = DateTime(cutoff.year, cutoff.month, cutoff.day).toIso8601String().substring(0, 10);
    final monthPrefix = DateTime.now().toIso8601String().substring(0, 7);

    final sales = await d.query('sync_queue');
    var periodRev = 0.0;
    var periodBills = 0;
    var monthRev = 0.0;
    final byPayment = <String, double>{};
    final daily = <String, double>{};
    for (var i = 6; i >= 0; i--) {
      final dt = DateTime.now().subtract(Duration(days: i));
      daily[dt.toIso8601String().substring(0, 10)] = 0.0;
    }
    for (final s in sales) {
      final day = s['created_at'].toString().substring(0, 10);
      final tot = _asDouble(s['total']);
      if (day.compareTo(cutoffStr) >= 0) {
        periodRev += tot;
        periodBills++;
        final pm = (s['payment_method'] ?? 'CASH').toString();
        byPayment[pm] = (byPayment[pm] ?? 0) + tot;
      }
      if (day.startsWith(monthPrefix)) monthRev += tot;
      if (daily.containsKey(day)) daily[day] = daily[day]! + tot;
    }

    final exps = await d.query('expenses');
    var periodExp = 0.0;
    var monthExp = 0.0;
    for (final e in exps) {
      final dt = e['spent_on'].toString();
      final amt = _asDouble(e['amount']);
      if (dt.compareTo(cutoffStr) >= 0) periodExp += amt;
      if (dt.startsWith(monthPrefix)) monthExp += amt;
    }

    var totalRefunds = 0.0;
    for (final r in await d.query('returns_log')) {
      if (r['created_at'].toString().substring(0, 10).compareTo(cutoffStr) >= 0) totalRefunds += _asDouble(r['refund']);
    }

    var totalUdhar = 0.0;
    for (final c in await d.query('customers')) {
      final b = _asDouble(c['balance']);
      if (b > 0) totalUdhar += b;
    }

    final meds = await d.query('medicines');
    var lowStock = 0, outStock = 0, expiring = 0, quarantined = 0;
    final soonCutoff = DateTime.now().add(const Duration(days: 90));
    for (final m in meds) {
      if (_asInt(m['is_quarantined']) == 1) quarantined++;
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
      'today_rev': periodRev,
      'today_bills': periodBills,
      'month_rev': monthRev,
      'today_exp': periodExp,
      'month_exp': monthExp,
      'refunds': totalRefunds,
      'udhar': totalUdhar,
      'med_count': meds.length,
      'low_stock': lowStock,
      'out_stock': outStock,
      'expiring': expiring,
      'quarantined': quarantined,
      'daily': daily,
      'by_payment': byPayment,
    };
  }

  static int _asInt(dynamic v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is double) return v.round();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }

  static double _asDouble(dynamic v, [double fallback = 0.0]) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? fallback;
  }

  static int _asBoolInt(dynamic v) => (v == true || v == 1 || v == '1') ? 1 : 0;
}

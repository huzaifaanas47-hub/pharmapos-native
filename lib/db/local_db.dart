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
        options: OpenDatabaseOptions(version: 1, onCreate: _onCreate),
      );
    }
    final dir = await sqflite.getDatabasesPath();
    final path = p.join(dir, 'pharmapos_offline.db');
    return sqflite.openDatabase(
      path,
      version: 1,
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE medicines (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        generic_name TEXT NOT NULL DEFAULT '',
        strength TEXT NOT NULL DEFAULT '',
        rack TEXT NOT NULL DEFAULT '',
        gtin TEXT NOT NULL DEFAULT '',
        base_unit TEXT NOT NULL DEFAULT 'Tablet',
        units_per_strip INTEGER NOT NULL DEFAULT 1,
        strips_per_box INTEGER NOT NULL DEFAULT 1,
        mrp REAL NOT NULL DEFAULT 0,
        stock INTEGER NOT NULL DEFAULT 0,
        reorder_level INTEGER NOT NULL DEFAULT 0,
        fefo_batch TEXT NOT NULL DEFAULT '',
        fefo_expiry TEXT NOT NULL DEFAULT '',
        is_schedule_b INTEGER NOT NULL DEFAULT 0,
        is_schedule_d INTEGER NOT NULL DEFAULT 0,
        is_schedule_e INTEGER NOT NULL DEFAULT 0,
        is_schedule_g INTEGER NOT NULL DEFAULT 0,
        needs_rx INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_uuid TEXT NOT NULL UNIQUE,
        kind TEXT NOT NULL,
        summary TEXT NOT NULL,
        total REAL NOT NULL DEFAULT 0,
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
        note TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'PENDING',
        error_msg TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> replaceMedicines(List<Map<String, dynamic>> items) async {
    final d = await db;
    await d.transaction((txn) async {
      await txn.delete('medicines');
      final batch = txn.batch();
      for (final m in items) {
        batch.insert(
          'medicines',
          {
            'id': _asInt(m['id']),
            'name': (m['name'] ?? '').toString(),
            'generic_name': (m['generic_name'] ?? '').toString(),
            'strength': (m['strength'] ?? '').toString(),
            'rack': (m['rack'] ?? '').toString(),
            'gtin': (m['gtin'] ?? '').toString(),
            'base_unit': (m['base_unit'] ?? 'Tablet').toString(),
            'units_per_strip': _asInt(m['units_per_strip'], 1),
            'strips_per_box': _asInt(m['strips_per_box'], 1),
            'mrp': _asDouble(m['mrp']),
            'stock': _asInt(m['stock']),
            'reorder_level': _asInt(m['reorder_level']),
            'fefo_batch': (m['fefo_batch'] ?? '').toString(),
            'fefo_expiry': (m['fefo_expiry'] ?? '').toString(),
            'is_schedule_b': _asBoolInt(m['is_schedule_b']),
            'is_schedule_d': _asBoolInt(m['is_schedule_d']),
            'is_schedule_e': _asBoolInt(m['is_schedule_e']),
            'is_schedule_g': _asBoolInt(m['is_schedule_g']),
            'needs_rx': _asBoolInt(m['needs_rx']),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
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
      where: 'name LIKE ? OR generic_name LIKE ? OR strength LIKE ? OR gtin LIKE ? OR rack LIKE ?',
      whereArgs: [like, like, like, like, like],
      orderBy: 'name ASC',
    );
  }

  Future<void> seedDemoCatalog() async {
    await replaceMedicines([
      {
        'id': 1,
        'name': 'Panadol Extended',
        'strength': '665mg',
        'generic_name': 'Paracetamol',
        'rack': 'A-1',
        'gtin': '08964000010011',
        'base_unit': 'Tablet',
        'units_per_strip': 10,
        'strips_per_box': 2,
        'mrp': 1530.10,
        'stock': 20,
        'reorder_level': 10,
        'fefo_batch': 'PND-2601',
        'fefo_expiry': '2028-06-30',
      },
      {
        'id': 2,
        'name': 'Glucophage XR',
        'strength': '500mg',
        'generic_name': 'Metformin Hydrochloride',
        'rack': 'B-2',
        'gtin': '08964000010028',
        'base_unit': 'Tablet',
        'units_per_strip': 10,
        'strips_per_box': 3,
        'mrp': 450.00,
        'stock': 35,
        'reorder_level': 15,
        'fefo_batch': 'GLU-2604',
        'fefo_expiry': '2027-12-31',
      },
      {
        'id': 3,
        'name': 'Rigix Tab',
        'strength': '10mg',
        'generic_name': 'Cetirizine',
        'rack': 'A-3',
        'gtin': '08964000010035',
        'base_unit': 'Tablet',
        'units_per_strip': 10,
        'strips_per_box': 1,
        'mrp': 220.00,
        'stock': 8,
        'reorder_level': 12,
        'fefo_batch': 'RGX-2608',
        'fefo_expiry': '2027-09-30',
        'is_schedule_b': 1,
      },
      {
        'id': 4,
        'name': 'Xobix',
        'strength': '7.5mg',
        'generic_name': 'Meloxicam',
        'rack': 'A-1',
        'gtin': '08964000010042',
        'base_unit': 'Tablet',
        'units_per_strip': 10,
        'strips_per_box': 2,
        'mrp': 397.00,
        'stock': 19,
        'reorder_level': 10,
        'fefo_batch': 'XBX-2511',
        'fefo_expiry': '2028-02-28',
      },
      {
        'id': 5,
        'name': 'Hand Sanitizer',
        'strength': '60ml',
        'generic_name': 'Antiseptic Gel',
        'rack': 'A-2',
        'gtin': '08964000010059',
        'base_unit': 'Piece',
        'units_per_strip': 1,
        'strips_per_box': 1,
        'mrp': 150.00,
        'stock': 3,
        'reorder_level': 10,
        'fefo_batch': 'HS-2602',
        'fefo_expiry': '2028-11-30',
      },
    ]);
  }

  Future<void> queueSale({
    required String clientUuid,
    required String summary,
    required double total,
    required Map<String, dynamic> payload,
  }) async {
    final d = await db;
    await d.insert('sync_queue', {
      'client_uuid': clientUuid,
      'kind': 'sale',
      'summary': summary,
      'total': total,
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
          await txn.rawUpdate(
            'UPDATE medicines SET stock = MAX(0, stock - ?) WHERE id = ?',
            [baseQty, id],
          );
        }
      }
    });
  }

  Future<List<Map<String, dynamic>>> getQueue({String? status}) async {
    final d = await db;
    if (status == null) {
      return d.query('sync_queue', orderBy: 'id DESC');
    }
    return d.query('sync_queue', where: 'status = ?', whereArgs: [status], orderBy: 'id ASC');
  }

  Future<int> pendingCount() async {
    final d = await db;
    final s = sqflite.Sqflite.firstIntValue(
          await d.rawQuery("SELECT COUNT(*) FROM sync_queue WHERE status = 'PENDING'"),
        ) ??
        0;
    final t = sqflite.Sqflite.firstIntValue(
          await d.rawQuery("SELECT COUNT(*) FROM temperature_logs WHERE status = 'PENDING'"),
        ) ??
        0;
    return s + t;
  }

  Future<void> markSaleSynced(String uuid, String? invoiceNo) async {
    final d = await db;
    await d.update(
      'sync_queue',
      {'status': 'SYNCED', 'server_ref': invoiceNo, 'error_msg': null},
      where: 'client_uuid = ?',
      whereArgs: [uuid],
    );
  }

  Future<void> markSaleError(String uuid, String err) async {
    final d = await db;
    await d.update(
      'sync_queue',
      {'status': 'ERROR', 'error_msg': err},
      where: 'client_uuid = ?',
      whereArgs: [uuid],
    );
  }

  Future<void> retryErrors() async {
    final d = await db;
    await d.update('sync_queue', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
    await d.update('temperature_logs', {'status': 'PENDING', 'error_msg': null}, where: "status = 'ERROR'");
  }

  Future<void> addTemperature({
    required String clientUuid,
    required String zone,
    required double readingC,
    required String note,
  }) async {
    final d = await db;
    await d.insert('temperature_logs', {
      'client_uuid': clientUuid,
      'zone': zone,
      'reading_c': readingC,
      'note': note,
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getTemperatureLogs({String? status}) async {
    final d = await db;
    if (status == null) {
      return d.query('temperature_logs', orderBy: 'id DESC', limit: 100);
    }
    return d.query('temperature_logs', where: 'status = ?', whereArgs: [status], orderBy: 'id ASC');
  }

  Future<void> markTempSynced(String uuid) async {
    final d = await db;
    await d.update(
      'temperature_logs',
      {'status': 'SYNCED', 'error_msg': null},
      where: 'client_uuid = ?',
      whereArgs: [uuid],
    );
  }

  Future<void> markTempError(String uuid, String err) async {
    final d = await db;
    await d.update(
      'temperature_logs',
      {'status': 'ERROR', 'error_msg': err},
      where: 'client_uuid = ?',
      whereArgs: [uuid],
    );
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

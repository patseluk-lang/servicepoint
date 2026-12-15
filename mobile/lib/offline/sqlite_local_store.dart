import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'local_store.dart';
import 'queue_entry.dart';

class SqliteLocalStore implements LocalStore {
  SqliteLocalStore._(this._db);

  final Database _db;

  static Future<SqliteLocalStore> open() async {
    final path = p.join(await getDatabasesPath(), 'servicepoint.db');
    final db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE work_orders (id TEXT PRIMARY KEY, json TEXT NOT NULL)');
        await db.execute('''
          CREATE TABLE queue (
            id TEXT PRIMARY KEY,
            work_order_id TEXT NOT NULL,
            type TEXT NOT NULL,
            payload TEXT NOT NULL,
            base_version INTEGER,
            created_at TEXT NOT NULL,
            state TEXT NOT NULL,
            error_code TEXT,
            error_message TEXT,
            server_state TEXT
          )
        ''');
        await db.execute('CREATE TABLE spare_parts (id TEXT PRIMARY KEY, json TEXT NOT NULL)');
        await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)');
      },
    );
    return SqliteLocalStore._(db);
  }

  Map<String, dynamic> _decode(Map<String, Object?> row) => jsonDecode(row['json'] as String) as Map<String, dynamic>;

  @override
  Future<List<Map<String, dynamic>>> serverOrders() async {
    final rows = await _db.query('work_orders');
    return rows.map(_decode).toList();
  }

  @override
  Future<Map<String, dynamic>?> serverOrder(String id) async {
    final rows = await _db.query('work_orders', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _decode(rows.first);
  }

  @override
  Future<void> saveServerOrder(Map<String, dynamic> order) async {
    await _db.insert(
      'work_orders',
      {'id': order['id'], 'json': jsonEncode(order)},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteServerOrder(String id) async {
    await _db.delete('work_orders', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<List<QueueEntry>> queue() async {
    final rows = await _db.query('queue', orderBy: 'created_at, rowid');
    return rows.map(QueueEntry.fromRow).toList();
  }

  @override
  Future<void> addEntry(QueueEntry entry) async {
    await _db.insert('queue', entry.toRow());
  }

  @override
  Future<void> updateEntry(QueueEntry entry) async {
    await _db.update('queue', entry.toRow(), where: 'id = ?', whereArgs: [entry.id]);
  }

  @override
  Future<void> deleteEntries(Iterable<String> ids) async {
    final batch = _db.batch();
    for (final id in ids) {
      batch.delete('queue', where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<List<Map<String, dynamic>>> parts() async {
    final rows = await _db.query('spare_parts');
    return rows.map(_decode).toList();
  }

  @override
  Future<void> replaceParts(List<Map<String, dynamic>> parts) async {
    await _db.transaction((txn) async {
      await txn.delete('spare_parts');
      for (final part in parts) {
        await txn.insert('spare_parts', {'id': part['id'], 'json': jsonEncode(part)});
      }
    });
  }

  @override
  Future<String?> meta(String key) async {
    final rows = await _db.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  @override
  Future<void> setMeta(String key, String? value) async {
    await _db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> clearAll() async {
    await _db.transaction((txn) async {
      for (final table in ['work_orders', 'queue', 'spare_parts', 'meta']) {
        await txn.delete(table);
      }
    });
  }
}

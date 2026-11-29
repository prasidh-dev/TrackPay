import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' hide Category;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../models/account.dart';
import '../models/category.dart';
import '../models/transaction.dart';
import '../models/transaction_type.dart';
import 'account_service.dart';
import 'category_service.dart';

/// TrackPay's own Google Cloud project (306729115980). It also holds the Android OAuth client
/// (package com.trackpay.app + the signing key's SHA-1). A web client id is public, not a secret.
const _webClientId = '306729115980-upfu0qnc8la9r1opkv479s5e83beh04l.apps.googleusercontent.com';

/// Sheets read/write (the Sheets API refuses value reads/writes with drive.file alone),
/// plus drive.file for the sheet this app creates.
const _scopes = [
  'https://www.googleapis.com/auth/spreadsheets',
  'https://www.googleapis.com/auth/drive.file',
];

const _txHead = ['id', 'date', 'type', 'amount', 'account', 'category', 'detail', 'note', 'to account', 'personal note'];
const _accHead = ['id', 'name', 'openingBalance'];
const _catHead = ['id', 'name', 'details'];
const _setHead = ['key', 'value'];

/// Keeps a Google Sheet in your Drive in step with the app, both ways.
///
/// Each sync compares three versions of every entry: the phone's, the sheet's, and how it
/// looked after the last sync. Whichever side changed since then wins, so edits and deletions
/// made in the sheet come back to the phone too. If both changed, the phone wins.
class SheetSync extends ChangeNotifier {
  static final instance = SheetSync._();
  SheetSync._();

  GoogleSignInAccount? user;
  String sheetId = '';
  bool busy = false;
  String? error;
  DateTime? lastSync;
  bool _inited = false;
  bool _started = false;
  Timer? _debounce;

  /// Set by the app: reload providers after the sync changed local data.
  Future<void> Function()? onLocalChanged;

  bool get connected => user != null && sheetId.isNotEmpty;
  String get sheetUrl => 'https://docs.google.com/spreadsheets/d/$sheetId';

  Future<Box> get _box => Hive.openBox('sync');

  /// Call once at app start: restores the session quietly and syncs.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    final b = await _box;
    sheetId = b.get('sheetId', defaultValue: '') as String;
    final ls = b.get('lastSync') as int?;
    lastSync = ls == null ? null : DateTime.fromMillisecondsSinceEpoch(ls);
    if (sheetId.isEmpty) return;
    try {
      await _init();
      user = await GoogleSignIn.instance.attemptLightweightAuthentication();
    } catch (_) {}
    notifyListeners();
    if (connected) sync();
  }

  Future<void> _init() async {
    if (_inited) return;
    await GoogleSignIn.instance.initialize(serverClientId: _webClientId);
    _inited = true;
  }

  /// Local data changed: sync a few seconds later (several quick edits become one sync).
  void changed() {
    if (!connected) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 4), sync);
  }

  /// Sign in, create the sheet the first time, then sync. Returns an error message or null.
  Future<String?> connect({String title = 'TrackPay'}) async {
    try {
      await _init();
      user = await GoogleSignIn.instance.authenticate();
      final h = await _headers(prompt: true);
      if (sheetId.isEmpty) {
        final r = await http.post(
          Uri.parse('https://sheets.googleapis.com/v4/spreadsheets'),
          headers: h,
          body: jsonEncode({
            'properties': {'title': title},
            'sheets': [
              for (final t in ['Transactions', 'Accounts', 'Categories', 'Settings'])
                {
                  'properties': {
                    'title': t,
                    'gridProperties': {'frozenRowCount': 1},
                  },
                },
            ],
          }),
        );
        sheetId = _check(r)['spreadsheetId'] as String;
        await (await _box).put('sheetId', sheetId);
      }
      notifyListeners();
      await sync();
      return error;
    } on GoogleSignInException catch (e) {
      user = null;
      notifyListeners();
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      return 'Google sign-in failed: ${e.description ?? e.code.name}';
    } catch (e) {
      notifyListeners();
      return '$e'.replaceFirst('Exception: ', '');
    }
  }

  /// Stop syncing. The sheet stays in Drive; the phone keeps its data.
  Future<void> disconnect() async {
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    user = null;
    sheetId = '';
    lastSync = null;
    error = null;
    final b = await _box;
    await b.delete('sheetId');
    await b.delete('synced');
    await b.delete('lastSync');
    notifyListeners();
  }

  Future<Map<String, String>> _headers({bool prompt = false}) async {
    final c = user!.authorizationClient;
    final a = await c.authorizationForScopes(_scopes) ?? (prompt ? await c.authorizeScopes(_scopes) : null);
    if (a == null) throw Exception('Tap the sync button to allow Google Sheets access.');
    return {'Authorization': 'Bearer ${a.accessToken}', 'Content-Type': 'application/json'};
  }

  Map<String, dynamic> _check(http.Response r) {
    final d = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    if (r.statusCode >= 400) {
      final m = d['error'] is Map ? d['error']['message'] : r.body;
      if (r.statusCode == 404) throw Exception('The TrackPay sheet was deleted or moved. Disconnect and connect again.');
      throw Exception('$m');
    }
    return d;
  }

  Future<void> sync({bool prompt = false}) async {
    if (!connected || busy) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final changedLocal = await _sync(await _headers(prompt: prompt));
      lastSync = DateTime.now();
      await (await _box).put('lastSync', lastSync!.millisecondsSinceEpoch);
      if (changedLocal) await onLocalChanged?.call();
    } catch (e) {
      error = '$e'.replaceFirst('Exception: ', '');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------------------

  static String _d(DateTime d) =>
      '${d.year}-${_2(d.month)}-${_2(d.day)} ${_2(d.hour)}:${_2(d.minute)}';
  static String _2(int v) => v.toString().padLeft(2, '0');
  static String _s(Object? v) => v == null ? '' : '$v'.trim();
  static double _n(Object? v) => v is num ? v.toDouble() : double.tryParse(_s(v).replaceAll(',', '').replaceAll('₹', '')) ?? 0;
  static String _sig(List<Object?> row) =>
      [for (var i = 1; i < row.length; i++) i == 3 ? _n(row[i]).toStringAsFixed(2) : _s(row[i])].join('\u0001');

  /// Returns true if the phone's data changed.
  Future<bool> _sync(Map<String, String> h) async {
    final base = 'https://sheets.googleapis.com/v4/spreadsheets/$sheetId';
    final got = _check(await http.get(
      Uri.parse('$base/values:batchGet?ranges=Transactions!A2:J&ranges=Accounts!A2:C&ranges=Categories!A2:C&ranges=Settings!A2:B'
          '&valueRenderOption=UNFORMATTED_VALUE&dateTimeRenderOption=FORMATTED_STRING'),
      headers: h,
    ));
    List<List<Object?>> rows(int i) => [
          for (final r in ((got['valueRanges'] as List)[i]['values'] as List? ?? []))
            [for (final c in r as List) c as Object?],
        ];
    final rTx = rows(0), rAcc = rows(1), rCat = rows(2), rSet = rows(3);

    var changed = false;
    const uuid = Uuid();

    // accounts and categories: union by name (nothing is deleted through the sheet)
    final accounts = await AccountService.getAccounts();
    for (final r in rAcc) {
      final name = _s(r.length > 1 ? r[1] : null);
      if (name.isEmpty || accounts.any((a) => a.accountName.toLowerCase() == name.toLowerCase())) continue;
      final a = Account(id: _s(r[0]).isEmpty ? uuid.v4() : _s(r[0]), accountName: name, openingBalance: _n(r.length > 2 ? r[2] : 0));
      await AccountService.addAccount(a);
      accounts.add(a);
      changed = true;
    }
    final categories = await CategoryService.getCategories();
    for (final r in rCat) {
      final name = _s(r.length > 1 ? r[1] : null);
      if (name.isEmpty) continue;
      final subs = _s(r.length > 2 ? r[2] : null).split('|').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
      final i = categories.indexWhere((c) => c.categoryName.toLowerCase() == name.toLowerCase());
      if (i < 0) {
        final c = Category(id: _s(r[0]).isEmpty ? uuid.v4() : _s(r[0]), categoryName: name, subCategories: subs);
        await CategoryService.addCategory(c);
        categories.add(c);
        changed = true;
      } else {
        final missing = subs.where((x) => !categories[i].subCategories.contains(x)).toList();
        if (missing.isNotEmpty) {
          final c = Category(id: categories[i].id, categoryName: categories[i].categoryName, subCategories: [...categories[i].subCategories, ...missing]);
          await CategoryService.updateCategory(c);
          categories[i] = c;
          changed = true;
        }
      }
    }

    String accName(String id) => accounts.where((a) => a.id == id).firstOrNull?.accountName ?? '';
    String catName(String id) => categories.where((c) => c.id == id).firstOrNull?.categoryName ?? '';
    Future<String> accId(String name) async {
      if (name.isEmpty) return accounts.isEmpty ? '' : accounts.first.id;
      final hit = accounts.where((a) => a.accountName.toLowerCase() == name.toLowerCase()).firstOrNull;
      if (hit != null) return hit.id;
      final a = Account(id: uuid.v4(), accountName: name);
      await AccountService.addAccount(a);
      accounts.add(a);
      return a.id;
    }

    Future<String> catId(String name) async {
      if (name.isEmpty) name = 'Other';
      final hit = categories.where((c) => c.categoryName.toLowerCase() == name.toLowerCase()).firstOrNull;
      if (hit != null) return hit.id;
      final c = Category(id: uuid.v4(), categoryName: name, subCategories: []);
      await CategoryService.addCategory(c);
      categories.add(c);
      return c.id;
    }

    List<Object?> rowOf(Transaction t) => [
          t.id,
          _d(t.date),
          t.transactionType.name,
          t.amount,
          accName(t.accountId),
          catName(t.categoryId),
          t.subCategoryName ?? '',
          t.note ?? '',
          t.toAccountId == null ? '' : accName(t.toAccountId!),
          t.details ?? '',
        ];

    // transactions: three-way merge
    final box = await Hive.openBox<Transaction>('transactions');
    final local = {for (final t in box.values) t.id: t};
    final remote = <String, List<Object?>>{};
    for (final r in rTx) {
      if (r.every((c) => _s(c).isEmpty)) continue;
      final row = [...r, ...List.filled(10 - r.length.clamp(0, 10), '')].take(10).toList();
      if (_s(row[0]).isEmpty) row[0] = uuid.v4(); // a row typed into the sheet
      remote[_s(row[0])] = row;
    }
    final sb = await _box;
    final synced = Map<String, String>.from(sb.get('synced', defaultValue: <dynamic, dynamic>{}) as Map);

    final out = <List<Object?>>[];
    for (final id in {...local.keys, ...remote.keys, ...synced.keys}) {
      final lt = local[id];
      final lRow = lt == null ? null : rowOf(lt);
      final rRow = remote[id];
      final l = lRow == null ? null : _sig(lRow);
      final r = rRow == null ? null : _sig(rRow);
      final s = synced[id];

      List<Object?>? keep;
      if (l == r) {
        keep = lRow;
      } else if (r == s) {
        keep = lRow; // only the phone changed (or deleted it)
      } else if (l == s || l == null) {
        // only the sheet changed: bring it to the phone
        if (rRow == null) {
          await box.delete(id);
        } else {
          final type = TransactionType.values.where((v) => v.name == _s(rRow[2]).toLowerCase()).firstOrNull ?? TransactionType.expense;
          final transfer = type == TransactionType.transfer;
          final date = DateTime.tryParse(_s(rRow[1])) ?? lt?.date ?? DateTime.now();
          await box.put(
            id,
            Transaction(
              id: id,
              date: date,
              transactionType: type,
              amount: _n(rRow[3]),
              accountId: await accId(_s(rRow[4])),
              categoryId: transfer ? '' : await catId(_s(rRow[5])),
              subCategoryName: _s(rRow[6]).isEmpty ? null : _s(rRow[6]),
              note: _s(rRow[7]).isEmpty ? null : _s(rRow[7]),
              toAccountId: transfer ? await accId(_s(rRow[8])) : null,
              details: _s(rRow[9]).isEmpty ? null : _s(rRow[9]),
            ),
          );
        }
        changed = true;
        keep = rRow == null ? null : rowOf(box.get(id)!);
      } else {
        keep = lRow; // both changed: the phone wins
      }
      if (keep != null) out.add(keep);
    }
    out.sort((a, b) => _s(b[1]).compareTo(_s(a[1]))); // newest first in the sheet

    // settings: salary setup travels too (the phone's copy wins when it has one)
    final ub = await Hive.openBox('user');
    final remoteSet = {for (final r in rSet) if (r.length > 1) _s(r[0]): _s(r[1])};
    var salary = ub.get('salary') as String?;
    if ((salary == null || salary.isEmpty) && (remoteSet['salary'] ?? '').isNotEmpty) {
      salary = remoteSet['salary'];
      await ub.put('salary', salary);
      changed = true;
    }

    final write = {
      'valueInputOption': 'RAW',
      'data': [
        {'range': 'Transactions!A1', 'values': [_txHead, ...out]},
        {
          'range': 'Accounts!A1',
          'values': [
            _accHead,
            for (final a in accounts) [a.id, a.accountName, a.openingBalance],
          ],
        },
        {
          'range': 'Categories!A1',
          'values': [
            _catHead,
            for (final c in categories) [c.id, c.categoryName, c.subCategories.join(' | ')],
          ],
        },
        {
          'range': 'Settings!A1',
          'values': [
            _setHead,
            ['salary', salary ?? ''],
            ['lastSync', _d(DateTime.now())],
          ],
        },
      ],
    };
    _check(await http.post(
      Uri.parse('$base/values:batchClear'),
      headers: h,
      body: jsonEncode({'ranges': ['Transactions!A1:J', 'Accounts!A1:C', 'Categories!A1:C', 'Settings!A1:B']}),
    ));
    _check(await http.post(Uri.parse('$base/values:batchUpdate'), headers: h, body: jsonEncode(write)));

    await sb.put('synced', {for (final r in out) _s(r[0]): _sig(r)});
    return changed;
  }
}

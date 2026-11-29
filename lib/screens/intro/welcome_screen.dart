import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../models/account.dart';
import '../../providers/account_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/account_service.dart';
import '../../ui/kit.dart';
import '../dashboard/dashboard_screen.dart';

/// One-screen setup: your name and where you keep money. Everything else can wait.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  final name = TextEditingController();
  final options = ['Cash', 'Kotak Bank', 'Karnataka Bank', 'HDFC Bank', 'SBI', 'UPI wallet'];
  final picked = <String>{'Cash'};
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _addOwn() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add account'),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'e.g. Axis Bank'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    if (v == null || v.isEmpty) return;
    setState(() {
      if (!options.contains(v)) options.add(v);
      picked.add(v);
    });
  }

  Future<void> _start() async {
    if (picked.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pick at least one place you keep money')));
      return;
    }
    setState(() => busy = true);
    final n = name.text.trim().isEmpty ? 'User' : name.text.trim();
    await (await Hive.openBox('user')).put('name', n);
    ref.read(settingsProvider.notifier).updateUserName(n);
    final existing = (await AccountService.getAccounts()).map((a) => a.accountName.toLowerCase()).toSet();
    const uuid = Uuid();
    for (final p in options.where(picked.contains)) {
      if (existing.contains(p.toLowerCase())) continue;
      await AccountService.addAccount(Account(id: uuid.v4(), accountName: p));
    }
    await ref.read(accountNotifierProvider.notifier).loadAccounts();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const DashboardScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: const LinearGradient(colors: [Color(0xFF0E9F6E), Color(0xFF065F46)]),
                ),
                child: const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 36),
              ),
            ),
            const SizedBox(height: 24),
            const Text('Know where your\nmoney goes.', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -.8)),
            const SizedBox(height: 10),
            Text('Add in seconds, even from other apps: just shake your phone.',
                style: TextStyle(fontSize: 15.5, color: cs.onSurfaceVariant, height: 1.4)),
            const SizedBox(height: 32),
            Text('Your name', style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(hintText: 'Optional', prefixIcon: Icon(Icons.person_outline_rounded)),
            ),
            const SizedBox(height: 26),
            Text('Where do you keep money?', style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text('Pick all that apply. You can change these later.', style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in options)
                FilterChip(
                  avatar: Icon(o == 'Cash' ? Icons.payments_rounded : Icons.account_balance_rounded, size: 18),
                  label: Text(o),
                  selected: picked.contains(o),
                  onSelected: (on) => setState(() => on ? picked.add(o) : picked.remove(o)),
                ),
              ActionChip(avatar: const Icon(Icons.add_rounded, size: 18), label: const Text('Other'), onPressed: _addOwn),
            ]),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: FilledButton(
            onPressed: busy ? null : _start,
            child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Get started'),
          ),
        ),
      ),
    );
  }
}

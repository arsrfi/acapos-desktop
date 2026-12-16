import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../widgets/common.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final u = _user.text.trim();
    final p = _pass.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = 'Username dan password wajib diisi.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await ref.read(sessionProvider.notifier).login(u, p);
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = errorText(e); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final db = s.database;
    final infoMessage = s.error;
    final wide = MediaQuery.of(context).size.width >= 980;
    return Scaffold(
      backgroundColor: context.isDark ? AppColors.bgDark : AppColors.bgLight,
      body: Stack(children: [
        Row(children: [
          if (wide)
            Container(
              width: 42 * MediaQuery.of(context).size.width / 100,
              constraints: const BoxConstraints(maxWidth: 620),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [AppColors.primary, AppColors.primary, Color(0xFF173B6B)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              ),
              padding: const EdgeInsets.all(48),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset('assets/images/logo.png', width: 84, height: 84, fit: BoxFit.cover)),
                const SizedBox(height: 22),
                const Text('ACAPOS', style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: 1)),
                const SizedBox(height: 8),
                const Text('Kasir, persediaan, pembelian, pesanan, dan akuntansi dalam satu aplikasi desktop yang bekerja penuh secara offline.', style: TextStyle(color: Color(0xFFC7D8EC), fontSize: 14.5, height: 1.55)),
                const Spacer(),
                _Feature(icon: Icons.shield_outlined, title: 'Aman & terisolasi', text: 'Setiap database memiliki pengguna, role, permission, dan data sendiri. Password di-hash dengan bcrypt.'),
                _Feature(icon: Icons.receipt_long_outlined, title: 'Transaksi atomik', text: 'Stok, pembayaran, kartu stok, jurnal, dan audit log tersimpan dalam satu transaksi database.'),
                _Feature(icon: Icons.account_balance_outlined, title: 'Pembukuan seimbang', text: 'Jurnal otomatis double-entry, buku besar, neraca saldo, laba rugi, dan neraca.'),
              ]),
            ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (!wide) ...[
                      Row(children: [
                        ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/images/logo.png', width: 46, height: 46, fit: BoxFit.cover)),
                        const SizedBox(width: 10),
                        const Text('ACAPOS', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900)),
                      ]),
                      const SizedBox(height: 20),
                    ],
                    const Text('Masuk ke ACAPOS', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
                    const SizedBox(height: 6),
                    Text('Gunakan username dan password yang terdaftar pada database aktif.', style: TextStyle(fontSize: 13, color: context.mutedColor)),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.primary.withValues(alpha: 0.22))),
                      child: Row(children: [
                        const Icon(Icons.storage_rounded, size: 18, color: AppColors.primary),
                        const SizedBox(width: 8),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Database aktif', style: TextStyle(fontSize: 10.5, color: context.mutedColor, fontWeight: FontWeight.w600)),
                          Text(db?.name ?? '-', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                        ])),
                        InkWell(
                          borderRadius: BorderRadius.circular(7),
                          onTap: () => ref.read(sessionProvider.notifier).switchDatabase(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(color: context.cardBg, borderRadius: BorderRadius.circular(7), border: Border.all(color: context.cardBorder)),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [Text('Ganti Database', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)), SizedBox(width: 3), Icon(Icons.chevron_right, size: 15)]),
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 16),
                    if (infoMessage != null) ...[
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(9), border: Border.all(color: AppColors.warning.withValues(alpha: 0.3))),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Icon(Icons.info_outline, size: 17, color: AppColors.warning),
                          const SizedBox(width: 8),
                          Expanded(child: Text(infoMessage, style: const TextStyle(fontSize: 12.5, height: 1.4))),
                        ]),
                      ),
                      const SizedBox(height: 12),
                    ],
                    AppCard(
                      padding: const EdgeInsets.all(20),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        const LabeledField(label: 'Username / Nama Pengguna', required: true, child: SizedBox.shrink()),
                        TextField(
                          controller: _user, autofocus: true, textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(hintText: 'Masukkan username', prefixIcon: Icon(Icons.person_outline, size: 18)),
                        ),
                        const SizedBox(height: 14),
                        const LabeledField(label: 'Password', required: true, child: SizedBox.shrink()),
                        TextField(
                          controller: _pass, obscureText: _obscure, onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            hintText: 'Masukkan password',
                            prefixIcon: const Icon(Icons.lock_outline, size: 18),
                            suffixIcon: IconButton(icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18), onPressed: () => setState(() => _obscure = !_obscure)),
                          ),
                        ),
                        if (_error != null) Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Icon(Icons.error_outline, size: 16, color: AppColors.danger),
                            const SizedBox(width: 6),
                            Expanded(child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5))),
                          ]),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(height: 46, child: FilledButton.icon(
                          onPressed: _busy ? null : _submit,
                          icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.login_rounded, size: 18),
                          label: Text(_busy ? 'Memeriksa...' : 'Masuk'),
                        )),
                      ]),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(9)),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(Icons.key_outlined, size: 16, color: context.mutedColor),
                        const SizedBox(width: 8),
                        Expanded(child: Text('Database baru memiliki akun Superadmin default: admin / admin. Sistem wajib meminta Anda mengganti password saat login pertama.', style: TextStyle(fontSize: 11.5, color: context.mutedColor, height: 1.4))),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: TextButton.icon(onPressed: () => ref.read(sessionProvider.notifier).switchDatabase(), icon: const Icon(Icons.swap_horiz, size: 16), label: const Text('Kembali ke Database Manager')),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ]),
        if (_busy) Positioned.fill(child: IgnorePointer(child: Container(color: Colors.transparent))),
      ]),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title, text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(width: 36, height: 36, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(9)), child: Icon(icon, color: const Color(0xFF93C5FD), size: 19)),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5)),
        const SizedBox(height: 2),
        Text(text, style: const TextStyle(color: Color(0xFFAFC2D9), fontSize: 12, height: 1.4)),
      ])),
    ]),
  );
}

class ChangePasswordPage extends ConsumerStatefulWidget {
  const ChangePasswordPage({super.key});
  @override
  ConsumerState<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends ConsumerState<ChangePasswordPage> {
  final _old = TextEditingController();
  final _new1 = TextEditingController();
  final _new2 = TextEditingController();
  bool _o1 = true, _o2 = true, _o3 = true, _busy = false;
  String? _error;

  @override
  void dispose() {
    _old.dispose(); _new1.dispose(); _new2.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final oldP = _old.text, n1 = _new1.text, n2 = _new2.text;
    if (oldP.isEmpty || n1.isEmpty || n2.isEmpty) { setState(() => _error = 'Semua kolom wajib diisi.'); return; }
    if (n1.length < 6) { setState(() => _error = 'Password baru minimal 6 karakter.'); return; }
    if (n1 != n2) { setState(() => _error = 'Konfirmasi password baru tidak sama.'); return; }
    if (n1 == oldP) { setState(() => _error = 'Password baru harus berbeda dari password lama.'); return; }
    setState(() { _busy = true; _error = null; });
    try {
      await ref.read(sessionProvider.notifier).changeOwnPassword(oldP, n1);
      if (!mounted) return;
      final role = ref.read(sessionProvider).role;
      showAppSnack(context, 'Password berhasil diubah.');
      context.go(role == Permissions.pelanggan ? '/app/portal' : '/app/dashboard');
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = errorText(e); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final forced = s.mustChangePassword;
    final user = s.session?.user;
    final home = user?.roleName == Permissions.pelanggan ? '/app/portal' : '/app/dashboard';
    return Scaffold(
      backgroundColor: context.isDark ? AppColors.bgDark : AppColors.bgLight,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/images/logo.png', width: 44, height: 44, fit: BoxFit.cover)),
                const SizedBox(width: 10),
                const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('ACAPOS', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 0.4)),
                  Text('Keamanan Akun', style: TextStyle(fontSize: 11.5, color: AppColors.slate)),
                ])),
                if (!forced) OutlinedButton.icon(onPressed: () => context.go(home), icon: const Icon(Icons.arrow_back, size: 16), label: const Text('Kembali')),
              ]),
              const SizedBox(height: 18),
              AppCard(
                padding: const EdgeInsets.all(22),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(width: 48, height: 48, decoration: BoxDecoration(color: (forced ? AppColors.warning : AppColors.primary).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)), child: Icon(forced ? Icons.lock_reset_rounded : Icons.password_rounded, color: forced ? AppColors.warning : AppColors.primary, size: 26)),
                  const SizedBox(height: 12),
                  Text(forced ? 'Ganti Password Default' : 'Ubah Password', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 5),
                  Text(forced
                      ? 'Demi keamanan, Anda wajib mengganti password default sebelum menggunakan aplikasi. Password disimpan sebagai hash bcrypt.'
                      : 'Masukkan password lama dan password baru Anda. Minimal 6 karakter dan berbeda dari password lama.',
                      style: TextStyle(fontSize: 12.5, color: context.mutedColor, height: 1.45)),
                  const SizedBox(height: 16),
                  if (user != null) Container(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8), decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(8)), child: Row(children: [
                    const Icon(Icons.person_outline, size: 16, color: AppColors.slate), const SizedBox(width: 7),
                    Text('${user.username} · ${user.roleName}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  ])),
                  const SizedBox(height: 14),
                  _PwField(controller: _old, label: 'Password lama', obscure: _o1, onToggle: () => setState(() => _o1 = !_o1)),
                  const SizedBox(height: 12),
                  _PwField(controller: _new1, label: 'Password baru', obscure: _o2, onToggle: () => setState(() => _o2 = !_o2)),
                  const SizedBox(height: 12),
                  _PwField(controller: _new2, label: 'Konfirmasi password baru', obscure: _o3, onToggle: () => setState(() => _o3 = !_o3), onSubmitted: (_) => _submit()),
                  if (_error != null) Padding(padding: const EdgeInsets.only(top: 11), child: Row(children: [const Icon(Icons.error_outline, size: 16, color: AppColors.danger), const SizedBox(width: 6), Expanded(child: Text(_error!, style: const TextStyle(fontSize: 12.5, color: AppColors.danger)))])),
                  const SizedBox(height: 16),
                  SizedBox(height: 46, child: FilledButton.icon(onPressed: _busy ? null : _submit, icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check_rounded, size: 18), label: Text(_busy ? 'Menyimpan...' : 'Simpan Password Baru'))),
                  if (forced) ...[
                    const SizedBox(height: 10),
                    TextButton(onPressed: () => ref.read(sessionProvider.notifier).logout(), child: const Text('Logout')),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PwField extends StatelessWidget {
  const _PwField({required this.controller, required this.label, required this.obscure, required this.onToggle, this.onSubmitted});
  final TextEditingController controller;
  final String label;
  final bool obscure;
  final VoidCallback onToggle;
  final ValueChanged<String>? onSubmitted;
  @override
  Widget build(BuildContext context) => LabeledField(
    label: label, required: true,
    child: TextField(
      controller: controller, obscureText: obscure, onSubmitted: onSubmitted,
      decoration: InputDecoration(hintText: 'Minimal 6 karakter', suffixIcon: IconButton(icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18), onPressed: onToggle)),
    ),
  );
}

# ACAPOS — Advanced Cashier & Accounting Point of Sales

Aplikasi desktop profesional **Kasir (POS), Pembelian, Persediaan, Pesanan (SO/PO), dan Akuntansi Double-Entry** berbasis **Flutter Windows Desktop** yang bekerja penuh secara **offline-first** dengan arsitektur **Multi-Database SQLite (`1 Client = 1 Database`)**.

---

## Fitur Utama

1. **Multi-Database Terisolasi (`1 Client = 1 File SQLite`)**
   - Halaman awal **Database Manager**: tambah, pilih, ubah nama, validasi (`PRAGMA integrity_check`), backup, restore, dan hapus database nonaktif.
   - Seluruh database aktif disimpan aman di direktori *Application Support* Windows (`%APPDATA%\...\ACAPOS\`), **tidak pernah** di dalam `Program Files`.
   - Isolasi penuh antar-database: user, password, role, permission, item, stok, transaksi, jurnal, printer, dan audit log terpisah total.

2. **Autentikasi, Multi-Role & Granular Permission**
   - Login berbasis `username` + `password` (hash **bcrypt**, pembatasan percobaan gagal + kunci sementara 15 menit, serta *session idle timeout*).
   - Akun awal setiap database baru:
     - **Username**: `admin`
     - **Password**: `admin` *(sistem wajib meminta penggantian password saat login pertama)*.
   - Empat role utama: **Superadmin**, **Manager**, **Kasir**, dan **Pelanggan** (dilengkapi **Portal Pelanggan** khusus), ditambah matriks permission granular per role maupun override `Allow` / `Deny` per user.

3. **Master Data & Multi-Satuan**
   - Master Item (`Barang Persediaan`, `Barang Non-Persediaan`, `Jasa`, dan `Paket / Bundle`), Jenis Item, Merk, Satuan, Konversi Satuan (mis. `1 BOX = 12 PCS`), Pelanggan, dan Supplier.
   - Penyimpanan gambar lokal pada folder data client, pencatatan histori perubahan harga, serta Import/Export Excel & Export PDF.

4. **Point of Sales (POS) Cepat & Kasir**
   - Pencarian instan & input barcode scanner (`F2`), filter kategori, keranjang multi-satuan, diskon per baris & diskon nota, pajak, biaya tambahan.
   - **Hold / Recall** transaksi, **Buka & Tutup Shift Kasir**, **Split Payment** (`Tunai`, `Transfer`, `QRIS`, `Debit`, `Kredit / Piutang` dengan validasi batas kredit, `E-Wallet`), tarik langsung dari **Sales Order** (*partial fulfillment*), retur penjualan, dan pembatalan berotorisasi.

5. **Pembelian, Inventory & Kartu Stok**
   - Pembelian tunai/kredit, pelunasan hutang bertahap, retur pembelian, bukti pembelian PDF, dan tarik dari **Purchase Order** (*partial receipt*).
   - Penilaian persediaan **Average Cost**, *append-only stock movement*, Kartu Stok lengkap, Penyesuaian Stok (`Stok Awal`, `Koreksi`, `Ditemukan`, `Rusak`, `Hilang`), serta **Stok Opname** otomatis menghitung selisih fisik vs sistem.

6. **Akuntansi Double-Entry Terintegrasi**
   - **Chart of Accounts (COA)** standar siap pakai & dapat dikustomisasi.
   - **Jurnal Otomatis** untuk penjualan, HPP, retur, pembelian, pelunasan hutang, penerimaan piutang, dan penyesuaian/opname stok.
   - **Jurnal Umum Manual** & mekanisme **Jurnal Pembalik** (jurnal terposting tidak dapat diubah langsung).
   - Laporan lengkap: **Buku Besar**, **Neraca Saldo**, **Laba Rugi**, **Neraca**, **Arus Kas**, **Rekap Pendapatan/Biaya**, **Piutang**, **Hutang**, dan **Analisis Keuntungan per Item** (ekspor PDF & Excel).

7. **Mini Printer Thermal (58 mm & 80 mm), Backup & Audit Log**
   - Deteksi printer Windows (*Windows Print Spooler*), pengiriman langsung **RAW ESC/POS** (mendukung *Auto Cutter* & *Kick Cash Drawer* RJ11) maupun fallback driver grafis PDF, lengkap dengan pratinjau struk *real-time* & *Test Print*.
   - **Backup & Restore (`.acaposbak`)**: snapshot SQLite konsisten menggunakan `VACUUM INTO` + seluruh gambar/dokumen client, validasi integritas sebelum restore, dan auto-backup pra-restore.
   - **Audit Log** *append-only* mencatat nilai sebelum dan sesudah perubahan.

---

## Arsitektur Proyek

```text
lib/
├── main.dart                         # Inisialisasi AppPaths (Application Support) & ProviderScope
├── app.dart                          # MaterialApp.router, tema Light/Dark, lokalisasi id_ID
├── core/                             # Layer Core: SQLite FFI, migrasi, seeder, tema, printer ESC/POS, ekspor PDF/Excel
├── domain/                           # Layer Domain: Entity & Request/Config models (nilai uang dalam integer sen)
├── data/                             # Layer Data: Repository atomik (Auth, Master, Inventory, Sales, Purchase, Order, Accounting, Report, Backup)
├── application/                      # Layer Application: Riverpod DI providers, AppSession, GoRouter guard
└── presentation/                     # Layer Presentation: AppShell, komponen reusable, dan seluruh halaman modul
installer/
└── acapos_setup.iss                  # Script Inno Setup Windows Installer 64-bit
.github/workflows/
└── build-windows.yml                 # Cloud CI/CD GitHub Actions untuk pengujian & build ACAPOS.exe
```

---

## Cara Unduh / Build File `.EXE` Windows

### 1. Melalui Cloud GitHub Actions (Otomatis)
Setiap *push* ke branch `main` (atau klik **Run workflow** pada tab **Actions → Build ACAPOS Windows EXE** di GitHub) akan otomatis menjalankan pengujian dan membangun:
- **`ACAPOS-Setup-1.0.0-x64.exe`** — Installer Windows 10/11 64-bit siap pasang.
- **`ACAPOS-Windows-Portable-x64.zip`** — Paket portable berisi `ACAPOS.exe` beserta seluruh runtime DLL native.

File hasil build dapat diunduh langsung dari bagian **Releases** maupun **Actions → Artifacts** pada repositori GitHub.

### 2. Build Lokal di Windows
Pastikan Flutter Stable (Windows Desktop) dan Visual Studio C++ Desktop Workload telah terpasang:

```powershell
flutter config --enable-windows-desktop
flutter pub get
dart analyze
flutter test
flutter build windows --release
```

File executable akan tersedia di `build\windows\x64\runner\Release\ACAPOS.exe`.

# Diagram Alir (Flowchart) - DOKA

## 1. Flowchart Utama Aplikasi

```mermaid
flowchart TD
    A([Mulai / Buka Aplikasi]) --> B[Inisialisasi App
Edge-to-edge UI + Init Notifikasi]
    B --> C[Load Session Lokal
User + PIN per akun]
    C --> D{Ada user tersimpan
dan PIN aktif?}

    D -- Ya --> E[Tampilkan Layar PIN Login]
    E --> F{Input PIN benar?}
    F -- Ya --> G[Masuk ke Home/Dashboard]
    F -- Tidak --> E
    E --> H{Pakai Biometrik?}
    H -- Ya --> I{Biometrik valid?}
    I -- Ya --> G
    I -- Tidak --> E

    D -- Tidak --> J[Tampilkan Layar Login]
    J --> K{Pilih aksi}
    K -- Login --> L[Input Email/Username + Password]
    L --> M{Valid & cocok
di SQLite lokal?}
    M -- Tidak --> J
    M -- Ya --> N[Load data akun
+ PIN per akun]
    N --> G

    K -- Register --> O[Input Data Akun]
    O --> P{Data valid &
belum terdaftar?}
    P -- Tidak --> J
    P -- Ya --> Q[Simpan akun ke SQLite lokal]
    Q --> R{Aktifkan PIN?}
    R -- Ya --> S[Set & Konfirmasi PIN
(simpan per akun)]
    R -- Tidak --> G
    S --> G

    K -- Lupa Password --> T[Input Email + Password Baru]
    T --> U{Email ditemukan?}
    U -- Tidak --> J
    U -- Ya --> V[Update password lokal]
    V --> J

    G --> W([Home / Dashboard])
```

## 2. Flowchart Catat Transaksi

```mermaid
flowchart TD
    A([User buka Tambah Transaksi]) --> B[Tampilkan form
Nominal, Kategori, Jenis, Dompet, Tanggal, Catatan]
    B --> C[Pilih Dompet
(dari 7 dompet default)]
    C --> D[Isi data transaksi]
    D --> E{Data valid?
Nominal > 0, dompet dipilih}
    E -- Tidak --> F[Tampilkan pesan error]
    F --> D
    E -- Ya --> G[Simpan transaksi ke SQLite lokal]
    G --> H[Update saldo dompet]
    H --> I{Notifikasi aktif?}
    I -- Ya --> J[Kirim notifikasi lokal
"Pemasukan/Pengeluaran dicatat"]
    I -- Tidak --> K[Lanjut]
    J --> K
    K --> L{Anggaran bulanan aktif
dan pemakaian >= 80%?}
    L -- Ya --> M[Kirim notifikasi peringatan anggaran]
    L -- Tidak --> N[Selesai]
    M --> N([Kembali ke Home / Riwayat])
```

## 3. Flowchart Bootstrap Data Lokal (Clean Install)

```mermaid
flowchart TD
    A([App dibuka / Login]) --> B[Bind user + buka DB SQLite lokal]
    B --> C{DB/tabel sudah ada?}
    C -- Belum --> D[Create tables + seed user default
bar / 123]
    C -- Sudah --> E[Lanjut]
    D --> E
    E --> F[Bootstrap data user]
    F --> G{Wallet default user ada?}
    G -- Tidak / kosong --> H[Seed 7 dompet default]
    G -- Ya --> I[Dedupe & load wallet]
    H --> I
    I --> J{Hasil wallet kosong?
(error/fallback)}
    J -- Ya --> K[Gunakan 7 dompet master di memori
+ coba persist ke DB]
    J -- Tidak --> L[Tampilkan dashboard]
    K --> L
    L --> M([Total dompet: 7, siap transaksi])
```

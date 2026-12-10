# Diagram Use Case - DOKA (Dompet Kita)

Diagram use case aplikasi DOKA (offline, SQLite lokal).

```mermaid
flowchart LR
    User([User])

    subgraph AUTH[Autentikasi & Keamanan]
      UC1((Register))
      UC2((Login))
      UC3((Lupa Password / Reset Password))
      UC4((Buat / Konfirmasi PIN))
      UC5((Login dengan PIN))
      UC6((Login Biometrik))
      UC7((Kelola PIN per Akun))
      UC8((Ganti Akun / Logout))
    end

    subgraph FIN[Manajemen Keuangan]
      UC9((Lihat Dashboard & Total Saldo))
      UC10((Lihat 7 Dompet Default))
      UC11((Catat Pemasukan))
      UC12((Catat Pengeluaran))
      UC13((Lihat Riwayat Transaksi))
      UC14((Edit / Hapus Transaksi))
      UC15((Lihat Insight / Anggaran Bulanan))
      UC16((Atur Anggaran Bulanan))
      UC17((Kelola Tabungan / Setor Tabungan))
      UC18((Lihat Riwayat Tabungan))
      UC19((Hapus Riwayat Tabungan))
      UC20((Lihat E-Statement Bulanan))
      UC21((Unduh PDF Rekap Bulanan))
    end

    subgraph SET[Pengaturan & Sistem]
      UC22((Ubah Profil / Nama))
      UC23((Ubah Password))
      UC24((Ubah Bahasa))
      UC25((Aktifkan/Nonaktifkan Notifikasi))
      UC26((Aktifkan/Nonaktifkan Biometrik))
      UC27((Hapus Data / Reset Data Lokal))
      UC28((Hapus Akun))
      UC29((Terima Notifikasi Lokal))
    end

    User --> UC1
    User --> UC2
    User --> UC3
    User --> UC4
    User --> UC5
    User --> UC6
    User --> UC7
    User --> UC8

    User --> UC9
    User --> UC10
    User --> UC11
    User --> UC12
    User --> UC13
    User --> UC14
    User --> UC15
    User --> UC16
    User --> UC17
    User --> UC18
    User --> UC19
    User --> UC20
    User --> UC21

    User --> UC22
    User --> UC23
    User --> UC24
    User --> UC25
    User --> UC26
    User --> UC27
    User --> UC28
    UC29 --> User

    UC2 -.->|opsional| UC5
    UC5 -.->|opsional| UC6
    UC1 -.->|lanjut| UC4
    UC11 -.->|update saldo| UC10
    UC12 -.->|update saldo| UC10
    UC14 -.->|update saldo| UC10
    UC16 -.->|cek batas| UC29
    UC11 -.->|konfirmasi| UC29
    UC12 -.->|konfirmasi| UC29
    UC17 -.->|pengingat| UC29
```

## Catatan
- **Aktor:** User (pengguna aplikasi Android).
- **Sistem:** DOKA offline (database SQLite lokal di perangkat, tanpa server).
- **Dompet default (7, dikelola developer):** wondr by BNI, BCA, ShopeePay, gopay, BRImo, DANA, OVO.
- **Notifikasi lokal:** konfirmasi transaksi, peringatan anggaran (>=80%), pengingat tabungan/cek anggaran harian.

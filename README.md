# Arus · Transfer antar-rekening

[![Transfer and integration tests](https://github.com/brio-amarta/arus-transfer/actions/workflows/verify.yml/badge.svg)](https://github.com/brio-amarta/arus-transfer/actions/workflows/verify.yml)
[![Kubernetes and Terraform](https://github.com/brio-amarta/arus-transfer/actions/workflows/platform.yml/badge.svg)](https://github.com/brio-amarta/arus-transfer/actions/workflows/platform.yml)

**Java 21 · Spring Boot · PostgreSQL · Flyway · WireMock · Docker**

Arus adalah layanan simulasi transfer rupiah untuk operator bank. Tujuannya menjaga saldo tetap konsisten saat pengguna mengirim ulang permintaan, transaksi berlangsung bersamaan, atau layanan pemeriksaan risiko terputus.

[Waspada Risk API](https://github.com/brio-amarta/waspada-risk) · [Kubernetes dan Terraform](deploy/README.md) · [Tes integrasi](tests/system.py)

![Layar operator Arus dalam mode terintegrasi](preview.png)

## Jalankan sendiri

Gunakan Docker Compose v2.20.3+ dengan BuildKit. Jalankan perintah berikut dari folder ini. Port 8081 harus kosong.

```sh
docker compose up -d --build
curl http://localhost:8081/actuator/health
```

Tunggu status `UP`. Buka [Arus](http://localhost:8081), lalu masukkan `operator` dan `demo1234`. Data awal meliputi Aruna (100001, Rp12.500.000), Dimas (100002, Rp3.750.000), dan Citra (100003, Rp8.000.000). Pilih **Transfer baru**, kirim Rp250.000 dari Aruna ke Dimas, lalu buka **Jurnal**. Total saldo ketiga rekening tetap Rp24.250.000.

Mode mandiri menggunakan [WireMock](mock/risk.json) untuk mengizinkan nominal di bawah Rp25 juta dan memblokir sisanya. Tinjauan manual pada gambar tersedia di mode terintegrasi bersama Waspada. Jalankan `docker compose down` dari folder ini sebelum berpindah mode.

## Menjalankan kedua layanan

Arus dapat menggunakan [Waspada](https://github.com/brio-amarta/waspada-risk) untuk memeriksa transaksi. Dari folder Arus, jalankan perintah berikut setelah menghentikan mode mandiri.

```sh
git submodule update --init
docker compose -f compose.full.yaml up -d --build
```

1. Kirim Rp5 juta di Arus dari 100001 ke 100002. Selama statusnya **Perlu tinjauan**, saldo tidak berubah.
2. Buka [Waspada](http://localhost:8082) dengan akun lokal `analyst` dan kata sandi `demo1234`. Cocokkan ID, pilih **Tinjau**, isi catatan, lalu pilih **Izinkan**.
3. Di Arus pilih **Lanjutkan** dan **Periksa kembali keputusan**. Periksa kedua sisi jurnal setelah berhasil.

Hentikan mode gabungan dengan `docker compose -f compose.full.yaml down`. Data tersimpan di volume terpisah dari mode mandiri.

```mermaid
flowchart LR
    O[Operator] --> A[Arus]
    A --> L[(PostgreSQL ledger)]
    A -->|REST dan UUID| W[Waspada]
    N[Analis] --> W
    W --> C[(PostgreSQL kasus)]
    W --> R[(Redis)]
```

Deployment Kubernetes menggunakan dua replika per aplikasi, tiga StatefulSet dan volume persisten. [Panduan infrastruktur](deploy/README.md) mencakup pengujian pada kind dan konfigurasi Terraform GKE Autopilot yang sudah divalidasi dengan mock provider. Belum ada provisioning cloud.

## Kontrak REST

Contoh ini menggunakan Python 3 untuk membuat UUID baru. Masukkan kata sandi demo ketika diminta oleh curl.

```sh
BASE=http://localhost:8081/api
KEY=$(python3 -c 'import uuid; print(uuid.uuid4())')
curl -u operator "$BASE/transfers" \
  -H "Idempotency-Key: $KEY" -H 'Content-Type: application/json' \
  -d '{"fromAccount":"100001","toAccount":"100002","amount":250000}'
curl -u operator "$BASE/transfers/$KEY/entries"
curl -u operator "$BASE/accounts"
```

Ulangi POST dengan kunci dan isi sama untuk membaca kembali transaksi tanpa debit tambahan. Ubah nominal saja untuk mencoba konflik HTTP 409. Gunakan UUID baru untuk transfer baru.

| Metode dan rute | Hasil |
| --- | --- |
| POST /api/transfers | Status bisnis transfer, termasuk hasil penolakan |
| GET /api/transfers | Maksimal 50 transaksi terbaru |
| GET /api/transfers/{id} | Satu transfer berdasarkan UUID |
| GET /api/transfers/{id}/entries | Dua nilai bertanda untuk transfer berhasil, selain itu daftar kosong |
| GET /api/accounts | Nomor, nama simulasi dan saldo rupiah |

Nominal harus berupa bilangan bulat 1–1.000.000.000. Rekening harus berbeda dan masing-masing terdiri dari enam digit. Input tidak valid menghasilkan 400, autentikasi gagal 401, rekening atau transfer yang tidak ditemukan 404. Kesalahan layanan risiko menghasilkan 503. Periksa `status` pada respons 200 untuk mengetahui hasil bisnis.

## Keputusan desain

1. [Ledger.register](src/main/java/id/demo/arus/Ledger.java) menyimpan UUID unik bersama data transfer di PostgreSQL. Proses ini selesai sebelum panggilan HTTP agar koneksi database bebas saat menunggu jaringan.
2. [RiskClient](src/main/java/id/demo/arus/RiskClient.java) mengirim UUID dan data yang sama ke layanan risiko dengan batas waktu koneksi 2 detik dan baca 4 detik. Jika gagal, transaksi tetap dapat dilanjutkan dengan kunci semula. Tidak ada debit untuk `PENDING` atau `REVIEW`.
3. Setelah keputusan tiba, `settle` mengunci transaksi dan memeriksa status terminal lagi. Untuk izin, kedua rekening dikunci berdasarkan nomor secara berurutan. Saldo dicek di dalam kunci. Debit, kredit, dua baris jurnal dan status `POSTED` masuk satu transaksi SQL. Pembatalan transaksi memulihkan semuanya.
4. `BLOCKED` dan `INSUFFICIENT` bersifat final. Transfer baru setelah saldo bertambah memerlukan ID baru. Persetujuan risiko tidak menjamin saldo mencukupi saat dana dibukukan.

Batas simulasi mencakup satu mata uang, tanpa reservasi saldo, pembalikan transaksi atau proses otomatis untuk mengulang transaksi tertunda. Semua rekening dikelola satu operator demo. Kredensial lokal dan HTTP Basic hanya untuk lingkungan pengembangan.

## Pengujian

Build Docker menjalankan empat pengujian JUnit melalui Maven. Untuk uji integrasi gunakan stack mandiri dengan data awal yang masih bersih. Skrip menghabiskan saldo pengirim pertama secara sengaja. Jalankan skrip sekali per database uji dengan Python 3.

```sh
python3 tests/integration.py
```

Skrip mengirim delapan permintaan untuk satu kunci dan lima permintaan dengan kunci berbeda yang berebut saldo yang sama. Hasil yang diharapkan masing-masing satu pembukuan dan satu transfer sukses.

# Sinkronisasi AlergiQ

## Sumber data

- Admin dan aplikasi membaca dataset master yang sama lewat Google Sheets. Enam tab inti harus lengkap. Tab visual bersifat opsional. Web memakai cache satu menit. Flutter menampilkan snapshot lokal lalu menyegarkannya di latar belakang saat data dipakai kembali.
- FAQ berasal dari `backoffice/public/faq.json` di cabang `main`. Simpan memakai revisi yang sedang ditampilkan. Kalau revisinya berubah, muat ulang editor dan periksa perbedaannya. Daftar kosong yang berhasil disimpan menghapus tombol cepat. FAQ dengan jawaban langsung melewati model AI.
- Konteks chat online mencakup maksimal enam pesan sebelumnya dari percakapan aktif. Ringkasan skrining disimpan di SQLite pada perangkat sebagai `full_json.ai_summary` bila pengguna memilih Simpan Hasil. Riwayat lama tetap dapat dibaca.

## Konfigurasi server

| Variabel | Pemakaian |
| --- | --- |
| `BACKOFFICE_ADMIN_TOKEN` | Sesi admin dan operasi tulis |
| `ALERG_SHEET_ID` | ID spreadsheet master, wajib eksplisit untuk menulis |
| `GOOGLE_SERVICE_ACCOUNT_JSON` | JSON kredensial akun layanan di server backoffice. Aktifkan Google Sheets API dan bagikan spreadsheet master dengan hak Editor kepada alamat akun layanan |
| `GITHUB_TOKEN` | Membaca revisi dan menyimpan FAQ serta metadata peristiwa chat pada repo yang dikonfigurasi. Memerlukan akses Contents untuk membaca dan menulis |
| `ALERG_BACKOFFICE_DATASET_URL` dan `ALERG_BACKOFFICE_FAQ_URL` | Opsional di proyek web untuk mengarahkan ke backoffice yang sesuai |

Jangan masukkan kredensial ke kode, APK, penyimpanan browser, atau folder public. Tanpa konfigurasi Google, operasi tulis ditolak dan formulir tetap terbuka. Draf lama dapat diunduh dari tab terkait dan ditinjau secara manual. Draf tidak ditimpa atau dipublikasikan otomatis.

Untuk perubahan satu baris, server membaca ulang ID, header dan nilai awal sebelum menulis sel yang berubah. Google Sheets tidak mengunci rentang selama proses baca lalu tulis. Jika dua admin menulis tepat bersamaan, lakukan sinkronisasi dan tinjau hasilnya.

## Verifikasi sebelum rilis

1. Jalankan `node --test test/sync.test.js` di folder backoffice dan di folder alergiq-web. Jalankan `flutter test --no-pub` dari folder aplikasi.
2. Di lingkungan uji dengan salinan dataset, coba edit satu baris dan muat ulang. Periksa konflik bila tab lain lebih dulu mengubah baris yang sama. Uji FAQ dari web dan tab chat Flutter.
3. Pastikan log baru di `backoffice/data/chat_events.json` hanya berisi metadata operasional. File lama `public/chat_logs.json` dikecualikan dari unggahan CLI lewat .vercelignore. Tinjau salinan lama di repositori dan deployment terdahulu secara terpisah. Jangan gunakan data pasien untuk pengujian.
4. Tinjau aturan dan tampilan hasil bersama tenaga kesehatan sebelum dipakai secara klinis. Skor kecocokan aturan belum dikalibrasi sebagai probabilitas medis.

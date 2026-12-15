# STB Remote (Agent + Controller)

Dua aplikasi Flutter:

- **STB Agent** dipasang di STB Android yang sudah root (diuji target: B860H V5.0, Android 10 Dan bisa berjalan di versi android diatasnya).
- **STB Controller** dipasang di HP (tidak perlu root).

Fitur v1: pairing kode, remote (D-pad, volume, media, power), ketik teks, lihat layar + tap/swipe, file manager (unggah, unduh, hapus, rename, folder baru, install APK di STB), terminal root, reboot. Koneksi: WiFi lokal, internet lewat VPN (Tailscale), atau otomatis.

## 1. Build APK lewat GitHub Actions

1. Buat akun di github.com (gratis), lalu buat repository baru (mis. `stb-remote`).
2. Upload **seluruh isi** folder ini ke repository (termasuk folder `.github`, `agent`, `controller`, `tools`). Cara termudah: dari laptop/PC, extract zip lalu drag-and-drop semua isinya ke halaman "Upload files" di GitHub.
3. Buka tab **Actions**. Workflow "Build APK" jalan otomatis saat upload selesai (atau tekan **Run workflow**).
4. Tunggu sekitar 5-10 menit sampai hijau. Buka run tersebut, bagian **Artifacts**, download:
   - `STB-Agent-APK` (untuk STB)
   - `STB-Controller-APK` (untuk HP)
   Keduanya berupa zip berisi satu file `.apk`.
5. Jika build merah, buka log langkah yang gagal, salin pesan error-nya, dan kirim ke Claude untuk diperbaiki.

APK ditandatangani dengan kunci debug bawaan Flutter, jadi bisa langsung diinstal (izinkan "install dari sumber tidak dikenal").

## 2. Pasang di STB dan HP

- **HP:** buka file `STB-Controller.apk`, install.
- **STB (pilih salah satu):**
  - Salin `STB-Agent.apk` ke flashdisk, colok ke STB, buka dengan file manager STB, install.
  - Atau lewat ADB: `adb connect 192.168.1.18:5555` lalu `adb install STB-Agent.apk`.

## 3. Pemakaian pertama

1. Buka **STB Agent** di STB. Jika muncul popup izin root (Magisk/SuperSU), pilih **Izinkan**, lalu tekan **Cek ulang** sampai tertulis "Akses root: OK".
2. Catat **alamat IP:port** dan **kode pairing** di layar TV.
3. Buka **STB Controller** di HP (satu WiFi dengan STB), tekan **Tambah STB**, isi IP lokal, kode pairing, lalu **Pairing dan simpan**.
4. Pakai tab Remote, Layar, File, Terminal.

Tips: set **DHCP reservation** di router agar IP STB tidak berubah-ubah.

## 4. Akses lewat internet (Tailscale)

1. Pasang Tailscale di HP dan di STB (Play Store / APK Tailscale), login dengan akun yang sama.
2. Di Controller, buka pengaturan koneksi STB, isi **IP internet / VPN** dengan IP Tailscale STB (100.x.y.z).
3. Mode **Otomatis** mencoba WiFi lokal dulu, kalau gagal pindah ke VPN.

Jangan buka port STB langsung ke internet.

## 5. Mode akses penuh

Secara default Agent hanya mengizinkan folder `/sdcard`, dan terminal dimatikan. Untuk membuka terminal dan semua folder sistem, nyalakan **Mode akses penuh** di aplikasi STB Agent (lewat remote TV).

## Batasan versi 1 (jujur)

- Lalu lintas lokal memakai HTTP biasa (tidak terenkripsi). Token ada di header; di WiFi yang tidak dipercaya, gunakan VPN. Enkripsi TLS bisa ditambah di versi berikutnya.
- Layar berupa tangkapan PNG berulang (sekitar 1-3 fps di WiFi lokal), bukan video. Video hardware bisa tampil hitam.
- Lewat internet, layar dan transfer file lebih lambat.
- Ketik teks hanya mendukung karakter ASCII.
- Unduh/unggah belum bisa dilanjutkan (resume) jika terputus; belum ada thumbnail di daftar file.
- Foto/video yang diunduh otomatis masuk Galeri HP; file lain disimpan di folder aplikasi dan bisa dibagikan/disimpan lewat tombol "Bagikan/Simpan".
- Beberapa firmware STB mematikan aplikasi latar belakang atau memblokir auto-start saat boot; jika begitu, buka Agent sekali setelah STB menyala.
- Kode ini ditulis tanpa bisa dites di STB asli, jadi kemungkinan perlu beberapa putaran perbaikan.

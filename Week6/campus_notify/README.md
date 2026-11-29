# 06 — Authentication, Security & FCM (Campus Notification App)

Implementasi codelab [#06 Authentication, Security & FCM](https://jti-polinema.github.io/flutter-codelab/06-minggu-6-authentication-security-fcm/index.html).

## Fitur utama

- Login mock (siap diganti Firebase Auth) + **guard route** GoRouter: belum login selalu ke `/login`.
- Access & refresh token hanya di **flutter_secure_storage** (Keychain/Keystore), tidak pernah di SharedPreferences.
- **Dio interceptor**: 401 -> refresh token sekali -> ulangi request; refresh gagal -> token dihapus, kembali ke `/login`.
- **FCM**: izin notifikasi, `getToken` + `onTokenRefresh` dikirim ke `POST /devices`, langganan topik `pengumuman-kampus`.
- Payload gabungan `notification` + `data`; klik membuka `/pengumuman/:id` pada state foreground, background, dan terminated.
- Halaman Debug di beranda: status FCM, token **terpotong** (12 karakter + `...`), toggle topik, tes API.

## Stack

Flutter 3.41 · Riverpod · GoRouter · Dio · flutter_secure_storage · firebase_core · firebase_messaging · flutter_local_notifications

## Struktur

```
lib/
├── main.dart                  # init Firebase, router + guard, handler 3 state
├── routes.dart                # konstanta rute (dipakai GoRouter & deep link FCM)
├── data/
│   ├── auth_repository.dart   # mock login/refresh
│   ├── token_store.dart       # secure storage
│   ├── api_client.dart        # Dio + refresh otomatis
│   └── api_errors.dart        # DioException -> pesan ramah
├── providers/
│   ├── auth_provider.dart
│   └── push_provider.dart     # izin + token + topik setelah login
├── messaging/
│   ├── push_service.dart      # FCM + local notification
│   └── route_parser.dart      # routeFromMessage (fungsi murni)
└── pages/ login_page.dart · home_page.dart · announcement_page.dart
test/ auth_push_test.dart · api_client_test.dart
docs/ ai-challenge.md · fcm-payload.json
```

## Cara menjalankan

1. Buat project di Firebase Console, tambahkan aplikasi Android dengan package
   `id.ac.polinema.campus_notify`, unduh `google-services.json` ke `android/app/`.
   (Plugin `google-services` otomatis aktif bila file itu ada.)
   Untuk iOS: tambahkan `GoogleService-Info.plist`, APNs key, dan capability Push.
2. `flutter pub get`
3. `flutter run` di perangkat fisik / emulator dengan Google Play.
4. Login dengan email apa pun yang mengandung `@` dan kata sandi ≥ 6 karakter.

Tanpa langkah 1 aplikasi tetap jalan (login, secure storage, guard), hanya FCM yang nonaktif.

Kirim uji dari Firebase Console -> Messaging, atau via FCM HTTP v1 memakai
[docs/fcm-payload.json](docs/fcm-payload.json).

## Testing

```
flutter analyze
flutter test
```

Test mencakup parsing route, masking token, login/logout via provider, pemetaan error,
serta interceptor Dio (401 -> refresh sekali -> retry; refresh gagal -> sesi dibersihkan).

## Optimasi rebuild widget

Beranda memisahkan daftar pengumuman yang statis dari panel debug. Status FCM, kesiapan
toggle topik, tombol tes API, dan pesan hasil API berlangganan ke state Riverpod masing-masing
dengan `select`, sehingga perubahan state hanya membangun ulang bagian UI yang membutuhkan.
State toggle topik juga diisolasi pada widgetnya sendiri; daftar pengumuman menggunakan
widget `const` agar tetap stabil ketika panel debug berubah.

## Lazy loading daftar

Beranda menggunakan `ListView.builder` agar item daftar dibuat saat diperlukan, bukan
dibangun sekaligus sebagai kumpulan child. Saat ini daftar masih berisi tiga ID contoh.
Pagination dan optimasi gambar belum diterapkan karena project belum memiliki sumber data
pengumuman maupun URL gambar; keduanya perlu disesuaikan dengan kontrak backend yang nyata.

## Optimasi jaringan dan cache

`GET` dapat diulang maksimal dua kali dengan jeda bertahap jika terjadi timeout atau gangguan
koneksi; request selain `GET` tidak diulang untuk menghindari pengiriman ganda. Tes API pada
panel debug memakai cache memori selama dua menit. Jika jaringan gagal setelah respons pernah
tersimpan, UI memberi label bahwa hasil berasal dari cache offline. Cache hanya menyimpan
respons sukses JSON, dipisah berdasarkan URL dan token sesi, dibatasi 50 entri, serta
maksimal 5 MB; cache ini juga menghormati `Cache-Control: no-store`. Data hanya tersimpan
selama proses aplikasi berjalan.

Base URL API masih placeholder (`example-campus-api.test`), sehingga koneksi nyata memerlukan
backend yang valid.

## Matriks pengujian tiga app state

Payload: `docs/fcm-payload.json` (notification + `data.route=/pengumuman/3`).

| State | Yang diharapkan | Cara uji | Hasil | Bukti |
|---|---|---|---|---|
| Foreground | Banner lokal muncul, klik masuk ke `/pengumuman/3` | Aplikasi terbuka, kirim dari console/backend | _belum diuji_ | `screenshots/foreground.png` |
| Background | Banner sistem muncul, klik masuk ke rute yang benar | Tekan Home, kirim, klik banner | _belum diuji_ | `screenshots/background.png` |
| Terminated | Aplikasi terbuka ke rute yang benar via `getInitialMessage` | Swipe-close aplikasi, kirim, klik banner | _belum diuji_ | `screenshots/terminated.png` |

## Prinsip keamanan yang diterapkan

- Token tidak di-hardcode, tidak di-log penuh (`maskToken`), tidak tampil penuh di UI.
- Refresh token hanya dikirim lewat body POST HTTPS, tidak lewat query URL.
- Topik untuk broadcast; pesan personal (nilai, tagihan) memakai token perangkat.

## Refleksi

1. Mengapa refresh token tidak boleh disimpan di SharedPreferences? _…_
2. Apa yang rusak bila `onTokenRefresh` diabaikan selama satu semester? _…_
3. Kapan memakai topik vs token perangkat? _…_
4. Bagian draf AI yang ditolak/diperbaiki: lihat [docs/ai-challenge.md](docs/ai-challenge.md).

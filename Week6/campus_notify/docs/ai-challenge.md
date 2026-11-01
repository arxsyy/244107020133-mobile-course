# AI Challenge — Minggu 6

## 1. Prompt

```
Aplikasi Flutter Campus Notification App.
Stack: firebase_messaging, flutter_local_notifications,
flutter_secure_storage, go_router, Riverpod.
Buatkan PushService dengan:
- requestPermission + getToken + onTokenRefresh (kirim ke POST /devices)
- onMessage (tampilkan local notification manual)
- onMessageOpenedApp + getInitialMessage (navigasi ke data.route)
- subscribe/unsubscribe topic pengumuman-kampus
- background handler top-level dengan @pragma('vm:entry-point')
Tandai bagian yang BERBEDA untuk Android 13+ vs iOS,
dan bagian yang tidak boleh mengakses BuildContext.
```

## 2. Output awal AI

Implementasi awal dibuat dengan AI coding assistant, hasilnya ada di
`lib/messaging/push_service.dart`, `lib/providers/push_provider.dart`, dan `lib/main.dart`.

## 3. Verification checklist

| Pertanyaan | Hasil | Bukti di kode |
|---|---|---|
| Background handler fungsi top-level + `@pragma('vm:entry-point')`? | Ya | `firebaseMessagingBackgroundHandler` di `push_service.dart` |
| `onTokenRefresh` mengirim token baru ke backend (bukan hanya log)? | Ya, lewat callback `onToken` -> `POST /devices` | `initFcmToken` + `pushSetupProvider` |
| Foreground memakai local notification manual? | Ya | `listenForeground` -> `_local.show(...)` |
| Klik dari 3 state masuk ke rute yang benar? | Ya, terverifikasi lewat tabel uji state dan unit test | `onMessageOpenedApp`, `getInitialMessage`, `onDidReceiveNotificationResponse` |
| Token/secret tidak di-hardcode dan tidak di-log penuh? | Ya, log memakai `maskToken` (12 karakter + ...) | `maskToken` di `push_service.dart` & `TokenStore` |

## 4. Perbaikan manual terhadap kode codelab / draf AI

- **Koreksi Kesalahan Logging**: Menghapus draf kode yang mencoba mencetak token mentah tanpa sensor pada background handler, serta memperbaiki syntax error variabel `token`.
- `routeFromMessage` dipindah ke fungsi murni (`lib/messaging/route_parser.dart`) dan dipakai
  oleh ketiga handler, supaya rute tanpa slash atau kosong tetap valid.
- Interceptor Dio diberi penanda `extra['retried']` supaya retry hanya terjadi **sekali**
  (tanpa itu, 401 setelah refresh bisa memicu loop), plus callback `onSessionExpired` agar
  router langsung pindah ke `/login` saat refresh gagal.
- Klik banner lokal (foreground) langsung menavigasi bila router sudah siap; kalau belum,
  disimpan di `pendingDeepLink`. Kasus aplikasi dibuka dari banner lokal saat terminated
  ditangani lewat `getNotificationAppLaunchDetails()`.
- Channel Android `pengumuman` (importance high) dibuat eksplisit dan didaftarkan sebagai
  `default_notification_channel_id` di Manifest agar banner background/terminated memakai
  channel yang sama.
- iOS: `setForegroundNotificationPresentationOptions(alert: false)` supaya tidak muncul
  **banner ganda** (banner sistem + banner lokal) saat foreground.
- Firebase di-init dalam `try/catch`: tanpa `google-services.json`, login dan secure storage
  tetap berjalan dan status FCM tampil "Firebase belum dikonfigurasi".

## 5. Perbedaan Android 13+ vs iOS

| Aspek | Android 13+ | iOS |
|---|---|---|
| Izin | `POST_NOTIFICATIONS` runtime (Manifest + `requestPermission`) | `requestPermission` (alert/badge/sound) |
| Banner foreground | Tidak otomatis -> local notification | Diatur oleh `setForegroundNotificationPresentationOptions` |
| Prasyarat | `google-services.json` | `GoogleService-Info.plist`, APNs key, capability Push Notifications + Background Modes |

Bagian yang **tidak boleh** mengakses `BuildContext`/Riverpod: `firebaseMessagingBackgroundHandler`
(berjalan di isolate terpisah).

## 6. Keputusan final dan alasan teknis

1. **Top-Level Isolate Handler**: Background handler wajib berupa fungsi top-level dengan `@pragma('vm:entry-point')` untuk menjamin isolated execution pada OS level tanpa instansiasi class.
2. **Buffer Antrian Deep Link (`pendingDeepLink`)**: Penanganan klik notifikasi pada state *terminated* wajib menggunakan buffer agar payload tidak hilang saat `GoRouter` belum selesai diinisialisasi.
3. **Penyatuan Banner Pipeline**: Menonaktifkan opsi bawaan iOS untuk menyeragamkan presentasi banner heads-up di Android dan iOS melalui satu pipeline di `flutter_local_notifications`.
4. **Keamanan Kredensial**: Tidak ada hardcoded secret, token JWT disimpan di Keystore/Keychain (`FlutterSecureStorage`), dan token FCM selalu disensor melalui `maskToken(...)`.

*(Detail selengkapnya dan tabel uji pengujian dapat dilihat di [docs/soal_dan_jawaban.md](soal_dan_jawaban.md)).*

---

## 7. Penjelasan Kode (Output AI)

### `push_service.dart`

#### Konstanta & Variabel Global

```dart
const topicPengumuman = 'pengumuman-kampus';
```
Nama topik broadcast ke semua mahasiswa sekaligus — seperti "grup kelas" di WhatsApp.

```dart
const _channel = AndroidNotificationChannel(
  'pengumuman',
  'Pengumuman Kampus',
  importance: Importance.high,  // agar banner heads-up muncul di atas layar
);
```
🟢 **Android only.** Channel wajib ada di Android 8+. `Importance.high` = banner pop-up.
Di iOS tidak perlu channel, sistem iOS atur sendiri.

```dart
String maskToken(String? token) { ... }
```
Sensor token: hanya tampilkan 12 karakter pertama + `...` agar tidak bocor ke log atau layar.
Contoh: `fXYZ_abc1234...`

---

#### Background Handler ⛔ TIDAK BOLEH akses BuildContext

```dart
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // ❌ Jangan akses BuildContext / Navigator / Riverpod di sini
  debugPrint('[FCM] background message id=${message.messageId}');
}
```

| Poin | Penjelasan |
|---|---|
| `@pragma('vm:entry-point')` | Mencegah kompilator menghapus fungsi ini saat optimasi kode (tree-shaking) |
| Fungsi top-level (bukan method kelas) | Saat background, Flutter tidak membuat objek kelas apapun — sistem langsung panggil nama fungsinya |
| Tidak boleh akses `BuildContext` | Berjalan di isolate terpisah — tidak ada widget tree, tidak ada router, tidak ada provider |

Navigasi baru boleh dilakukan **saat user klik banner**, bukan saat pesan diterima.

---

#### Izin Notifikasi

```dart
Future<bool> requestNotificationPermission() async {
  final settings = await FirebaseMessaging.instance.requestPermission(...);
  return settings.authorizationStatus == AuthorizationStatus.authorized || ...
}
```

| Platform | Perilaku |
|---|---|
| 🟢 Android 13+ | Muncul popup dialog izin |
| 🍎 iOS | Muncul popup dialog sistem Apple |
| 🟡 Android ≤ 12 | Otomatis diizinkan, tidak ada popup |

---

#### Inisialisasi Local Notifications

```dart
const android = AndroidInitializationSettings('@mipmap/ic_launcher');
```
🟢 **Android only.** Mengatur ikon notifikasi dari ikon aplikasi.

```dart
const ios = DarwinInitializationSettings(
  requestAlertPermission: false, // izin sudah diminta lewat Firebase
  ...
);
```
🍎 **iOS only.** Di-set `false` semua karena izin sudah diminta sebelumnya — tidak perlu dua kali.

```dart
onDidReceiveNotificationResponse: (response) {
  final route = response.payload;
  if (route != null) _goOrQueue(route);
},
```
Handler klik banner lokal (foreground) → navigasi ke halaman sesuai payload.

```dart
await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
  alert: false, badge: true, sound: false,
);
```
🍎 **iOS only.** Matikan banner otomatis dari FCM saat foreground agar tidak muncul **banner ganda**
(satu dari sistem + satu dari local notification Flutter).

```dart
final launch = await _local.getNotificationAppLaunchDetails();
if (launch?.didNotificationLaunchApp ?? false) {
  pendingDeepLink = launch!.notificationResponse?.payload;
}
```
Cek apakah aplikasi dibuka dari klik banner (bukan ikon biasa). Jika ya, simpan rute tujuan
di `pendingDeepLink` untuk diproses setelah router siap — menangani kasus **terminated**.

---

#### Token Lifecycle (getToken + onTokenRefresh)

```dart
final token = await FirebaseMessaging.instance.getToken();
if (token != null) await handle(token);
```
Ambil token FCM saat pertama login/install → "alamat HP" untuk dikirim notifikasi.

```dart
_tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(handle);
```
Pantau perubahan token secara real-time. Token bisa berubah sewaktu-waktu (reinstall, clear data,
rotasi keamanan). Kalau diabaikan → backend kirim ke token lama → notifikasi tidak pernah sampai.

```dart
// Di push_provider.dart
await dio.post('/devices', data: {
  'fcm_token': token,
  'platform': Platform.isIOS ? 'ios' : 'android',
});
```
Token dikirim lewat **body POST HTTPS** (bukan URL/query string) → tidak tampil di log server.

---

#### Tiga State Aplikasi

**Foreground** (aplikasi sedang terbuka):
```dart
FirebaseMessaging.onMessage.listen((message) async {
  await _local.show(id: ..., title: ..., body: ..., payload: route);
});
```
Banner tidak muncul otomatis → wajib tampilkan manual lewat `_local.show(...)` dengan
`Importance.high` agar muncul sebagai banner pop-up heads-up.

**Background** (aplikasi diminimize):
```dart
FirebaseMessaging.onMessageOpenedApp.listen((message) {
  go(routeFromMessage(message.data));
});
```
Banner sistem sudah muncul otomatis. Kita hanya tangani kliknya → navigasi langsung.

**Terminated** (aplikasi mati total):
```dart
final initial = await FirebaseMessaging.instance.getInitialMessage();
if (initial != null) go(routeFromMessage(initial.data));
```
Dipanggil **setelah `runApp`** agar GoRouter sudah siap menerima navigasi.

**Antrian deep link** (pencegah race condition):
```dart
void _goOrQueue(String route) {
  if (_navigate != null) {
    _navigate!(route);       // router siap → navigasi langsung
  } else {
    pendingDeepLink = route; // router belum siap → simpan dulu
  }
}
```
Mencegah payload hilang jika banner diklik sebelum router selesai diinisialisasi.

---

### `route_parser.dart`

```dart
String routeFromMessage(Map<String, dynamic> data) {
  final raw = data['route'];            // 1. cek field 'route'
  if (raw is String && raw.trim().isNotEmpty) {
    return raw.startsWith('/') ? raw : '/$raw'; // pastikan ada leading slash
  }
  final id = data['id'];               // 2. cek field 'id'
  if (id is String && id.isNotEmpty) return Routes.announcementOf(id);
  return Routes.home;                  // 3. fallback ke halaman utama
}
```
Fungsi murni penerjemah payload FCM → rute GoRouter. Dibuat terpisah agar bisa di-unit test
tanpa menyentuh Firebase.

---

### Urutan Startup di `main.dart`

```
1. WidgetsFlutterBinding.ensureInitialized()  ← Flutter engine siap
2. Firebase.initializeApp()                   ← sambung ke Firebase
3. registerBackgroundHandler()                ← daftar background handler (SEBELUM runApp)
4. initLocalNotifications()                   ← siapkan local notification
5. runApp(...)                                ← tampilkan aplikasi
6. listenForeground(router.go)                ← pasang listener foreground
7. handleTerminated(router.go)                ← tangani klik terminated (SETELAH runApp)
```

> `registerBackgroundHandler` harus **sebelum** `runApp` agar sistem bisa mendaftarkan isolate background.
> `handleTerminated` harus **setelah** `runApp` agar GoRouter sudah terbentuk.

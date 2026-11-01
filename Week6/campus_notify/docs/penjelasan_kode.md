# Penjelasan Kode PushService — Campus Notify (Minggu 6)

> Dokumen ini menjelaskan **setiap bagian kode** secara sederhana,
> sambil menandai mana yang khusus **Android 13+**, mana yang khusus **iOS**,
> dan mana yang **tidak boleh menyentuh BuildContext/Riverpod**.

---

## 🗂️ Peta File yang Terlibat

```
lib/
├── main.dart                  ← titik masuk, memanggil semua init
├── messaging/
│   ├── push_service.dart      ← inti logika FCM & local notification
│   └── route_parser.dart      ← konversi payload FCM → rute halaman
└── providers/
    └── push_provider.dart     ← menghubungkan FCM ke backend & Riverpod
```

---

## 📄 `push_service.dart` — Penjelasan Baris per Baris

### 🔹 Bagian 1 — Konstanta & Variabel Global

```dart
const topicPengumuman = 'pengumuman-kampus';
```
**Apa ini?**
Nama topik/channel untuk broadcast ke *semua* mahasiswa sekaligus.
Bayangkan seperti "grup kelas" di WhatsApp — satu pesan dikirim, semua yang join grup menerimanya.

---

```dart
const _channel = AndroidNotificationChannel(
  'pengumuman',            // id channel, harus sama dengan di AndroidManifest.xml
  'Pengumuman Kampus',     // nama yang tampil di Pengaturan HP
  description: 'Notifikasi pengumuman dari kampus',
  importance: Importance.high,  // agar banner muncul di atas layar (heads-up)
);
```
**Apa ini?** 🟢 *Khusus Android*

Di Android 8+, setiap notifikasi harus punya "saluran" (channel). `Importance.high` berarti notifikasi akan muncul sebagai **banner pop-up** di atas layar, bukan hanya ikon kecil di status bar.

> Di iOS tidak perlu channel seperti ini — sistem iOS sudah atur sendiri.

---

```dart
final _local = FlutterLocalNotificationsPlugin();
```
**Apa ini?**
Objek utama untuk menampilkan notifikasi lokal dari dalam aplikasi sendiri (bukan dari server FCM).
Seperti "pengeras suara" yang dikontrol Flutter langsung.

---

```dart
final latestFcmToken = ValueNotifier<String?>(null);
String? pendingDeepLink;
void Function(String route)? _navigate;
```
**Apa ini?**
Tiga "kotak penyimpanan sementara":
- `latestFcmToken` → menyimpan token FCM terbaru untuk ditampilkan di UI debug (sudah disensor/dipotong).
- `pendingDeepLink` → menyimpan rute halaman tujuan jika router belum siap saat notifikasi diklik.
- `_navigate` → menyimpan fungsi navigasi `go(route)` yang diserahkan dari `main.dart`.

---

```dart
String maskToken(String? token) {
  if (token == null || token.isEmpty) return '-';
  return token.length <= 12 ? '$token...' : '${token.substring(0, 12)}...';
}
```
**Apa ini?**
Fungsi **sensor token**. Token FCM itu panjang dan rahasia, seperti nomor kartu kredit. Fungsi ini hanya menampilkan 12 karakter pertama + `...` agar tidak bocor ke log atau layar.

Contoh: `fXYZ_abc123456789XYZ` → tampil sebagai `fXYZ_abc1234...`

---

### 🔹 Bagian 2 — Background Handler

```dart
@pragma('vm:entry-point')                                     // ⚠️ WAJIB
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // ❌ JANGAN akses BuildContext / Riverpod / Navigator di sini!
  debugPrint('[FCM] background message id=${message.messageId}');
}
```
**Apa ini?**

Fungsi ini dipanggil sistem **ketika HP menerima notifikasi saat aplikasi tidak aktif / di-minimize**.
Dia berjalan di **"proses" tersendiri yang terpisah** dari tampilan aplikasi (disebut *isolate*).

Karena terpisah, dia **tidak bisa**:
- Akses widget / halaman (`BuildContext`)
- Akses provider Riverpod
- Navigasi ke halaman mana pun

Dia hanya boleh: menyimpan data ringan, menulis ke database lokal, atau sekadar mencetak log.

**Kenapa `@pragma('vm:entry-point')`?**
Ini seperti memberi "tanda merah" ke kompilator: *"Jangan hapus fungsi ini saat optimasi kode!"*
Tanpa tanda ini, fungsi bisa dihapus otomatis dan sistem tidak bisa menemukannya saat HP menerima notifikasi di background.

**Kenapa HARUS fungsi top-level (bukan method kelas)?**
Karena saat background, Flutter **tidak membuat objek kelas apa pun** — sistem langsung memanggil nama fungsinya. Kalau dibungkus dalam kelas, sistem tidak tahu cara membuat objek kelas tersebut.

---

```dart
void registerBackgroundHandler() {
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
}
```
**Apa ini?**
Mendaftarkan handler di atas ke Firebase. Dipanggil sekali di `main.dart` sebelum `runApp`.

---

### 🔹 Bagian 3 — Izin Notifikasi

```dart
Future<bool> requestNotificationPermission() async {
  final settings = await FirebaseMessaging.instance.requestPermission(
    alert: true, badge: true, sound: true,
    announcement: false, carPlay: false, criticalAlert: false,
  );
  return settings.authorizationStatus == AuthorizationStatus.authorized ||
      settings.authorizationStatus == AuthorizationStatus.provisional;
}
```
**Apa ini?**

Meminta izin kepada pengguna untuk menampilkan notifikasi.

| Platform | Perilaku |
|---|---|
| 🟢 **Android 13+** | Muncul dialog popup "Izinkan notifikasi?" |
| 🍎 **iOS** | Muncul dialog popup sistem khas Apple |
| 🟡 **Android ≤ 12** | Langsung diizinkan tanpa popup (otomatis `authorized`) |

---

### 🔹 Bagian 4 — Inisialisasi Local Notifications

```dart
Future<void> initLocalNotifications() async {
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
```
**Apa ini?** 🟢 *Khusus Android*
Mengatur icon notifikasi untuk Android menggunakan icon aplikasi (`ic_launcher`).

---

```dart
  const ios = DarwinInitializationSettings(
    requestAlertPermission: false,  // izin sudah diminta lewat Firebase
    requestBadgePermission: false,
    requestSoundPermission: false,
  );
```
**Apa ini?** 🍎 *Khusus iOS*
Mengatur pengaturan awal untuk iOS. Izin di-set `false` semua karena sudah diminta lewat `requestNotificationPermission()` di atas — tidak perlu diminta dua kali.

---

```dart
  await _local.initialize(
    settings: const InitializationSettings(android: android, iOS: ios),
    onDidReceiveNotificationResponse: (response) {
      final route = response.payload;
      if (route != null) _goOrQueue(route);
    },
  );
```
**Apa ini?**
Menyalakan plugin local notification. Bagian `onDidReceiveNotificationResponse` adalah **handler klik banner lokal** — ketika pengguna mengetuk banner, kode ini dijalankan untuk membuka halaman yang sesuai.

`_goOrQueue(route)` artinya: "Kalau router sudah siap → langsung navigasi. Kalau belum → simpan dulu di antrian."

---

```dart
  await _local
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(_channel);
```
**Apa ini?** 🟢 *Khusus Android*
Mendaftarkan channel notifikasi `pengumuman` ke sistem Android. Tanpa ini, banner pop-up heads-up tidak akan muncul di Android 8+.

---

```dart
  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: false, badge: true, sound: false,
  );
```
**Apa ini?** 🍎 *Khusus iOS*
Perintah ke iOS: "Ketika aplikasi sedang terbuka (*foreground*), **jangan tampilkan banner otomatis dari FCM**. Biarkan kita yang tampilkan manual lewat local notification."

Ini mencegah **banner ganda** (satu dari FCM sistem + satu dari local notification Flutter).

---

```dart
  final launch = await _local.getNotificationAppLaunchDetails();
  if (launch?.didNotificationLaunchApp ?? false) {
    pendingDeepLink = launch!.notificationResponse?.payload;
  }
```
**Apa ini?**
Mengecek: "Apakah pengguna membuka aplikasi ini dengan cara mengklik banner notifikasi (bukan ikon biasa)?"

Jika ya, simpan rute tujuannya di `pendingDeepLink` untuk diproses setelah router siap.
Ini menangani kasus **aplikasi terminated** (mati total) lalu dibuka lewat klik notifikasi lokal.

---

### 🔹 Bagian 5 — Token Lifecycle (getToken + onTokenRefresh)

```dart
Future<void> initFcmToken(
    {required Future<void> Function(String token) onToken}) async {
```
**Apa ini?**
Fungsi utama manajemen token. Menerima `onToken` sebagai *callback* — artinya yang memanggil fungsi ini menentukan "apa yang dilakukan dengan token tersebut" (biasanya: kirim ke backend).

---

```dart
  Future<void> handle(String token) async {
    latestFcmToken.value = token;
    debugPrint('[FCM] token=${maskToken(token)}'); // hanya 12 karakter, aman
    try {
      await onToken(token);             // kirim token ke backend
    } catch (e) {
      debugPrint('[FCM] gagal kirim token ke backend: $e');
    }
  }
```
**Apa ini?**
Fungsi dalam (*inner function*) yang dijalankan setiap kali ada token baru.
Urutannya: simpan token → log (sensor) → kirim ke backend.
Jika pengiriman ke backend gagal, error dicatat dan **tidak menyebabkan crash aplikasi**.

---

```dart
  final token = await FirebaseMessaging.instance.getToken();
  if (token != null) await handle(token);
```
**Apa ini?**
**Mengambil token FCM saat pertama kali** (saat login/install). Token ini adalah "alamat HP" untuk dikirim notifikasi.

---

```dart
  await _tokenRefreshSub?.cancel();
  _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(handle);
```
**Apa ini?**
**Memantau perubahan token** secara real-time. Token bisa berubah kapan saja (reinstall, hapus data, rotasi keamanan otomatis Google). Kalau perubahan ini diabaikan, backend akan terus kirim notifikasi ke "alamat lama" yang sudah tidak valid → notifikasi tidak pernah sampai.

`.cancel()` di awal memastikan tidak ada listener duplikat jika fungsi dipanggil lebih dari sekali.

---

```dart
  await subscribeTopic();
}

Future<void> subscribeTopic() =>
    FirebaseMessaging.instance.subscribeToTopic(topicPengumuman);

Future<void> unsubscribeTopic() =>
    FirebaseMessaging.instance.unsubscribeFromTopic(topicPengumuman);
```
**Apa ini?**
Mendaftar/berhenti langganan topik `pengumuman-kampus`. Setelah `subscribeToTopic`, HP ini akan menerima semua pesan yang dikirim ke topik tersebut — seperti bergabung ke grup broadcast.

---

### 🔹 Bagian 6 — Tiga State Aplikasi

#### State 1: Foreground (Aplikasi Sedang Terbuka)

```dart
void listenForeground(void Function(String route) go) {
  _navigate = go;

  FirebaseMessaging.onMessage.listen((message) async {
    final route = routeFromMessage(message.data);
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channel.id, _channel.name,
        channelDescription: _channel.description,
        importance: Importance.high, priority: Priority.high,
      ),
      iOS: const DarwinNotificationDetails(),
    );
    await _local.show(
      id: message.hashCode,
      title: message.notification?.title ?? 'Pengumuman',
      body: message.notification?.body ?? '',
      notificationDetails: details,
      payload: route,   // ← rute disimpan di payload untuk dibaca saat diklik
    );
  });
```
**Apa ini?**
Ketika aplikasi sedang aktif dibuka dan ada notifikasi masuk:
- Android dan iOS **tidak otomatis** menampilkan banner heads-up dari FCM.
- Jadi kita tampilkan **secara manual** lewat `_local.show(...)` dengan prioritas tinggi.
- `payload: route` menyimpan tujuan halaman di dalam notifikasi itu sendiri, dibaca saat pengguna mengetuk banner.

---

#### State 2: Background (Aplikasi Diminimize / di Recent Apps)

```dart
  FirebaseMessaging.onMessageOpenedApp.listen((message) {
    go(routeFromMessage(message.data));
  });
}
```
**Apa ini?**
Ketika aplikasi ada di background (minimize) dan pengguna **mengklik banner notifikasi**:
- Sistem Android/iOS membawa aplikasi kembali ke layar.
- Event `onMessageOpenedApp` terpanggil.
- Kita baca payload dan langsung navigasi ke halaman yang sesuai.

> Berbeda dengan foreground — di background, banner sistem sudah muncul otomatis. Kita hanya perlu tangani kliknya.

---

#### State 3: Terminated (Aplikasi Mati Total)

```dart
Future<void> handleTerminated(void Function(String route) go) async {
  _navigate = go;

  // Dibuka dari notifikasi FCM (banner sistem)
  final initial = await FirebaseMessaging.instance.getInitialMessage();
  if (initial != null) go(routeFromMessage(initial.data));

  // Dibuka dari notifikasi lokal yang tersimpan
  final pending = pendingDeepLink;
  if (pending != null) {
    pendingDeepLink = null;
    go(pending);
  }
}
```
**Apa ini?**
Ketika aplikasi benar-benar mati (di-swipe/kill) dan pengguna klik banner notifikasi untuk membuka aplikasi:
- `getInitialMessage()` mengambil notifikasi FCM yang memicu pembukaan aplikasi.
- `pendingDeepLink` mengambil rute dari notifikasi **lokal** yang sudah disimpan sebelumnya di `initLocalNotifications`.
- Fungsi ini dipanggil **setelah `runApp`** agar router sudah siap menerima navigasi.

---

```dart
void _goOrQueue(String route) {
  final go = _navigate;
  if (go != null) {
    go(route);           // router sudah siap → langsung navigasi
  } else {
    pendingDeepLink = route;   // router belum siap → simpan dulu
  }
}
```
**Apa ini?**
Fungsi penjaga *race condition*. Kadang banner diklik sebelum router Flutter selesai dibuat. Daripada crash, rute disimpan dulu di `pendingDeepLink` dan akan diproses ketika `handleTerminated` dipanggil.

---

## 📄 `route_parser.dart` — Konversi Payload FCM ke Rute

```dart
String routeFromMessage(Map<String, dynamic> data) {
  final raw = data['route'];
  if (raw is String && raw.trim().isNotEmpty) {
    final route = raw.trim();
    return route.startsWith('/') ? route : '/$route'; // pastikan ada slash di awal
  }
  final id = data['id'];
  if (id is String && id.isNotEmpty) return Routes.announcementOf(id);
  return Routes.home;  // fallback ke halaman utama
}
```
**Apa ini?**
Fungsi penerjemah: mengubah isi data payload FCM menjadi rute GoRouter.

Prioritas pembacaan:
1. Kalau ada field `route` → pakai langsung (tambahkan `/` jika belum ada).
2. Kalau ada field `id` → buat rute `/pengumuman/{id}`.
3. Kalau dua-duanya kosong → pulang ke halaman utama `/`.

Fungsi ini sengaja dibuat **murni** (tidak ada Firebase, tidak ada widget) agar bisa di-*unit test* dengan mudah.

---

## 📄 `push_provider.dart` — Jembatan FCM ke Backend & Riverpod

```dart
final firebaseReadyProvider = Provider<bool>((ref) => false);
```
**Apa ini?**
Provider yang memberitahu seluruh aplikasi: "Apakah Firebase sudah siap?" Nilainya di-override di `main.dart` setelah Firebase berhasil diinisialisasi. Jika belum ada `google-services.json`, nilainya tetap `false` dan fitur FCM dimatikan — tapi login dan penyimpanan aman tetap berjalan.

---

```dart
enum PushStatus { firebaseNotConfigured, permissionDenied, ready }
```
**Apa ini?**
Tiga kemungkinan status FCM:
- `firebaseNotConfigured` → file konfigurasi Firebase belum dipasang.
- `permissionDenied` → pengguna menolak izin notifikasi.
- `ready` → semua OK, notifikasi aktif.

---

```dart
final pushSetupProvider = FutureProvider<PushStatus>((ref) async {
  if (!ref.watch(firebaseReadyProvider)) return PushStatus.firebaseNotConfigured;

  final granted = await requestNotificationPermission();
  if (!granted) return PushStatus.permissionDenied;

  final dio = ref.read(apiClientProvider);
  await initFcmToken(onToken: (token) async {
    await dio.post('/devices', data: {
      'fcm_token': token,
      'platform': Platform.isIOS ? 'ios' : 'android',
    });
  });
  return PushStatus.ready;
});
```
**Apa ini?**
Provider yang menjalankan **seluruh proses setup FCM** secara berurutan setelah pengguna login:
1. Cek Firebase sudah siap? Jika tidak → berhenti.
2. Minta izin notifikasi → jika ditolak → berhenti.
3. Ambil token FCM dan kirim ke backend via `POST /devices`.
4. Berhasil semua → status `ready`.

Token dikirim lewat **body HTTP POST** (bukan URL/query string) sehingga tidak tampil di log server.

---

## 📄 `main.dart` — Urutan Pemanggilan di Startup

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();     // 1. Flutter engine siap

  try {
    await Firebase.initializeApp();              // 2. Sambungkan ke Firebase
    registerBackgroundHandler();                 // 3. Daftarkan background handler
    await initLocalNotifications();              // 4. Siapkan local notification
    firebaseReady = true;
  } catch (e) { ... }

  final router = buildRouter(container);         // 5. Buat router + guard login
  runApp(...);                                   // 6. Tampilkan aplikasi

  if (firebaseReady) {
    listenForeground(router.go);                 // 7. Pasang listener foreground
    await handleTerminated(router.go);           // 8. Tangani klik saat terminated
  }
}
```
**Mengapa urutan ini penting?**
- `registerBackgroundHandler()` **harus sebelum** `runApp` agar sistem bisa mendaftarkan isolate background sebelum aplikasi berjalan.
- `handleTerminated()` **harus setelah** `runApp` agar GoRouter sudah terbentuk dan bisa menerima navigasi.

---

## 📊 Ringkasan Perbedaan Android vs iOS

| Aspek | 🟢 Android 13+ | 🍎 iOS |
|---|---|---|
| **Izin notifikasi** | Popup dialog runtime (`POST_NOTIFICATIONS`) | Popup dialog sistem Apple |
| **Android ≤ 12** | Otomatis diizinkan, tidak ada popup | — |
| **Channel notifikasi** | Wajib dideklarasikan (`AndroidNotificationChannel`) | Tidak perlu |
| **Banner foreground** | Tidak otomatis → wajib `_local.show(...)` | Dimatikan via `setForegroundNotificationPresentationOptions(alert: false)` |
| **File konfigurasi** | `google-services.json` di `android/app/` | `GoogleService-Info.plist` + APNs key |

---

## ⛔ Bagian yang TIDAK Boleh Akses BuildContext / Riverpod

| Fungsi | Alasan |
|---|---|
| `firebaseMessagingBackgroundHandler` | Berjalan di isolate terpisah, tidak ada widget tree maupun provider container |

Semua navigasi dan akses UI dilakukan **saat klik** (bukan saat pesan diterima di background), yaitu di `onMessageOpenedApp`, `getInitialMessage`, dan `onDidReceiveNotificationResponse`.


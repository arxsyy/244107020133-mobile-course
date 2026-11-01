# Evaluasi Implementasi Push Notification & Keamanan (Campus Notify)
**Minggu 6: Authentication, Security & FCM**

Dokumen ini memuat soal evaluasi, jawaban teknis, pembuktian kode, tabel pengujian 3-state, serta keputusan teknis arsitektural aplikasi **Campus Notify**.

---

## Daftar Pertanyaan (Soal)

1. **Apakah background handler berupa fungsi top-level dengan `@pragma('vm:entry-point')`? (Tolak jika berupa method kelas).**
2. **Apakah `onTokenRefresh` benar-benar mengirim token baru ke backend, bukan hanya dicetak ke log?**
3. **Apakah foreground memakai local notification manual? (Tanpa ini banner tidak muncul saat aplikasi terbuka).**
4. **Apakah klik dari ketiga state (foreground/background/terminated) masuk ke rute yang benar? Buktikan dengan tabel pengujian.**
5. **Apakah token/secret tidak di-hardcode dan tidak di-log penuh? Perbaiki bila AI melanggarnya.**
6. **Keputusan final dan alasan teknis Anda (boleh berbeda dari saran AI selama berargumen secara teknis).**

---

## Pembahasan dan Jawaban Lengkap

### 1. Background Handler: Fungsi Top-Level & `@pragma('vm:entry-point')`

* **Status**: **DITERIMA (Memenuhi Syarat)**
* **Evaluasi**: Handler **BUKAN** method kelas, bukan method statis dalam class, dan bukan anonymous closure. Handler dideklarasikan sebagai fungsi top-level murni di level file.
* **Bukti Kode** (`lib/messaging/push_service.dart`):
  ```dart
  @pragma('vm:entry-point')
  Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
    debugPrint('[FCM] background message id=${message.messageId}');
  }

  void registerBackgroundHandler() {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }
  ```
* **Alasan Teknis**:
  - **Isolate Terpisah**: Saat aplikasi berada di background atau di-kill, OS Android/iOS akan memanggil entry point Dart pada isolate baru yang terisolasi dari UI isolate utama.
  - **Anotasi `@pragma('vm:entry-point')`**: Mencegah kompilator Dart AOT (*Ahead-Of-Time*) menghapus fungsi ini saat proses *tree-shaking* / optimasi kode mati (*dead code elimination*), sehingga mesin C++/platform channel dapat menemukan simbol fungsi ini secara runtime.
  - **Penolakan Method Kelas**: Jika dijadikan method kelas instansiasi, objek kelas tersebut belum terbentuk di background isolate sehingga memicu `NoSuchMethodError` atau crash startup isolate.

---

### 2. Pengiriman Token Baru saat `onTokenRefresh` ke Backend

* **Status**: **YA, Benar-benar Dikirim ke Backend via HTTP POST**
* **Evaluasi**: `onTokenRefresh` tidak hanya mencetak token ke konsol debug, melainkan memicu pemanggilan callback asinkron yang mengirimkan payload ke endpoint backend server `/devices`.
* **Bukti Kode**:
  - Di `lib/messaging/push_service.dart`:
    ```dart
    Future<void> initFcmToken(
        {required Future<void> Function(String token) onToken}) async {
      Future<void> handle(String token) async {
        latestFcmToken.value = token;
        debugPrint('[FCM] token=${maskToken(token)}'); // log hanya masked token
        try {
          await onToken(token);
        } catch (e) {
          debugPrint('[FCM] gagal kirim token ke backend: $e');
        }
      }

      // Ambil token awal
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await handle(token);

      // Listener rotasi token wajib
      await _tokenRefreshSub?.cancel();
      _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(handle);

      await subscribeTopic();
    }
    ```
  - Di `lib/providers/push_provider.dart`:
    ```dart
    final dio = ref.read(apiClientProvider);
    await initFcmToken(onToken: (token) async {
      // Token dikirim lewat body POST HTTPS, bukan query parameter URL
      await dio.post('/devices', data: {
        'fcm_token': token,
        'platform': Platform.isIOS ? 'ios' : 'android',
      });
    });
    ```
* **Alasan Teknis**: Token FCM dapat dirotasi sewaktu-waktu oleh Google Play Services (misal: restore data, app reinstall, rotasi berkala). Jika `onTokenRefresh` hanya mencetak ke log, backend akan terus mengirim push notification ke token lama (token basi), menyebabkan push notification mahasiswa gagal terkirim selamanya tanpa ada indikasi error di sisi klien.

---

### 3. Foreground Local Notification Manual

* **Status**: **YA, Menggunakan `flutter_local_notifications` Secara Eksplisit**
* **Evaluasi**: Banner heads-up ditampilkan secara manual saat aplikasi aktif di foreground melalui plugin `flutter_local_notifications`.
* **Bukti Kode** (`lib/messaging/push_service.dart`):
  ```dart
  // iOS dinonaktifkan opsi bawaannya agar banner dikontrol seragam lewat local notification
  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: false, badge: true, sound: false,
  );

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
      payload: route,
    );
  });
  ```
* **Alasan Teknis**: Pada platform Android, push notification FCM yang diterima saat aplikasi berstatus foreground tidak akan menampilkan banner pop-up heads-up secara otomatis oleh sistem operasi. Karena itu, stream `FirebaseMessaging.onMessage` harus dicegat secara manual dan diteruskan ke `_local.show(...)` dengan Notification Channel berprioritas tinggi (`Importance.high` dan `Priority.high`).

---

### 4. Navigasi Klik dari 3 State (Foreground, Background, Terminated)

* **Status**: **YA, Seluruh State Mengarah ke Rute yang Tepat**
* **Mekanisme Parsing**: Parsing payload dilakukan secara terpusat dan deterministik oleh fungsi murni `routeFromMessage(Map<String, dynamic> data)` di `lib/messaging/route_parser.dart`.

#### Tabel Pengujian Tiga State Aplikasi

| No | State Aplikasi | Event / Trigger | Handler Kode Pemroses | Contoh Payload FCM | Rute Akhir GoRouter | Status Hasil |
|:---|:---|:---|:---|:---|:---|:---|
| **1** | **Foreground** | User mengklik banner lokal yang muncul di layar atas saat app terbuka | `_local.initialize(onDidReceiveNotificationResponse: ...)` $\rightarrow$ `_goOrQueue(route)` | `{"route": "/pengumuman/3"}` | `/pengumuman/3` | **VALID (Sukses)** |
| **2** | **Foreground** | User mengklik banner lokal (hanya membawa ID pengumuman) | `routeFromMessage(data)` memetakan key `id` ke template URL | `{"id": "7"}` | `/pengumuman/7` | **VALID (Sukses)** |
| **3** | **Background** | User mengklik banner notifikasi pada tray/notification center OS | `FirebaseMessaging.onMessageOpenedApp.listen((msg) => go(routeFromMessage(msg.data)))` | `{"route": "pengumuman/12"}` *(auto normalisasi leading slash)* | `/pengumuman/12` | **VALID (Sukses)** |
| **4** | **Background** | Notifikasi di tray diklik tanpa menyertakan spesifik route | Fallback `routeFromMessage` saat data kosong | `{}` | `/` (`Routes.home`) | **VALID (Sukses)** |
| **5** | **Terminated** | Aplikasi ditutup penuh (*killed*), user membuka app lewat klik notifikasi FCM | `FirebaseMessaging.instance.getInitialMessage()` dieksekusi di `handleTerminated(router.go)` pasca router siap | `{"id": "99"}` | `/pengumuman/99` | **VALID (Sukses)** |
| **6** | **Terminated** | Aplikasi ditutup penuh, user meluncurkan app via notifikasi lokal yang tersimpan | `_local.getNotificationAppLaunchDetails()` membaca launch payload $\rightarrow$ buffer `pendingDeepLink` | `{"route": "/pengumuman/1"}` | `/pengumuman/1` | **VALID (Sukses)** |

---

### 5. Audit Keamanan Token / Secret & Koreksi Pelanggaran AI

* **Temuan Pelanggaran**:
  - Ditemukan kode yang disisipkan sebelumnya pada `push_service.dart`:
    ```dart
    // debugPrint('[FCM] background message id=${message.messageId}');
    debugPrint('[FCM] token=$token'); // PELANGGARAN
    ```
    1. **Pelanggaran Keamanan**: Mencoba mencetak variabel token ke log secara utuh tanpa sensor (*masking*).
    2. **Pelanggaran Sintaks**: Variabel `token` tidak dideklarasikan di dalam fungsi `firebaseMessagingBackgroundHandler`, sehingga menyebabkan kegagalan kompilasi (`Undefined name 'token'`).
  - Ditemukan juga duplikasi pemanggilan `WidgetsFlutterBinding.ensureInitialized();` dan duplikasi `import 'package:firebase_core/firebase_core.dart';` pada `lib/main.dart`.
* **Tindakan Perbaikan yang Dilakukan**:
  - Menghapus baris cetak token mentah tersebut dan mengembalikan log background ke `messageId`.
  - Membersihkan duplikasi import dan inisialisasi pada `main.dart`.
  - Memastikan seluruh pencatatan token FCM di aplikasi menggunakan fungsi `maskToken(token)` yang hanya menampilkan 12 karakter awal:
    ```dart
    String maskToken(String? token) {
      if (token == null || token.isEmpty) return '-';
      return token.length <= 12 ? '$token...' : '${token.substring(0, 12)}...';
    }
    ```
  - Memverifikasi bahwa token autentikasi (Access & Refresh Token) disimpan secara aman di Android Keystore / iOS Keychain menggunakan `FlutterSecureStorage` (`lib/data/token_store.dart`), bukan di `SharedPreferences`.
  - Seluruh unit test (`flutter test`) telah dijalankan dan **lulus 100% (10 passed)**.

---

### 6. Keputusan Final dan Alasan Teknis

1. **Pencegahan Race Condition pada Startup (`pendingDeepLink`)**:
   - **Keputusan**: Alur pembacaan notifikasi terminated (`handleTerminated` dan `onDidReceiveNotificationResponse`) menggunakan penampung sementara `pendingDeepLink`.
   - **Alasan Teknis**: Ketika aplikasi baru pertama kali dibuka dari notifikasi dalam keadaan terminated, lifecycle Android/iOS mengalirkan intent payload lebih cepat daripada inisialisasi pohon widget dan `GoRouter`. Tanpa penampung antrian `pendingDeepLink`, deep link akan terbuang sia-sia (*lost event*) atau memicu error `Router not initialized`.
2. **Pemberlakuan Seragam Banner Foreground**:
   - **Keputusan**: Opsi alert bawaan iOS dimatikan via `setForegroundNotificationPresentationOptions(alert: false)` dan dialihkan sepenuhnya ke `flutter_local_notifications`.
   - **Alasan Teknis**: Pendekatan ini menyamakan perilaku UI/UX antara Android dan iOS (single pipeline), sekaligus memastikan satu titik masuk event tanggapan klik banner (`onDidReceiveNotificationResponse`).
3. **Penyimpanan Token & Interceptor Idempoten**:
   - **Keputusan**: Penyimpanan kredensial token terisolasi dalam `TokenStore` terenkripsi dan penambahan flag `extra['retried'] = true` pada interceptor Dio.
   - **Alasan Teknis**: Mencegah infinite loop request 401 saat refresh token kadaluarsa, serta memastikan data kredensial tidak dapat diakses lewat pembacaan file XML SharedPreferences biasa pada perangkat yang di-root/jailbreak.


import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService().init();
  await TtsService().init();
  runApp(const TazkeerAlIlajApp());
}

class TazkeerAlIlajApp extends StatelessWidget {
  const TazkeerAlIlajApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'تذكير العلاج',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar', 'SA'),
      supportedLocales: const [Locale('ar', 'SA')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class Medication {
  final String id;
  String name;
  String dosage;
  int intervalDays;
  int hour;
  int minute;
  String mealNote;
  DateTime startDate;
  bool isActive;
  int notificationBaseId;

  Medication({
    required this.id,
    required this.name,
    this.dosage = 'حبة واحدة',
    required this.intervalDays,
    required this.hour,
    required this.minute,
    required this.mealNote,
    required this.startDate,
    this.isActive = true,
    required this.notificationBaseId,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'dosage': dosage,
        'intervalDays': intervalDays,
        'hour': hour,
        'minute': minute,
        'mealNote': mealNote,
        'startDate': startDate.toIso8601String(),
        'isActive': isActive,
        'notificationBaseId': notificationBaseId,
      };

  factory Medication.fromMap(Map<String, dynamic> map) => Medication(
        id: map['id'],
        name: map['name'],
        dosage: map['dosage'] ?? 'حبة واحدة',
        intervalDays: map['intervalDays'],
        hour: map['hour'],
        minute: map['minute'],
        mealNote: map['mealNote'] ?? '',
        startDate: DateTime.parse(map['startDate']),
        isActive: map['isActive'] ?? true,
        notificationBaseId: map['notificationBaseId'],
      );

  String toJson() => json.encode(toMap());
  factory Medication.fromJson(String source) =>
      Medication.fromMap(json.decode(source));

  DateTime getNextDoseDate() {
    final now = DateTime.now();
    DateTime candidate = DateTime(
        startDate.year, startDate.month, startDate.day, hour, minute);
    if (intervalDays <= 1) {
      candidate = DateTime(now.year, now.month, now.day, hour, minute);
      if (candidate.isBefore(now)) {
        candidate = candidate.add(const Duration(days: 1));
      }
      return candidate;
    }
    while (candidate.isBefore(now)) {
      candidate = candidate.add(Duration(days: intervalDays));
    }
    return candidate;
  }
}

class TtsService {
  static final TtsService _instance = TtsService._internal();
  factory TtsService() => _instance;
  TtsService._internal();
  final FlutterTts _flutterTts = FlutterTts();
  bool _isInitialized = false;

  Future<void> init() async {
    if (_isInitialized) return;
    await _flutterTts.setLanguage("ar-SA");
    await _flutterTts.setSpeechRate(0.45);
    await _flutterTts.setVolume(1.0);
    _isInitialized = true;
  }

  Future<void> speak(String text) async {
    await init();
    await _flutterTts.stop();
    await _flutterTts.speak(text);
  }
}

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) {
  if (response.payload != null) TtsService().speak(response.payload!);
}

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();
  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Baghdad'));
    } catch (_) {}
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await _notifications.initialize(
      settings,
      onDidReceiveNotificationResponse: (r) {
        if (r.payload != null && r.payload!.isNotEmpty) {
          TtsService().speak(r.payload!);
        }
      },
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );
    final android = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    await android?.requestExactAlarmsPermission();
  }

  NotificationDetails _details(String id, String name) => NotificationDetails(
        android: AndroidNotificationDetails(
          id,
          name,
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          fullScreenIntent: true,
        ),
        iOS: const DarwinNotificationDetails(presentSound: true),
      );

  Future<void> scheduleMedication(Medication med) async {
    for (int i = 0; i < 30; i++) {
      await _notifications.cancel(med.notificationBaseId + i);
    }
    if (!med.isActive) return;
    final msg =
        "حان الآن موعد أخذ علاج ${med.name}، ${med.dosage}، ${med.mealNote}";
    final det = _details('meds_ch', 'تنبيهات الأدوية');

    if (med.intervalDays == 1) {
      final now = tz.TZDateTime.now(tz.local);
      var sched = tz.TZDateTime(
          tz.local, now.year, now.month, now.day, med.hour, med.minute);
      if (sched.isBefore(now)) sched = sched.add(const Duration(days: 1));
      await _notifications.zonedSchedule(
        med.notificationBaseId,
        '💊 موعد العلاج: ${med.name}',
        '${med.dosage} - ${med.mealNote}',
        sched,
        det,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: msg,
      );
    } else {
      DateTime next = med.getNextDoseDate();
      for (int i = 0; i < 24; i++) {
        final dt = next.add(Duration(days: med.intervalDays * i));
        await _notifications.zonedSchedule(
          med.notificationBaseId + i,
          '💊 موعد العلاج: ${med.name}',
          '${med.dosage} - ${med.mealNote}',
          tz.TZDateTime.from(dt, tz.local),
          det,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: msg,
        );
      }
    }
  }

  Future<void> scheduleHourlyWater(bool enabled) async {
    for (int h = 0; h < 24; h++) {
      await _notifications.cancel(9000 + h);
    }
    if (!enabled) return;
    final det = _details('water_ch', 'تنبيهات الماء');
    final now = tz.TZDateTime.now(tz.local);
    for (int hour = 8; hour <= 22; hour++) {
      var sched =
          tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, 0);
      if (sched.isBefore(now)) sched = sched.add(const Duration(days: 1));
      await _notifications.zonedSchedule(
        9000 + hour,
        '💧 اشربي الماء',
        'حان وقت شرب كوب من الماء',
        sched,
        det,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: "اشربي الماء، حان وقت شرب كوب من الماء",
      );
    }
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Medication> _meds = [];
  bool _waterEnabled = true;
  int _cups = 0;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final prefs = await SharedPreferences.getInstance();
    final initDone = prefs.getBool('init_v1') ?? false;
    if (!initDone) {
      _meds = [
        Medication(
          id: '1',
          name: 'العلاج الصباحي (اضغط للتعديل)',
          intervalDays: 1,
          hour: 8,
          minute: 0,
          mealNote: 'صباحاً بعد الفطور',
          startDate: DateTime.now(),
          notificationBaseId: 1000,
        ),
        Medication(
          id: '2',
          name: 'علاج كل 5 أيام (اضغط للتعديل)',
          intervalDays: 5,
          hour: 14,
          minute: 30,
          mealNote: 'بعد الغداء',
          startDate: DateTime.now(),
          notificationBaseId: 2000,
        ),
      ];
      await _saveMeds();
      await prefs.setBool('init_v1', true);
    } else {
      final list = prefs.getStringList('meds') ?? [];
      _meds = list.map((e) => Medication.fromJson(e)).toList();
    }
    _waterEnabled = prefs.getBool('water') ?? true;
    _cups = prefs.getInt('cups') ?? 0;
    setState(() {});
    for (final m in _meds) {
      await NotificationService().scheduleMedication(m);
    }
    await NotificationService().scheduleHourlyWater(_waterEnabled);
  }

  Future<void> _saveMeds() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('meds', _meds.map((e) => e.toJson()).toList());
  }

  Future<void> _editMed([Medication? existing]) async {
    final nameCtrl = TextEditingController(
        text: existing != null && !existing.name.contains('اضغط')
            ? existing.name
            : '');
    final doseCtrl =
        TextEditingController(text: existing?.dosage ?? 'حبة واحدة');
    final noteCtrl = TextEditingController(
        text: existing?.mealNote ?? 'صباحاً بعد الفطور');
    int interval = existing?.intervalDays ?? 1;
    TimeOfDay time =
        TimeOfDay(hour: existing?.hour ?? 8, minute: existing?.minute ?? 0);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            left: 20,
            right: 20,
            top: 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'اسم العلاج'),
              ),
              TextField(
                controller: doseCtrl,
                decoration: const InputDecoration(labelText: 'الجرعة'),
              ),
              TextField(
                controller: noteCtrl,
                decoration:
                    const InputDecoration(labelText: 'الوقت (صباحاً / بعد الغداء)'),
              ),
              const SizedBox(height: 10),
              DropdownButton<int>(
                value: interval,
                items: const [
                  DropdownMenuItem(value: 1, child: Text('كل يوم')),
                  DropdownMenuItem(value: 5, child: Text('كل 5 أيام')),
                ],
                onChanged: (v) => setModal(() => interval = v ?? 1),
              ),
              ElevatedButton(
                onPressed: () async {
                  final p = await showTimePicker(
                      context: ctx, initialTime: time);
                  if (p != null) setModal(() => time = p);
                },
                child: Text('الساعة: ${time.format(ctx)}'),
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty) return;
                  final med = Medication(
                    id: existing?.id ?? const Uuid().v4(),
                    name: nameCtrl.text.trim(),
                    dosage: doseCtrl.text.trim(),
                    intervalDays: interval,
                    hour: time.hour,
                    minute: time.minute,
                    mealNote: noteCtrl.text.trim(),
                    startDate: existing?.startDate ?? DateTime.now(),
                    notificationBaseId: existing?.notificationBaseId ??
                        (_meds.length + 3) * 1000,
                  );
                  setState(() {
                    final i = _meds.indexWhere((e) => e.id == med.id);
                    if (i >= 0) {
                      _meds[i] = med;
                    } else {
                      _meds.add(med);
                    }
                  });
                  await _saveMeds();
                  await NotificationService().scheduleMedication(med);
                  TtsService().speak("تم حفظ منبه علاج ${med.name}");
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('حفظ العلاج'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تذكير العلاج والماء',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.teal.shade700,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: Colors.lightBlue.shade50,
            child: ListTile(
              leading: const Icon(Icons.water_drop, color: Colors.blue, size: 36),
              title: const Text('تذكير الماء كل ساعة',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              subtitle: Text('أكواب اليوم: $_cups | ينطق: "اشربي الماء"'),
              trailing: Switch(
                value: _waterEnabled,
                onChanged: (v) async {
                  setState(() => _waterEnabled = v);
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('water', v);
                  await NotificationService().scheduleHourlyWater(v);
                  if (v) TtsService().speak("اشربي الماء");
                },
              ),
              onTap: () async {
                setState(() => _cups++);
                final prefs = await SharedPreferences.getInstance();
                await prefs.setInt('cups', _cups);
                TtsService().speak("اشربي الماء");
              },
            ),
          ),
          const SizedBox(height: 16),
          ..._meds.map((m) => Card(
                child: ListTile(
                  title: Text(m.name,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  subtitle: Text(
                      '${m.mealNote} | كل ${m.intervalDays == 1 ? "يوم" : "${m.intervalDays} أيام"}\nالقادم: ${DateFormat('yyyy/MM/dd hh:mm a').format(m.getNextDoseDate())}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.edit, color: Colors.teal, size: 30),
                    onPressed: () => _editMed(m),
                  ),
                  onTap: () => TtsService().speak(
                      "حان موعد أخذ علاج ${m.name}، ${m.dosage}، ${m.mealNote}"),
                ),
              )),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editMed(),
        backgroundColor: Colors.teal.shade700,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('إضافة علاج', style: TextStyle(fontSize: 19)),
      ),
    );
  }
}

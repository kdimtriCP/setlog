# ТЗ v1 — персональный дневник тренировок (замена Strong)

Статус: v1.1, 2026-09-08. Читатель — автор и агент (Claude Code), который будет выполнять фазы.

Изменения v1.1: сервер на Kratos (§5, §6), транспорт телефон ↔ сервер пересмотрен под ограничения iOS (§5.1), импорт переписан по реальному экспорту (§7), бесплатная подпись вместо Developer Program (§11), разделение тулчейнов Mac/сервер (§6).

## 1. Цель и границы

Заменить Strong в ежедневном использовании для одного пользователя, тренирующегося **без телефона**. Всё, что не входит в «рабочую базу», отложено в v2 и не должно влиять на v1 иначе, чем через устойчивость модели данных.

**В v1:**

- Логирование тренировки на Apple Watch автономно (телефона рядом нет).
- Шаблоны тренировок, справочник упражнений — редактируются на iPhone, доступны на часах.
- История: просмотр и правка на iPhone.
- Импорт всей истории из Strong CSV.
- Синхронизация: часы → телефон → сервер → телефон; снапшот телефон → часы.
- Запись тренировки в Apple Health с пульсом.

**Вырезано из v1** (модель данных должна это не блокировать): аналитика, автопрогрессия, plate/warm-up калькуляторы, виджеты, гифки/инструкции упражнений, замеры тела, шаринг, standalone-синк часов напрямую с сервером, мультипользовательность.

## 2. Архитектура

Три узла, одна модель данных, один транспортный формат — событие `Event`.

```
┌──────────────┐  WCSession   ┌──────────────┐  gRPC/TLS, tailnet  ┌──────────────┐
│  watchOS     │ ───events──▶ │  iOS         │ ────Push/Pull────▶  │  Go (Kratos) │
│  логирование │ ◀─snapshot── │  консоль +   │ ◀─────────────────  │  event store │
│  outbox      │              │  релей       │                     │  проекции    │
└──────────────┘              └──────────────┘                     └──────────────┘
```

Роли:

| Узел | Пишет | Читает | Хранит |
|---|---|---|---|
| Watch | события своих тренировок (outbox) | снапшот от телефона | GRDB: outbox, снапшот, текущая тренировка |
| iPhone | события правок справочника/шаблонов/истории | весь лог (полная реплика) | GRDB: лог, проекции, курсоры |
| Server | ничего своего (кроме импорта) | — | SQLite: лог, проекции, курсоры устройств |

**Ключевое упрощение:** часы — не полная реплика. Они только производят события и читают компактный снапшот. Им не нужно применять чужие события и держать историю.

Сеть: сервер слушает только tailnet-адрес на OptiPlex. Tailscale на watchOS нет, поэтому часы ходят через телефон. Публичной поверхности нет.

## 3. Доменная модель

Все id — UUID, генерируются на клиенте. Вес всегда в кг (`double`), единицы отображения — настройка клиента.

- **Exercise** — id, name, kind, default_rest_sec, weight_step_kg (шаг Digital Crown, не валидация: в истории есть 53 и 63 кг), notes, archived.
- **Template** — id, name, position, items[], archived. Item: exercise_id, position, target_sets, target_reps, rest_sec (0 = дефолт упражнения), superset_group (0 = нет), notes.
- **Workout** — id, name, template_id?, started_at, finished_at (unset = в процессе), notes, hk_workout_uuid.
- **WorkoutExercise** — id, workout_id, exercise_id, position, superset_group, notes.
- **Set** — id, workout_exercise_id, position, type (normal/warmup/drop/failure), weight_kg, reps, duration_sec, distance_m, rpe (0 = нет; 6.0–10.0 шаг 0.5), completed_at (unset = не выполнен).

Виды упражнений (`ExerciseKind`): WEIGHT_REPS, BODYWEIGHT_REPS, WEIGHTED_BODYWEIGHT, ASSISTED_BODYWEIGHT, DURATION, DISTANCE_DURATION. Определяют, какие поля Set значимы и какой ввод показывать на часах.

## 4. Модель событий и синхронизации

### 4.1. Событие

Лог append-only. Событие = операция над одной сущностью с её **полным снимком** (не дельта). Пять видов сущностей × два op (UPSERT/DELETE) — весь словарь.

```
Event {
  event_id      UUID   — v4 на клиенте; v5 для импорта (детерминированно)
  device_id     string — "watch:<uuid>", "phone:<uuid>", "import:strong:<sha256 файла>"
  device_seq    int64  — монотонный счётчик устройства (порядок outbox, диагностика)
  server_seq    int64  — назначает сервер при приёме; 0 до приёма
  occurred_at   time   — часы устройства
  op            UPSERT | DELETE
  kind          EXERCISE | TEMPLATE | WORKOUT | WORKOUT_EXERCISE | SET
  entity_id     UUID
  payload       oneof {Exercise, Template, Workout, WorkoutExercise, Set} — только для UPSERT
}
```

Почему снимок, а не дельта: конфликт разрешается сравнением двух событий, проекция строится без знания предыдущего состояния, для агента меньше способов ошибиться. Timestamp `completed_at` в Set сохраняет всё, что понадобится аналитике в v2.

### 4.2. Правила

- **Идемпотентность:** `event_id` — первичный ключ лога везде. Повторная доставка — no-op.
- **Конфликт по одной `entity_id`:** побеждает событие с бо́льшим `occurred_at`; при равенстве — с бо́льшим `event_id` (лексикографически). Детерминированно на всех узлах.
- **DELETE** — tombstone, физически не удаляется. UPSERT после DELETE с бо́льшим `occurred_at` воскрешает сущность.
- **Порядок применения** в проекцию: по правилу конфликта, а не по `server_seq`. `server_seq` — только курсор доставки.
- **Каскады** не генерируются автоматически: удаление Workout на клиенте порождает DELETE для всех его WorkoutExercise и Set явно. Проекции при чтении отфильтровывают сирот.
- Часовые пояса: `occurred_at` в UTC; дата тренировки в UI — по локальной зоне устройства просмотра.

### 4.3. Sync API (сервер ↔ телефон)

```
Push(device_id, events[]) → last_server_seq
    сервер: вставить неизвестные event_id, назначить server_seq, применить к проекциям.
Pull(device_id, after_server_seq, limit) → events[], next_after_server_seq, has_more
    сервер: все события с server_seq > курсора, включая события самого устройства
    (клиент дедуплицирует по event_id — так проще, чем фильтровать).
```

Телефон хранит курсор `after_server_seq` локально. Полная ресинхронизация = курсор 0.

### 4.4. Транспорт часы ↔ телефон (WatchConnectivity)

- **Часы → телефон:** `transferUserInfo` батчами (до N событий, protobuf в Data). Очередь гарантирует доставку в фоне, когда устройства снова рядом. Outbox на часах помечает батч отправленным в `didFinish userInfoTransfer`; сервер всё равно идемпотентен, поэтому повторная отправка безопасна.
- **Телефон при получении:** применяет события к своей реплике (тренировка видна сразу) и кладёт их в свой outbox на сервер **с исходными `device_id`/`event_id`** — релей не переписывает авторство.
- **Телефон → часы:** снапшот через `transferFile` (protobuf-файл), в `applicationContext` — только версия снапшота. Причина: у `applicationContext`/`transferUserInfo` практические лимиты на размер словаря, снапшот с историей их превысит.

Снапшот:

```
WatchSnapshot {
  version      int64            — server_seq на момент сборки
  exercises    Exercise[]       — неархивные
  templates    Template[]       — неархивные
  last_sets    LastSets[]       — по упражнению: дата и сеты последней тренировки, где оно было
}
```

Часы после каждого своего завершённого сета обновляют локальный `last_sets` сами, чтобы следующая тренировка до синка тоже видела прошлые числа. Пришедший снапшот перезаписывает локальные таблицы целиком.

### 4.5. Проекции на сервере (v1)

- `exercises`, `templates`, `template_items`, `workouts`, `workout_exercises`, `sets` — текущее состояние.
- `last_sets_by_exercise` — для сборки снапшота (телефон может собирать сам из своей реплики; сервер считает то же для CLI-проверок).
- `device_cursors` — последний `server_seq`, отданный устройству (диагностика).

## 5. Контракт и транспорт

`proto/wt/v1/`, сборка через buf. Go — стандартные генераторы Kratos (`protoc-gen-go-grpc`, `protoc-gen-go-http`); Swift — `swift-protobuf` + connect-swift. Один контракт на обе стороны, никаких ручных DTO.

### 5.1. Ограничение и решение

`URLSession` на iOS не умеет HTTP/2 без TLS (h2c). Значит plaintext gRPC от телефона к серверу не работает — нужен либо TLS, либо HTTP/1.1-совместимый протокол.

**Решение (основное):** Kratos gRPC-сервер с TLS. Сертификат — `tailscale cert <host>.<tailnet>.ts.net` (Let's Encrypt через Tailscale, только для tailnet-имени), обновление по cron, `grpc.TLSConfig(...)` в опциях сервера. Swift-клиент — connect-swift в режиме протокола gRPC (поддерживается, ходит через URLSession по HTTP/2 + TLS). Плюс: чистый Kratos, вся цепочка middleware работает штатно; HTTP-транспорт из `protoc-gen-go-http` остаётся для CLI/curl-отладки.

**Запасной вариант:** если TLS/h2 начнёт мешать — смонтировать connect-go handler в `kratos/transport/http.Server` через `HandlePrefix` и говорить с телефоном по Connect-протоколу поверх HTTP/1.1 без TLS. Кросс-срезные вещи в этом варианте — через `http.Filter`, а не Kratos middleware.

### 5.2. Proto-скелет

```proto
syntax = "proto3";
package wt.v1;
import "google/protobuf/timestamp.proto";

enum ExerciseKind {
  EXERCISE_KIND_UNSPECIFIED = 0;
  EXERCISE_KIND_WEIGHT_REPS = 1;
  EXERCISE_KIND_BODYWEIGHT_REPS = 2;
  EXERCISE_KIND_WEIGHTED_BODYWEIGHT = 3;
  EXERCISE_KIND_ASSISTED_BODYWEIGHT = 4;
  EXERCISE_KIND_DURATION = 5;
  EXERCISE_KIND_DISTANCE_DURATION = 6;
}

enum SetType {
  SET_TYPE_UNSPECIFIED = 0;
  SET_TYPE_NORMAL = 1;
  SET_TYPE_WARMUP = 2;
  SET_TYPE_DROP = 3;
  SET_TYPE_FAILURE = 4;
}

message Exercise {
  string id = 1;
  string name = 2;
  ExerciseKind kind = 3;
  int32 default_rest_sec = 4;
  double weight_step_kg = 5;
  string notes = 6;
  bool archived = 7;
}

message TemplateItem {
  string exercise_id = 1;
  int32 position = 2;
  int32 target_sets = 3;
  int32 target_reps = 4;
  int32 rest_sec = 5;
  int32 superset_group = 6;
  string notes = 7;
}

message Template {
  string id = 1;
  string name = 2;
  int32 position = 3;
  repeated TemplateItem items = 4;
  bool archived = 5;
}

message Workout {
  string id = 1;
  string name = 2;
  string template_id = 3;
  google.protobuf.Timestamp started_at = 4;
  google.protobuf.Timestamp finished_at = 5;
  string notes = 6;
  string hk_workout_uuid = 7;
}

message WorkoutExercise {
  string id = 1;
  string workout_id = 2;
  string exercise_id = 3;
  int32 position = 4;
  int32 superset_group = 5;
  string notes = 6;
}

message Set {
  string id = 1;
  string workout_exercise_id = 2;
  int32 position = 3;
  SetType type = 4;
  double weight_kg = 5;
  int32 reps = 6;
  int32 duration_sec = 7;
  double distance_m = 8;
  double rpe = 9;
  google.protobuf.Timestamp completed_at = 10;
}

enum EntityKind {
  ENTITY_KIND_UNSPECIFIED = 0;
  ENTITY_KIND_EXERCISE = 1;
  ENTITY_KIND_TEMPLATE = 2;
  ENTITY_KIND_WORKOUT = 3;
  ENTITY_KIND_WORKOUT_EXERCISE = 4;
  ENTITY_KIND_SET = 5;
}

enum Op {
  OP_UNSPECIFIED = 0;
  OP_UPSERT = 1;
  OP_DELETE = 2;
}

message Event {
  string event_id = 1;
  string device_id = 2;
  int64 device_seq = 3;
  int64 server_seq = 4;
  google.protobuf.Timestamp occurred_at = 5;
  Op op = 6;
  EntityKind kind = 7;
  string entity_id = 8;
  oneof payload {
    Exercise exercise = 10;
    Template template = 11;
    Workout workout = 12;
    WorkoutExercise workout_exercise = 13;
    Set set = 14;
  }
}

message PushRequest { string device_id = 1; repeated Event events = 2; }
message PushResponse { int64 last_server_seq = 1; }

message PullRequest { string device_id = 1; int64 after_server_seq = 2; int32 limit = 3; }
message PullResponse { repeated Event events = 1; int64 next_after_server_seq = 2; bool has_more = 3; }

service SyncService {
  rpc Push(PushRequest) returns (PushResponse);
  rpc Pull(PullRequest) returns (PullResponse);
}

// Не RPC — формат файла телефон → часы.
message LastSets {
  string exercise_id = 1;
  google.protobuf.Timestamp workout_date = 2;
  repeated Set sets = 3;
}
message WatchSnapshot {
  int64 version = 1;
  repeated Exercise exercises = 2;
  repeated Template templates = 3;
  repeated LastSets last_sets = 4;
}
```

## 6. Сервер (Go, Kratos)

Стартует из scaffold-скилла, **kratos-профиль**. Раскладка — по скиллу; сервисы и бинарники:

- `cmd/api` — Kratos app с gRPC-сервером (TLS, §5.1) и HTTP-сервером (только для отладки, слушает localhost). `SyncService`. Auth — Kratos middleware, проверяющий один статический bearer-токен из конфига. Стандартный набор: recovery, logging, tracing по желанию.
- `cmd/cli` — `migrate`, `import-strong <csv> [--tz Europe/Belgrade] [--templates-from-history]`, `merge-exercise <from-id> <into-id>`, `rebuild-projections`, `export-csv` (в формате Strong — дешёвый выход из системы), `verify` (сводка: тренировок, сетов, упражнений с выведенным kind, последние сеты по упражнению — для сверки со Strong).

Доменное ядро (применение событий, правило конфликта, проекции, импорт) — в `biz`/`domain`-слое без зависимости от транспорта, чтобы CLI и API использовали одно и то же.

Хранилище: SQLite (`modernc.org/sqlite`, без cgo), WAL. Таблицы: `events` (PK event_id, индекс по server_seq), проекции из §4.5. Бэкап: btrfs-снапшоты уже есть; Litestream — опционально, если появится второй диск.

Тулчейны разнесены: Go и сервер живут на OptiPlex (Claude Code, worktrees, tmux); Xcode и сборка iOS/watchOS — только на Mac. Монорепо `proto/`, `server/`, `apple/`; `buf generate` запускается с обеих машин, сгенерированный Swift коммитится, чтобы Mac не зависел от Go-тулчейна.

Тесты: доменное ядро — table-driven; импорт — golden-тест на реальном экспорте (§7.4). Lint-гейты по сложности — как в остальных проектах автора.

## 7. Импорт Strong CSV

### 7.1. Формат (по реальному экспорту от 2026-09-08)

```
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE
2026-08-24 06:24:50,"legs and arms ",48m,"Squat (Barbell)",W,20.0,10.0,0,0.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Squat (Barbell)",1,50.0,8.0,0,0.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Elliptical Machine",1,0,0.0,0,600.0,
```

Наблюдения, которые влияют на парсер:

- 10 колонок; `Notes`/`Workout Notes` в этой версии экспорта **отсутствуют** — парсер читает по заголовку, обе колонки опциональны.
- `Date` — локальное наивное время без зоны, формат `YYYY-MM-DD HH:MM:SS`. Одинаковая у всех строк тренировки — это ключ группировки вместе с `Workout Name`.
- `Workout Name` — с хвостовым пробелом (`"legs and arms "`). Trim обязателен. Имя = имя шаблона в Strong.
- `Duration` — `48m`, `1h 4m`, `1h 50m`. Парсить регуляркой `(\d+h)?\s*(\d+m)?\s*(\d+s)?`.
- `Set Order` — число для рабочих сетов или `W` для разминочных. Нумерация рабочих **начинается с 1 после разминки**, поэтому `position` берётся из порядка строк в файле, а не из этой колонки. `D`/`F` в файле не встретились — маппить `W→WARMUP`, `D→DROP`, `F→FAILURE`, любое другое нечисловое — ошибка импорта, не молчаливый NORMAL.
- Числа в смешанном виде: `0` и `0.0`, `20.0`, `12.5`. Парсить как float без исключений.
- `RPE` присутствует, но пуст. Пустое → 0.
- Один и тот же `Exercise Name` встречается в нескольких тренировках — это ключ дедупликации упражнений (после trim, регистр как есть).

### 7.2. Маппинг

- Группировка `(Date, trim(Workout Name))` → `Workout`: `name` = trim(Workout Name), `started_at` = Date в зоне `--tz`, `finished_at` = started_at + Duration.
- `Exercise Name` → `Exercise` (создать, если нет). `kind` по первой встреченной строке: Seconds>0 и Reps=0 → DURATION; Distance>0 → DISTANCE_DURATION; Weight=0 и Reps>0 → BODYWEIGHT_REPS; иначе WEIGHT_REPS. `default_rest_sec` = 90, `weight_step_kg` = 2.5 (обе — плейсхолдеры, правятся на iPhone). Выведенные kind печатаются в `verify` для ручной проверки.
- Порядок упражнений в тренировке → `WorkoutExercise.position` по первому появлению имени в группе.
- Строка → `Set`: `position` = порядковый номер строки внутри (тренировка, упражнение); `type` из Set Order; `weight_kg`, `reps`, `duration_sec` = Seconds, `distance_m` = Distance; `completed_at` = started_at (точного времени сета в CSV нет).
- `--templates-from-history`: для каждого distinct trim(Workout Name) собрать Template из **последней** тренировки с этим именем — упражнения в её порядке, `target_sets` = число рабочих сетов, `target_reps` = мода повторов. Даёт три текущих шаблона автора без ручного ввода.

Все id — UUIDv5 от `(sha256 файла, содержимое строки)`, `device_id = import:strong:<sha256>`. Повторный импорт того же файла — no-op; импорт нового экспорта поверх — добавит только новое.

### 7.3. Известные особенности данных

- В истории есть и `Back Extension`, и `Back Extension (Machine)` — в Strong это два разных упражнения из каталога. Импорт создаёт оба; если это одно и то же — `merge-exercise` (перепишет `exercise_id` в WorkoutExercise через UPSERT-события).
- Одно упражнение может кочевать между шаблонами (Pull Up появился в «legs and arms»). Для импорта неважно, для `--templates-from-history` — берётся состав последней тренировки как есть.
- Эллиптический тренажёр — DURATION с 600 с, дистанции нет.

### 7.4. Golden-фикстура

Файл `strong_workouts_2408-0709.csv` (срез 2026-08-24…2026-09-07) кладётся в `testdata/`. Ожидаемый результат импорта:

| Метрика | Значение |
|---|---|
| Строк (сетов) | 180 |
| Тренировок | 7 |
| Упражнений | 21 |
| Разминочных сетов (`W`) | 16 |
| Kind: DURATION / BODYWEIGHT_REPS / WEIGHT_REPS | 1 / 2 / 18 упражнений (Elliptical; Pull Up, Triceps Dip; остальные) |
| Шаблонов при `--templates-from-history` | 3 (legs and arms, back and biceps, chest and triceps) |
| Duration | 48m, 54m, 54m, 1h 4m, 58m, 1h 50m, 1h 14m |

Числа посчитаны вручную — тест должен их подтвердить, расхождение сначала проверяется на счёт, потом на парсер.

## 8. Клиенты

### 8.1. watchOS (основной клиент логирования)

Требования: watchOS 10+, SwiftUI, GRDB; swift-protobuf только для типов (сетевых вызовов на часах нет).

Экраны и поток:

1. Старт: список шаблонов + «пустая тренировка».
2. Тренировка: список упражнений с индикатором сделанных сетов; добавить упражнение из справочника (поиск по имени).
3. Сет: вес и повторы через Digital Crown (шаг — `weight_step_kg` упражнения), под ними — прошлый результат из `last_sets`; тип сета и RPE — скроллом вниз; кнопка «готово» = UPSERT Set с `completed_at` + старт таймера.
4. Таймер отдыха: обратный отсчёт, хаптика по окончании; коррекция длительности Crown.
5. Завершение: UPSERT Workout с `finished_at`, закрыть HKWorkoutSession, поставить события в outbox.

Фон и живучесть: `HKWorkoutSession(activityType: .traditionalStrengthTraining)` стартует вместе с тренировкой — держит приложение активным и даёт пульс. Окончание таймера дублируется локальным уведомлением на случай ухода приложения в фон. Незавершённая тренировка переживает перезапуск приложения (состояние в GRDB).

Данные: таблицы `snapshot_*` (перезаписываются целиком), `current_workout*`, `outbox` (event_id, device_seq, bytes, sent_at).

### 8.2. iOS (консоль и релей)

Требования: iOS 17+, SwiftUI, GRDB, connect-swift (gRPC-режим).

Экраны: упражнения (CRUD, архив), шаблоны (CRUD, порядок, суперсеты), история (список по датам → тренировка → правка сетов/заметок, удаление), настройки (адрес сервера, токен, device_id, статус синка, кнопка «синхронизировать», «пересобрать снапшот для часов»).

Sync-движок: outbox → `Push`; `Pull` → применение к проекциям по правилу конфликта; триггеры — запуск приложения, получение батча от часов, ручная кнопка, фоновый refresh. Релей из §4.4. Сборка `WatchSnapshot` после каждого успешного применения событий.

## 9. Нефункциональные требования

- Ни одна операция на любом узле не ждёт сети. Синк — фоновый и повторяемый.
- Все данные восстановимы из лога событий на сервере: `rebuild-projections` обязан давать то же состояние.
- Часы устройств могут расходиться; допускаем, конфликт по `occurred_at` принимаем как данность.
- Выход из системы: `export-csv` в формате Strong — с первой фазы.
- Наблюдаемость: Kratos logging middleware, счётчики принятых/отклонённых событий, размер лога.

## 10. План по вертикальным срезам

| # | Срез | Критерий готовности |
|---|---|---|
| 1 | Репо из scaffold-скилла (kratos-профиль), proto + buf, генерация Go и Swift, TLS через `tailscale cert` | `buf generate` даёт обе стороны; пустой `SyncService` отвечает на `grpcurl` с Mac по tailnet |
| 2 | Go-ядро: event store, Push/Pull, проекции, `import-strong`, `verify`, `export-csv` | Golden-тест §7.4 зелёный; полный экспорт автора импортирован; `verify` совпадает со Strong по числу тренировок и последним сетам |
| 3 | watchOS: локальный лог, экран тренировки, таймер, HKWorkoutSession — **без синка** | Полная тренировка на часах без телефона, переживает перезапуск, попадает в Health |
| 4 | Сквозной срез часы → телефон → сервер | Сет, сделанный на часах, виден в истории на телефоне и в `verify` на сервере |
| 5 | Обратный поток: iOS CRUD справочника/шаблонов, снапшот на часы, `last_sets` | На часах видны шаблоны и прошлые результаты из импортированной истории. **Точка удаления Strong** |
| 6 | Правка истории на iOS, фоновый синк, полировка UI часов на реальном устройстве | Две недели ежедневного использования без ручного вмешательства |
| 7 | v2: аналитика, прогрессия, остальное отложенное | — |

Фаза 3 сознательно раньше синка: UX ввода на часах — главный риск продукта, его надо проверить на реальном устройстве до того, как вкладываться в остальное.

## 11. Риски и открытые вопросы

- **Swift — не основная компетенция автора.** Вся логика, которую можно проверить тестом, живёт в Go; в Swift — UI, хранение, транспорт. Сложность Swift-кода держать минимальной, ревьюить с агентом-ревьюером.
- **Бесплатная подпись (Personal Team):** сборка живёт 7 дней, переподписывать из Xcode на Mac еженедельно. Следствия: переустановка поверх сохраняет данные приложения (бандл тот же, контейнер не трогается); если профиль истёк до синка — outbox на часах просто ждёт переподписи, ничего не теряется, потому что синк идёт после каждой тренировки дома. Bundle ID iOS и watch-приложений фиксируются раз и навсегда — у бесплатного аккаунта лимит на число App ID за неделю. HealthKit по документации Apple доступен и Personal Team — проверить при первой сборке фазы 3, это самый ранний момент, где может понадобиться платный аккаунт.
- **WatchConnectivity:** лимиты размера, активация сессии, поведение при долгом отсутствии телефона. Снапшот — только через `transferFile`.
- **TLS внутри tailnet:** `tailscale cert` требует включённого HTTPS в admin-панели tailnet и MagicDNS; если станет обузой — запасной вариант из §5.1.
- **UX на часах** нельзя оценить в симуляторе — Digital Crown и хаптика проверяются только на устройстве.
- Открыто: `Back Extension` и `Back Extension (Machine)` — одно упражнение или два; шаг веса по умолчанию 2.5 кг; нужен ли `FAILURE` как отдельный тип или достаточно RPE 10.

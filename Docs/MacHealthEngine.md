# Mac Health Engine

Mac Health Engine — локальный детерминированный аналитический слой MacPulse. Он получает уже собранный `Snapshot` и текущий список процессов из существующего `SamplingEngine` и не создаёт отдельный hardware sampler, сеть, telemetry или AI/API.

## Архитектура

Поток данных:

```text
existing sensors → Snapshot + ProcessRecord[]
                 → MacHealthEngine
                 → category analyzers
                 → correlations / root causes / recommendations
                 → score + MacHealthSnapshot
                 → Overview, Health Detail, Menu Bar, alerts, history
```

Основные типы находятся в `Sources/Core/MacHealthEngine.swift`: `MacHealthSnapshot`, `HealthCategorySnapshot`, `HealthIssue`, `HealthEvidence`, `HealthRootCause`, `HealthRecommendation`, `HealthBaselineState` и `HealthTrend`. SwiftUI не содержит порогов и не принимает решений о severity.

## Категории и сигналы

- **Compute**: rolling CPU/GPU/ANE, duration, peak, process contribution и Energy Score.
- **Memory**: system Memory Pressure, swap, рост swap, compressed memory и крупнейшие memory consumers. RAM Used — только evidence и не является главным сигналом.
- **Thermals**: CPU/GPU/SoC/battery temperatures и системный `ProcessInfo.ThermalState`. Системное состояние macOS имеет приоритет над догадкой только по температуре.
- **Battery / Energy**: battery capacity health отдельно от текущего состояния, signed Battery Power, temperature, discharge baseline и energy processes.
- **Storage**: free bytes, free percent, disk activity и sustained I/O.

Каждая доступная категория имеет score 0–100, severity, status, evidence, trend и issues. При отсутствии датчика показывается `Unavailable`, а значение не заменяется нулём.

## Score и severity

Score не является средним значением категорий. Issues сортируются по severity, после чего penalties применяются с весами `1.0, 0.65, 0.4, 0.25, 0.15`; связанные вторичные сигналы поэтому уменьшают score, но не считаются полностью повторно. Начиная с шестой проблемы вес равен 0.1. Исходная оценка доступной категории без проблем равна 100, после нагрузки она восстанавливается постепенно.

Диапазоны overall: 90–100 `Excellent`, 75–89 `Normal`, 55–74 `Elevated Load`, 30–54 `High Load`, 0–29 `Critical`. Score и category scores сглаживаются, причём ухудшение применяется быстрее восстановления. Критические overrides ограничивают overall: critical memory ≤32, critical thermals ≤25, critical storage ≤45, critical compute ≤40, critical battery ≤38.

Общий балл требует CPU, системного давления памяти, системного теплового состояния и свободного места. Отсутствие батареи на настольном Mac допустимо. Если после выявленной проблемы исчез её источник, соответствующая категория без других подтверждённых проблем и общий балл недоступны до возвращения сигнала. В интерфейсе и меню выводится «—», а график прерывается. Остальные показания, подтверждённые проблемы и рекомендации сохраняются. Процент занятой RAM сам по себе не подтверждает нормальное давление памяти.

Mac Health Score описывает **текущее рабочее состояние системы**, а не физический износ или оставшийся срок службы Mac. Battery Health остаётся отдельной hardware-related метрикой.

## Duration, hysteresis и recovery

Потенциальные conditions хранятся по identity. CPU требует rolling average и 20 секунд; высокий CPU получает high severity после 60 секунд, critical — после 180 секунд. GPU требует 45 секунд, ANE и высокий discharge — 60 секунд, thermals — 45 секунд (serious/critical system state может сработать быстрее), disk I/O — 30 секунд, memory pressure — 15 секунд. Low storage — safety condition без warm-up delay.

Короткие spikes не создают issue. Recovery требует отдельного recovery threshold и 30 секунд подтверждённого нормального состояния. Пока issue восстанавливается, его duration и последний наблюдаемый root cause остаются стабильными; после debounce condition удаляется. Промежуточное значение между порогами прерывает отсчёт восстановления. Исчезновение сигнала или снижение severity не подтверждает восстановление. Уведомление о нём возможно только после отправки предупреждения Health уровня high или critical в этой сессии.

Пользовательские пороги температуры CPU, заряда без внешнего питания и свободного места требуют 30 секунд наблюдений. Изменение порога сбрасывает его таймер. Предупреждения температуры и места используют общий часовой интервал со своими аналогами Health (thermals.system и storage.low). Первым может сработать любой из двух источников. Отдельное предупреждение о давлении памяти формирует только Health. Автономные правила Health остаются активными при включённых уведомлениях.

Сон, обратный ход часов, разрыв больше 20 секунд (двойной максимальный интервал опроса) или расхождение времени и uptime на секунду и более начинают новую сессию. Сбрасываются краткосрочная история и условия, сохраняются обученная статистика и даты отправки. После сна процессы возвращаются к выбранному режиму. В фоне они опрашиваются раз в 5 секунд. Показания ёмкости тома обновляются отдельно от списка томов при первом опросе через 10 секунд или позднее.

## Adaptive baseline и warm-up

Baseline хранится компактно в `UserDefaults` (`macHealthBaseline.v1`) как mean, variance, sample count и даты. После ранних samples используется медленная EMA `α=0.02`; небезопасные samples и категории с активными issues не обучают baseline. Baseline готов только после минимум 30 samples и 120 секунд между первым и последним принятым значением для четырёх метрик. До этого UI явно показывает `Learning / Изучение системы`, но абсолютные safety rules продолжают работать.

## Root cause, confidence и correlations

Process records группируются по отображаемому имени, поэтому несколько одноимённых helper workers не теряются. Выбирается крупнейший вклад для CPU, memory, energy или disk; process cause сохраняется на протяжении recovery. Формулировка зависит от confidence: `Primary cause`, `Largest memory consumer` или `Likely contributor`. Малый или недостаточный вклад не объявляется причиной.

Корреляции включают sustained compute + thermal state/temperature и compute + battery drain. В issue evidence остаются среднее, duration, peak, baseline deviation, process share и системный источник.

## Recommendations

Рекомендации только наблюдательные и обратимые: снизить вычислительную нагрузку, закрыть ненужные memory consumers, дать Mac остыть, освободить место, уменьшить disk activity или обратить внимание на energy process. Engine не завершает процессы, не меняет priority, не очищает RAM, не удаляет файлы и не меняет системные настройки.

## UI и localization

Overview содержит компактную кликабельную карточку Mac Health. Health Detail показывает hero score, issues, root cause/confidence, evidence, recommendations, независимые категории, explainability deductions и bounded Swift Charts history. Menu Bar имеет отдельный компактный блок и selectable metric `Health`; он не включается принудительно. Все новые строки добавлены в String Catalog для English и Russian, включая длинные русские рекомендации и disclaimer.

## Ограничения

- ANE utilization percentage и wall-power из розетки не объявляются доступными, если датчик этого не сообщает; показывается реальный ANE Power и источник.
- Root cause — вероятный вклад наблюдаемого процесса, а не доказательство единственной причины.
- Baseline и history текущей сессии ограничены; history — максимум 900 точек / 30 минут.
- WidgetKit signing и App Store не входят в эту задачу.


## Проверка

На Linux команда `python3 Scripts/test-portable.py` проверяет синтаксис Swift в Sources и Tests и запускает переносимые XCTest. Скрипт собирает временный файл без привязок SwiftUI, Combine и MainActor, задаёт числовые случаи ThermalState и исключает платформенные тесты. Он не проверяет изоляцию акторов, нативные API и доставку уведомлений.

На Apple Silicon нужны `./Scripts/build.sh test` и `MACPULSE_CONFIGURATION=Release ./Scripts/build.sh build`. Проверить переключения частоты и сон с Thread Sanitizer, показания после пробуждения, нагрузку в Instruments, пропадание каналов IOReport, IOKit и SMC, реальные уведомления и графики. Для ad-hoc обмен данными с виджетом недоступен. С Apple Development и общей App Group проверить запись и чтение, переход в устаревшее состояние через 900 секунд от замера и обновление после записи. Сроки фактической перерисовки определяет WidgetKit. Developer ID и нотариализация требуют отдельной проверки релиза.

Go — целиком на сервере, Xcode нужен только для Swift и только на Маке. Мост между машинами — git, а не общая папка: Xcode поверх SSHFS/сетевого диска мучителен, а на Linux Xcode нет в принципе.

Раскладка: один репозиторий

wt/
  CLAUDE.md
  buf.yaml, buf.gen.yaml
  proto/wt/v1/*.proto
  server/              # go.mod здесь, Kratos по скиллу, api/ — сгенерированный Go
  apple/
    WT.xcodeproj
    WTCore/            # локальный Swift Package: сгенерированный proto + модели + GRDB-схема
    WTiOS/             # исходники iOS-таргета
    WTWatch/           # исходники watchOS-таргета

go.mod внутри server/, чтобы apple/ не жил в Go-модуле. WTCore — стандартный способ шарить код между iOS и watchOS таргетами; оба его подключают как локальный пакет.

Генерация proto — на сервере, для обеих сторон

У buf есть remote plugins: buf.build/apple/swift и buf.build/connectrpc/swift. Одна команда buf generate на Linux выдаёт и Go в server/api/, и Swift в apple/WTCore/Sources/Generated/. Сгенерированный Swift коммитится — Маку не нужны ни buf, ни Go.

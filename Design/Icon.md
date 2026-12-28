# MacPulse

![MacPulse](MacPulse-Icon.png)

Редактируемый оригинал в `MacPulse.svg`. Разрыв дуги и точка отмечают деление шкалы, белый импульс остаётся видимым на тёмной плитке. В строке меню, боковой панели и заголовке быстрой панели знак рисуется без плитки как шаблон `PulseMark` 18 × 18 pt.

После правки SVG экспортируйте его в RGBA PNG 1024 × 1024 с прозрачным полем под именем `Design/MacPulse-Icon.png`. На macOS выполните из корня проекта

```sh
swift Scripts/make-icon.swift .research/MacPulse.iconset
iconutil -c icns .research/MacPulse.iconset -o Sources/MacPulse/MacPulse.icns
```

В Info.plist указан CFBundleIconFile = MacPulse.icns. Файл включён в Copy Bundle Resources напрямую. Каталог AppIcon.appiconset с Contents.json в этом проекте не используется. Набор содержит размеры 16, 32, 128, 256 и 512 pt при 1× и 2×.

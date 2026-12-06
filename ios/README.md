# MikuBox for iOS

SwiftUI-порт MikuBox (форк NekoBox/sing-box). Ядро — тот же sing-box (`../sing-box`, собирается в `Libbox.xcframework`), VPN — `NEPacketTunnelProvider`.

## Что портировано

| Android | iOS |
|---|---|
| `GroupUpdater` / `RawUpdater` | `Shared/SubscriptionUpdater.swift`, `SubscriptionParser.swift` |
| `V2RayFmt`, `ShadowsocksFmt`, `HysteriaFmt`, `TuicFmt`, `AnyTLSFmt`, `WireGuardFmt`, `SOCKSFmt`, `HttpFmt`, `TrojanFmt` | `Shared/LinkParser.swift`, `OutboundBuilders.swift` |
| `ConfigBuilder.kt` | `Shared/ConfigBuilder.swift` |
| `DataStore` | `Shared/AppSettings.swift` (App Group) |
| Room DB | `Shared/Store.swift` (JSON в App Group) |
| `VpnService` + `NativeInterface` | `PacketTunnel/` |
| `GroupScreen`, `ProfilesScreen`, `RouteScreen`, `SettingsScreen`, `ToolsScreen` … | `MikuBox/*View.swift` |
| `strings.xml` (ru, zh-CN, zh-TW, ja, id, tr) | `scripts/gen_localizations.py` → `*.lproj` |

### Подписки (как в Hub / Inkai)
* Ссылка http(s) + свой User-Agent, дедупликация, «обновлять только при подключении».
* Заголовок `Subscription-Userinfo` (`upload/download/total/expire`) → трафик, прогресс-бар, «N d left», статус Active/Low/Attention.
* `Profile-Update-Interval`, `profile-title`, `content-disposition` → интервал и имя группы.
* Автообновление по интервалу: при запуске/возврате в приложение и через `BGAppRefreshTask` (iOS сам решает, когда его запускать).
* Форматы: base64/plain-списки ссылок, Clash/Meta YAML, sing-box JSON, WireGuard `.conf`, Hysteria/SS JSON.
* Импорт: `clash://install-config?url=`, `sing-box://import-remote-profile?url=`, `mikubox://`, QR, файл, буфер обмена.

## Сборка (нужен macOS)

```bash
brew install xcodegen go
ios/scripts/build_libbox.sh          # собирает ios/Frameworks/Libbox.xcframework из ../sing-box
cd ios && xcodegen generate && open MikuBox.xcodeproj
```
В `project.yml` укажите `DEVELOPMENT_TEAM`. Network Extension (packet-tunnel-provider) и App Group `group.top.uwu.mikubox`
требуют платного Apple Developer аккаунта и включения этих capability для обоих bundle id
(`top.uwu.mikubox`, `top.uwu.mikubox.PacketTunnel`). Если меняете id — поправьте `AppGroup` в `Shared/Models.swift`.

CI: `.github/workflows/ios.yml` собирает неподписанный `.ipa` на macOS-раннере.

## Известные ограничения
* Код написан без доступа к Xcode/Swift-компилятору — **ни разу не компилировался**. `PacketTunnel/*` зависит от Swift-API, который gomobile генерирует из `experimental/libbox` вашего форка sing-box (написано по форме 1.12/1.13) — вероятно, потребуется подогнать сигнатуры.
* Нет: плагины (Naive, Trojan-Go, Mieru, Hysteria-plugin — на iOS внешние процессы запрещены), split-tunnel по приложениям (в iOS нет per-app VPN для обычных приложений), hotspot proxy, виджеты/ярлыки, баннеры/снег/анимации Miku и экраны с формами под каждый протокол (узел правится как JSON).
* Пинг: на iOS замер «TCPing» для TCP-протоколов; для QUIC/UDP (Hysteria, TUIC, WireGuard) доступен только URL-тест через подключённое ядро.

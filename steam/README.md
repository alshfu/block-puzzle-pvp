# Заливка сборок в Steam (SteamPipe)

Здесь всё, что нужно для выкладки сборки BlockDuel в Steam. Пока AppID нет,
файлы — шаблоны: значения подставляются из переменных, в репозитории нет ни
ключей, ни библиотек Steamworks SDK.

## Что нужно один раз (делает владелец)

1. Зарегистрироваться в Steamworks, получить **AppID** игры и **DepotID**
   Windows-депо (обычно AppID + 1).
2. Скачать Steamworks SDK и взять из него
   `redistributable_bin/win64/steam_api64.dll`. Библиотеку нельзя класть в
   публичный репозиторий — в CI она передаётся секретом.
3. Завести отдельный аккаунт Steam для сборок (с правом «Edit App Metadata» и
   «Publish App Changes To Steam») и получить для него `config.vdf`
   (вход через `steamcmd` с Steam Guard).
4. В настройках репозитория GitHub задать:

   | Где | Имя | Значение |
   |---|---|---|
   | Variables | `STEAM_APP_ID` | AppID игры |
   | Variables | `STEAM_SUPPORTER_DLC` | AppID набора поддержки (когда появится) |
   | Secrets | `STEAM_USERNAME` | логин сборочного аккаунта |
   | Secrets | `STEAM_CONFIG_VDF` | содержимое `config.vdf` в base64 |
   | Secrets | `STEAM_API_DLL_B64` | `steam_api64.dll` в base64 |

## Выкладка из CI

Workflow **Steam release** (`.github/workflows/steam-release.yml`) запускается
вручную: собирает Windows-версию с флагом `STEAM=true`, кладёт рядом
`steam_api64.dll` и заливает в ветку Steam, указанную при запуске
(по умолчанию `beta`). В ветку `default` сборку переводят вручную в
Steamworks после проверки.

## Выкладка с Windows-машины

```powershell
npm run build:windows:steam          # нужны переменные STEAM_APP_ID
copy path\to\steam_api64.dll build\windows\x64\runner\Release\
steamcmd +login <логин> +run_app_build ..\steam\app_build.vdf +quit
```

Перед запуском замени в `app_build.vdf` и `depot_build_windows.vdf`
`__APP_ID__` и `__DEPOT_ID__` на свои значения.

## Локальная проверка без публикации

Положи рядом с `block_duel.exe` файл `steam_appid.txt` с AppID и запусти игру
при работающем клиенте Steam. В релизную сборку этот файл не кладётся.

## Что сборка делает в Steam

- Личность игрока — SteamID; сервер матчей проверяет билет сессии
  (`AUTH_MODE` на сервере, см. `DEPLOY.md`).
- Ачивки дублируются в достижения Steam: API-имя достижения = id ачивки в
  игре (`lib/achievements/definitions.dart`). Достижения с такими именами
  нужно завести в Steamworks; список — `steam/achievements.csv`
  (генерируется `dart run tools/steam_achievements.dart`).
- Набор поддержки (DLC) проверяется через `STEAM_SUPPORTER_DLC`.
- Steam-функции работают только в Windows-сборке; на Steam Deck она идёт
  через Proton. Нативная Linux-сборка запускается без Steam-функций.

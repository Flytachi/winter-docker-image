# Как с этим работать

```
versions.json   ← ЧТО собирать. Единственное, что ты обычно правишь
status.sh       ← что сейчас на Docker Hub и что сдвинется при публикации
build.sh        ← собрать у себя
test.sh         ← проверить у себя
Dockerfile      ← КАК собирать. Трогаешь, только если меняешь сам образ
versions.sh     ← читает versions.json за всех (build.sh, test.sh, status.sh, CI)
shell/winter.sh ← автодополнение ./call в bash — копия completion_bash из winter-kernel
```

Всё запускается из папки репозитория:

```bash
cd ~/Documents/Workspace/winter-docker-image
```

## Шпаргалка: какая команда что делает

| Команда | Что делает | Меняет что-то? |
| --- | --- | --- |
| `./status.sh` | показывает `versions.json` рядом с Docker Hub: какие теги есть, на какую версию смотрят, что сделает следующая публикация | нет, только читает |
| `./build.sh --check` | проверяет `versions.json` и пишет, что в нём не так | нет |
| `./build.sh --tags 8.5 6.3.2` | какие теги получит эта сборка | нет |
| `./build.sh 8.5 6.3.2` | собирает один образ **у тебя** (в `versions.json` она может и не быть) | только локальный Docker |
| `./build.sh` | собирает у тебя все сборки из `versions.json` | только локальный Docker |
| `./test.sh 8.5 6.3.2` | проверяет собранный образ: расширения, версии, пользователь, opcache | нет |
| `./test.sh 8.5 6.3.2 --app ../winter-demo` | то же + запускает в образе настоящий проект и стучится в него по HTTP | нет (проект копируется во временную папку) |
| `git push` в `main` | **публикация**: CI собирает, проверяет и выкладывает на Docker Hub, потом чистит старые датированные теги | да — Docker Hub |
| GitHub → Actions → publish → Run workflow | та же публикация, без коммита (например, пересобрать сейчас) | да — Docker Hub |

Публикует **только GitHub**. Всё, что запускаешь у себя, на Docker Hub ничего не меняет.

## Выпустить новую версию — коротко

1. **Есть ли базовый образ.** На https://hub.docker.com/r/phpswoole/swoole/tags должен быть тег
   `<swoole>-php<php>-alpine`, например `6.3.2-php8.5-alpine`.
2. **Собрать и проверить у себя:**
   ```bash
   ./build.sh 8.5 6.3.2
   ./test.sh 8.5 6.3.2 --app ../winter-demo
   ```
   В конце должно быть `OK`.
3. **Записать в `versions.json`** — как именно, смотри рецепты ниже.
4. **Посмотреть, что изменится:**
   ```bash
   ./build.sh --check
   ./status.sh
   ```
   В колонке `next publish` — ровно то, что ты задумал (`new`, `moves to …`).
5. **Опубликовать:** commit и `git push` в `main`. Хочешь сначала прогнать CI без публикации —
   открой PR в `main`: он соберёт и проверит всё, но ничего не выложит.
6. **Дождаться CI:** GitHub → Actions → publish — все задачи зелёные (`image` на каждую сборку,
   потом `prune`).
7. **Проверить результат:** `./status.sh` — теперь везде `rebuilt, same version`: на Docker Hub
   то же, что в файле.
8. **Проекты:** у кого `FROM flytachi/winter:8.5` — получат новую версию при следующей сборке.
   В продакшене стоит датированный тег (`8.5-swoole6.3-20261222`) — его меняют руками, когда
   готовы.

---

## versions.json — что собирать

Одна группа на версию PHP:

```json
{
  "latest": "8.5",
  "keep": 8,
  "php": {
    "8.5": { "main": "6.3.2", "also": ["6.3.1", "6.2.6"] },
    "8.4": { "main": "6.2.3" }
  }
}
```

| Поле | Что значит |
| --- | --- |
| `php` | версии PHP, у каждой своя группа |
| `main` | **основная** сборка этой PHP: точная версия Swoole (`6.3.2`, не `6.3`). Она же под тегом `8.5` |
| `also` | ещё сборки этой PHP — каждая под своим точным тегом (`8.5-swoole6.3.1`). Можно не писать |
| `rc` | тестовая сборка: `"rc": "6.4.0-rc1"` или `"rc": "6.4.0"`. Только под `-rc` тегами. Можно не писать |
| `latest` | у какой PHP основная сборка идёт ещё и под тегом `latest` (`docker pull flytachi/winter`) |
| `keep` | сколько датированных тегов хранить на каждую линию (`8.5-swoole6.3-…`). Старые CI удаляет сам |

Ошибиться структурой трудно: у PHP один `main`, у файла один `latest`. Остальное проверяет
`./build.sh --check` (его же запускает CI до сборки) — и пишет, что не так:

```
versions.json: PHP 8.5: 6.3.2 is main and also in also — list it once
versions.json: PHP 8.5: main 6.4.0-rc1 is not a release — a pre-release goes to "rc"
versions.json: unknown field "lates" — the fields are latest, keep, php
```

Какие теги получит каждая сборка из файла выше:

| Сборка | Теги |
| --- | --- |
| 8.5 `main` 6.3.2 | `8.5-swoole6.3.2`, `8.5-swoole6.3`, `8.5-swoole6.3-20261222`, `8.5`, `latest` |
| 8.5 `also` 6.3.1 | `8.5-swoole6.3.1` |
| 8.5 `also` 6.2.6 | `8.5-swoole6.2.6`, `8.5-swoole6.2`, `8.5-swoole6.2-20261222` |
| 8.4 `main` 6.2.3 | `8.4-swoole6.2.3`, `8.4-swoole6.2`, `8.4-swoole6.2-20261222`, `8.4` |

- `8.5-swoole6.3.2` — точная версия: есть у **каждой** сборки.
- `8.5-swoole6.3` — самая новая 6.3.x из файла для PHP 8.5 (`main` она или `also` — неважно).
  Его датированная копия (`…-20261222`) не меняется никогда — на неё закрепляются в
  продакшене. Новая появляется при каждой публикации; хранятся `keep` последних.
- `8.5` / `latest` — только у `main`.

Теги одной сборки: `./build.sh --tags 8.5 6.3.2`.

---

## status.sh — что сейчас и что изменится

```bash
./status.sh
```

Ничего не меняет: читает `versions.json` и Docker Hub и показывает рядом.

```
versions.json
  PHP 8.5   main 6.3.2   also 6.3.1 6.3.0 6.2.6 6.2.3   ← latest
  PHP 8.4   main 6.2.3
  keep the 8 newest dated tags of each line

tag                       versions.json   Docker Hub          next publish
8.5-swoole6.3.2           8.5/6.3.2       —                   new
8.5-swoole6.3             8.5/6.3.2       8.5/6.3.1  21.12    moves to 8.5/6.3.2
8.5                       8.5/6.3.2       8.5/6.3.1  21.12    moves to 8.5/6.3.2
latest                    8.5/6.3.2       8.5/6.3.1  21.12    moves to 8.5/6.3.2
8.5-swoole6.3.1           8.5/6.3.1       8.5/6.3.1  21.12    rebuilt, same version
…

Not in versions.json — stay on Docker Hub until removed there by hand:
  8.5-rc                  8.5/6.3.0-rc2  30.11

Dated tags — never move; the newest build of each line gets a new one at every publish:
  8.5-swoole6.2           12 — 20261221 … 20261029, +1 at the next publish;  the next publish removes 5: …
  8.5-swoole6.3           5 — 20261221 … 20261203, +1 at the next publish
```

- **next publish** — что сделает следующий `push`: `new` — тега ещё нет; `moves to …` —
  тег переедет на другую версию; `rebuilt, same version` — пересоберётся с той же версией
  (с обновлениями базового образа).
- **Not in versions.json** — тег есть на Docker Hub, а в файле его больше нет (убрал версию,
  закончил rc). Сам он не исчезнет: удаляй на Docker Hub руками, если он не нужен.
- **Dated tags** — сколько датированных копий у каждой линии и какие CI удалит.

---

## Рецепты: как поменять versions.json

Во всех рецептах исходный файл такой:

```json
{
  "latest": "8.5",
  "keep": 8,
  "php": {
    "8.5": { "main": "6.3.1", "also": ["6.3.0", "6.2.6", "6.2.3"] },
    "8.4": { "main": "6.2.3" }
  }
}
```

### Вышла новая патч-версия Swoole (6.3.1 → 6.3.2)

Новая — в `main`, прежняя `main` — в `also` (или удали её, если не нужна):

```json
"8.5": { "main": "6.3.2", "also": ["6.3.1", "6.3.0", "6.2.6", "6.2.3"] }
```

`./status.sh`:

```
8.5-swoole6.3.2           8.5/6.3.2       —                   new
8.5-swoole6.3             8.5/6.3.2       8.5/6.3.1  21.12    moves to 8.5/6.3.2
8.5                       8.5/6.3.2       8.5/6.3.1  21.12    moves to 8.5/6.3.2
latest                    8.5/6.3.2       8.5/6.3.1  21.12    moves to 8.5/6.3.2
```

Появится `8.5-swoole6.3.2`; `8.5`, `latest` и `8.5-swoole6.3` переедут на неё.
`8.5-swoole6.3.1` останется, если 6.3.1 в `also`.

### Вышла новая линия Swoole (6.3 → 6.4)

Так же: новая — в `main`, прежняя — в `also`:

```json
"8.5": { "main": "6.4.0", "also": ["6.3.1", "6.3.0", "6.2.6", "6.2.3"] }
```

```
8.5-swoole6.4.0           8.5/6.4.0       —                   new
8.5-swoole6.4             8.5/6.4.0       —                   new
8.5                       8.5/6.4.0       8.5/6.3.1  21.12    moves to 8.5/6.4.0
latest                    8.5/6.4.0       8.5/6.3.1  21.12    moves to 8.5/6.4.0
```

Появятся `8.5-swoole6.4.0` и `8.5-swoole6.4`. `8.5-swoole6.3` остаётся на 6.3.1 — пока хоть
одна 6.3.x есть в файле. Уберёшь все 6.3.x — тег `8.5-swoole6.3` замрёт на Docker Hub, и
`./status.sh` покажет его в «Not in versions.json».

Не уверен в новой линии — выпусти её сначала как rc (ниже).

### Новая версия PHP (8.6)

Новая группа. Стала самой новой — перенеси на неё `latest`:

```json
{
  "latest": "8.6",
  "keep": 8,
  "php": {
    "8.6": { "main": "6.3.1" },
    "8.5": { "main": "6.3.1", "also": ["6.3.0", "6.2.6", "6.2.3"] },
    "8.4": { "main": "6.2.3" }
  }
}
```

```
8.6-swoole6.3.1           8.6/6.3.1       —                   new
8.6-swoole6.3             8.6/6.3.1       —                   new
8.6                       8.6/6.3.1       —                   new
latest                    8.6/6.3.1       8.5/6.3.1  21.12    moves to 8.6/6.3.1
```

`8.5` и всё остальное у PHP 8.5 не меняется. Собирать у себя: `./build.sh 8.6 6.3.1`.

### Убрать старую версию — что останется на Docker Hub

`versions.json` — это не список того, что лежит на Docker Hub, а список того, что CI
**собирает и обновляет**. Убрать версию из файла — значит перестать её пересобирать, а не
удалить её.

Удалить её из `also` — или всю группу PHP:

```json
"8.5": { "main": "6.3.2", "also": ["6.3.1", "6.2.6"] }
```

Здесь из `also` ушли 6.3.0 и 6.2.3. Что с ними будет:

| Что | После удаления из файла |
| --- | --- |
| теги `8.5-swoole6.3.0`, `8.5-swoole6.2.3` | **остаются на Docker Hub** и скачиваются как раньше: у кого `FROM flytachi/winter:8.5-swoole6.3.0`, у того всё собирается |
| обновления | эти образы больше не пересобираются по понедельникам — застывают такими, какими были на последней публикации |
| `./status.sh` | показывает их в «Not in versions.json» — это не ошибка, просто напоминание |
| удалить совсем | только руками: Docker Hub → flytachi/winter → Tags |

Если убрать **всю линию** (все 6.2.x у PHP 8.5), так же застынет и `8.5-swoole6.2`, а его
датированные копии останутся — CI продолжит держать из них `keep` последних.

Поэтому из `versions.json` можно спокойно убирать то, что уже не нужно обновлять — например,
прошлые патч-версии, когда вышла новая (6.3.0, 6.3.1 после 6.3.2). Кто на них закрепился,
ничего не заметит.

Убрать `main` нельзя, не назначив новый: у каждой PHP должен быть `main`.

### Попробовать сначала как rc

Сборка выходит на Docker Hub, но только под `-rc` тегами — `8.5`, `latest` и остальные не
трогаются:

1. Добавить `rc` в группу:
   ```json
   "8.5": { "main": "6.3.1", "also": ["6.3.0", "6.2.6", "6.2.3"], "rc": "6.4.0" }
   ```
2. `git push` — опубликуется `8.5-swoole6.4.0-rc` и `8.5-rc`.
3. Пробуешь в проекте: `FROM flytachi/winter:8.5-rc`.
4. Всё хорошо — убрать `rc` и записать `6.4.0` в `main` (рецепт «новая линия» выше).

RC самого Swoole — так же, версию пиши как в теге `phpswoole/swoole`
(`6.4.0-rc1-php8.5-alpine`): `"rc": "6.4.0-rc1"` → `8.5-swoole6.4.0-rc1` и `8.5-rc`.

`-rc` теги сами не исчезают: после выпуска `./status.sh` покажет их в «Not in
versions.json» — удаляешь на Docker Hub руками.

---

## build.sh — собрать у себя

```bash
./build.sh               # все сборки из versions.json
./build.sh 8.5 6.4.0     # одну сборку — есть она в versions.json или нет
```

Ничего не публикует. Для каждой сборки выведет:

```
== building flytachi/winter:8.5-swoole6.2.3  (from phpswoole/swoole:6.2.3-php8.5-alpine)

  PHP     8.5.12
  Swoole  6.2.3
  disk    204 MB    once pulled or built
  pull    54.2 MB    downloaded by docker pull (compressed)
  ours    3.8 MB    on top of phpswoole/swoole:6.2.3-php8.5-alpine (200 MB)
  built   6s
  tags    flytachi/winter:8.5-swoole6.2.3
          flytachi/winter:8.5-swoole6.2
          flytachi/winter:8.5
          flytachi/winter:latest
          + flytachi/winter:8.5-swoole6.2-20261029 when published
```

- `disk` — сколько займёт на диске; `pull` — сколько скачивать при `docker pull`;
  `ours` — сколько добавляем мы поверх `phpswoole/swoole`.
- `pull` с пометкой `(estimated)` — оценка сжатием образа: на обычном драйвере Docker
  (`overlay2`) точного числа нет. С Docker Hub она сходится — там у каждого тега есть
  размер по архитектурам.
- `ours` есть, только если базовый `phpswoole/swoole:…` лежит у тебя локально
  (`docker pull phpswoole/swoole:6.3.1-php8.5-alpine`).
- Потом посмотреть: `docker image ls flytachi/winter` — колонка `DISK USAGE`.
- Если Swoole не релиз — строка `! … not a release — do not publish it`.
- Первая сборка — пара минут (компилируются расширения), повторные — секунды.

## test.sh — проверить у себя

```bash
./test.sh                                   # все сборки из versions.json
./test.sh 8.5 6.4.0                         # одну сборку
./test.sh --app ../winter-demo              # + настоящий запуск проекта
SMOKE_PORT=19000 ./test.sh --app ../winter-demo   # если порт 18080 занят
```

Сначала образ нужно собрать (`./build.sh`). Проверяет:

| Блок | Что |
| --- | --- |
| extensions | `swoole`, `pcntl`, `posix`, `bcmath`, `pdo_pgsql`, `pgsql`, `pdo_mysql`, `redis`, opcache |
| runtime | версии PHP и Swoole совпадают с `versions.json`, Swoole — релиз, всё работает от `winter` (uid 1000), opcache включён и выключается `WINTER_OPCACHE=0`, `memory_limit 256M`, есть `bash` и автодополнение `./call` |
| application (`--app`) | проект стартует, отвечает по HTTP или HTTPS (если в его `.env` есть `SERVER_TLS_*`), PID 1 — приложение и работает от `winter`, консоль в контейнере тоже `winter`, `./call ap<Tab>` подсказывает команды проекта, `winter` может писать в `/app`, `docker stop` завершает с кодом 0 |

В конце `OK`, или `FAILED: <образы>` с кодом выхода 1 — тогда рядом с проверкой `✗` и
лог контейнера. Проект копируется во временную папку: оригинал не меняется. Ему нужен
свой `vendor/`.

---

## Публикация

Делает GitHub, сам `build.sh` ничего не публикует.

**Когда:** каждый `push` в `main`, каждый понедельник (пересборка с обновлениями
безопасности базового образа) и вручную — GitHub → Actions → publish → Run workflow.

**PR в `main`:** тот же workflow собирает и прогоняет `test.sh` на каждой сборке, но
ничего не публикует — видно, зелёное ли, до мерджа.

**Что делает:** для каждой сборки из `versions.json` собирает образ, прогоняет `test.sh`
(упала — эта сборка не публикуется), публикует `amd64` + `arm64` с тегами из таблицы выше.
Потом удаляет датированные теги сверх `keep` — самые старые. Для этого токену
`DOCKERHUB_TOKEN` нужно право удалять (Read, Write, Delete). В логе шага `Status` — та же
таблица, что у `./status.sh`.

**Страница на Docker Hub** (Repository overview и короткое описание) — тоже из CI, задача
`description`: после каждой успешной публикации она заливает туда `DOCKERHUB.md`.
Менять текст — в `DOCKERHUB.md`, не на сайте: правка на сайте перезапишется при следующем
push. Короткое описание (до 100 символов) — в `publish.yml`, `short-description`.

`{{updated}}` в `DOCKERHUB.md` CI заменяет на дату публикации — страница обновляется после
каждой успешной публикации, понедельничной тоже. Бейджи стоят в строке таблицы: так они идут
в ряд и на Docker Hub.

В `DOCKERHUB.md` **абзац — одной строкой**.
Docker Hub, в отличие от GitHub, каждый перенос строки показывает как разрыв: абзац,
перенесённый по 90 символов, там рвётся посреди предложения.

## Токен Docker Hub

CI нужны два секрета: `DOCKERHUB_USERNAME` и `DOCKERHUB_TOKEN`. Токен — один на всё:
публикация, удаление старых тегов, страница.

1. **Выпустить токен:** https://app.docker.com/settings/personal-access-tokens →
   Generate new token.
   - Description: `github winter-docker-image`
   - Expiration date: на твой вкус; истечёт — CI упадёт на входе, выпустишь новый
   - Access permissions: **Read, Write, Delete** — без Delete не работают удаление
     датированных тегов и обновление страницы
2. Скопировать токен — Docker Hub покажет его один раз.
3. **Положить в GitHub:** https://github.com/Flytachi/winter-docker-image/settings/secrets/actions
   - `DOCKERHUB_TOKEN` — Update (или New repository secret), вставить токен;
   - `DOCKERHUB_USERNAME` — `flytachi`, если его ещё нет.
4. Старый токен (если был только Read & Write) — удалить там же, где выпускал.

## Если что-то не так

| Симптом | Что смотреть |
| --- | --- |
| `versions.json: …` до сборки | сообщение говорит, что не так; `./build.sh --check` |
| CI, шаг `prune`: `not removed — Docker Hub answered 401/403` | у `DOCKERHUB_TOKEN` нет права удалять — выпусти токен с Read, Write, Delete |
| CI, задача `description` падает с `Forbidden` / `401` | то же: токен без Delete — см. «Токен Docker Hub» |
| текст на Docker Hub вернулся к старому | его перезаписал CI из `DOCKERHUB.md` — правь там |
| `build.sh`: `not found` на `FROM` | такой версии `phpswoole/swoole` нет — проверь теги на Docker Hub |
| `test.sh`: `not built` | сначала `./build.sh` с теми же версиями |
| `test.sh`: `✗ redis missing` и т.п. | скрипт в `extensions/` не отработал — смотри вывод `build.sh` |
| `test.sh`: `✗ HTTP(S) did not answer` | лог контейнера в конце; часто нет `vendor/` в проекте или занят порт (`SMOKE_PORT`) |
| `test.sh`: `✗ docker stop: exit 137` | приложение не уложилось в 30 секунд и было убито |
| заглянуть внутрь | `docker run --rm -it flytachi/winter:8.5 bash` |
| `test.sh`: `✗ no completion for call` | нет `/etc/bash/winter.sh` в образе — смотри `COPY shell/` в `Dockerfile` |
| удалить локальный образ | `docker rmi flytachi/winter:8.5-swoole6.2.3` |

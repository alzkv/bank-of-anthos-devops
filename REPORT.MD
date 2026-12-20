# DO14 Final: CI/CD Bank of Anthos на self-hosted GitLab и k3s

Автор: Salavat (School 21). Репозиторий: `keayuo/do14_final`, ветка `develop`.

> Пометки `TODO` в тексте: места, где нужны твои формулировки или данные, которых нет в логах сессии. Перед сдачей их нужно заполнить или удалить.

## 1. Цель и результат

Развернуть open-source приложение **Bank of Anthos** (6 микросервисов и 2 PostgreSQL) и построить для него полный цикл: Dockerfile, тесты, Helm-чарт, пайплайн `build → test → scan → staging → prod` на GitLab Runner в Kubernetes.

Сверх минимума реализовано:

- собственный GitLab CE с HTTPS и Registry;
- кластер k3s, поднимаемый кодом (OpenTofu и Ansible), с runbook пересоздания;
- сборка без Docker-демона (Kaniko);
- сканирование образов Trivy с блокирующим гейтом;
- аудит Kubernetes API;
- разделение прав ServiceAccount для сборки и деплоя.

Итог: пайплайн #34 (полный цикл) и #35 (только деплой, без пересборки) зелёные, staging и prod отвечают `200` на `/login`, вход под `testuser` работает на обоих.

## 2. Схема стенда

```mermaid
flowchart LR
  dev[Kali: разработка, tofu, ansible, kubectl] -->|git push, HTTPS| gl
  subgraph acer[Acer, Ubuntu Server 24.04, 192.168.1.168]
    gl[GitLab CE + Registry :5050<br/>gitlab.local, самоподписанный TLS]
  end
  subgraph kali[Kali: libvirt/QEMU/KVM]
    subgraph vm[VM k3s-node 192.168.122.82: 3 vCPU, 6 GB]
      runner[ns gitlab-runner: runner, Kubernetes executor]
      stg[ns staging :30080]
      prod[ns prod :30081, frontend x2]
    end
  end
  gl -->|jobs| runner
  runner -->|Kaniko push| gl
  runner -->|helm upgrade| stg
  runner -->|helm upgrade, manual| prod
  vm -->|pull образов| gl
```

| Компонент | Значение |
|---|---|
| Хост | Kali (zsh), настольный ПК: Intel Core i5-4690K 3.5 ГГц, 4 ядра, 15 ГБ ОЗУ, libvirt/QEMU/KVM; dual-boot с Windows, система на отдельном разделе |
| k3s-node | Ubuntu 22.04, k3s v1.31.4+k3s1 (all-in-one), 3 vCPU, 6 ГБ, 30 ГБ, autostart |
| GitLab | CE (Omnibus) на отдельном ноутбуке Acer: 4 ядра, 15 ГБ ОЗУ, SSD 480 ГБ, Ubuntu Server 24.04, hostname `gitlab.local` (IP 192.168.1.168 зарезервирован в роутере), HTTPS, Registry `gitlab.local:5050` |
| Образы | `gitlab.local:5050/keayuo/do14_final/<сервис>:<тег>` |
| Namespaces | `gitlab-runner`, `staging`, `prod` |
| Доступ к приложению | NodePort: staging 30080, prod 30081 |

Сервисы: `frontend`, `userservice`, `contacts` (Python, uv), `ledgerwriter`, `balancereader`, `transactionhistory` (Java 17, Spring Boot 3.5.16), `accounts-db`, `ledger-db` (PostgreSQL).

## 3. Выбор инструментов

| Решение | Почему |
|---|---|
| k3s all-in-one вместо kubeadm | В предыдущем проекте (DO11) три VM k3s (Vagrant) перегружали хост с 4 ядрами: пришлось выключить один worker и поднять память VM. Одна VM даёт тот же набор возможностей (Ingress, RBAC, Helm) при вдвое меньшей нагрузке. TODO: добавь свои причины, если есть |
| OpenTofu вместо Terraform | Реестры HashiCorp и OpenTofu недоступны по региону. Провайдер `dmacvicar/libvirt` 0.8.3 ставится через `filesystem_mirror` в `~/.tofurc` |
| Kaniko (форк GitLab) вместо Docker-in-Docker | Runner работает в Kubernetes без привилегированных контейнеров. Образ Google v1.24.0 не принимал кастомный CA, поэтому используется `registry.gitlab.com/gitlab-ci-utils/container-images/kaniko:debug` |
| GitLab Container Registry | Образы остаются внутри контура, доступ по токену CI |
| Свой GitLab на отдельной машине | Нужен реальный HTTPS и отделение CI-сервера от кластера, на котором он деплоит |
| Helm | Один чарт, три файла значений: `values.yaml`, `values-staging.yaml`, `values-prod.yaml` |

## 4. Пайплайн

Стадии: `.pre → build → test → scan → staging → prod`.

| Job | Что делает |
|---|---|
| `resolve_tag` | Тег образов = 8 символов SHA последнего коммита, менявшего `src/services`. Результат передаётся dotenv-артефактом. Сборка и деплой всегда используют один и тот же тег |
| `build_image` (matrix ×8) | Kaniko, кэш слоёв в `$CI_REGISTRY_IMAGE/cache`, без `--skip-tls-verify`. CA кладётся в `/kaniko/ssl/certs/additional-ca-cert-bundle.crt` |
| `test_java` (×3), `test_python` (×3) | `mvn -B test`; `uv sync --frozen` и `pytest` |
| `trivy_scan` | Trivy 0.75.0, все 8 образов, `--ignore-unfixed --severity HIGH,CRITICAL --exit-code 1`; при изменениях в `src/services` блокирует пайплайн, иначе запускается вручную |
| `staging` | Авто на `develop`: `helm upgrade --install --atomic --wait --timeout 15m`, затем проверка `/login` |
| `prod` | Вручную (manual), тот же Helm, значения `values-prod.yaml` |

### Оптимизации

- **`rules:changes` на `src/services/**`:** коммит, трогающий только Helm или CI, пропускает сборку, тесты и скан. Проверено: пайплайн #35 занял 2 мин 30 с вместо ~20 мин полного цикла.
- **`concurrent=2`, `request_concurrency=2`:** полный пайплайн ~12 мин вместо 17–18 (при условии свободных ≥2 ГБ ОЗУ на узле).
- **Общий тег (`resolve_tag`):** исключает деплой тега, которого нет в Registry. Известная особенность: если коммит меняет `src/services`, но сборка упала, деплой на этом теге невозможен, поэтому в такой момент не пушатся коммиты, меняющие только CI.
- **Выделенная DB-логика Helm:** `--atomic` откатывает релиз при неуспехе, `jwt.create=false` не пересоздаёт секрет.

## 5. Права и секреты

- Job-поды по умолчанию работают под ServiceAccount `gitlab-job` без прав в кластере.
- Деплой-job'ы переопределяют ServiceAccount на `gitlab-deploy`, это разрешено только по regex `^gitlab-deploy$` (`service_account_overwrite_allowed`).
- Менеджер runner (SA `gitlab-runner`) получил суженную Role: `pods`, `pods/exec`, `pods/attach`, `pods/log`, `secrets`, `services`.
- Role деплоя в `staging` и `prod`: `deployments`, `services`, `configmaps`, `secrets`, `statefulsets`, `pvc`, `pods`, `serviceaccounts`, `replicasets`.
- Секреты вне git: JWT-ключи (**разные RSA-пары** для staging и prod), `gitlab-registry-cred` (PAT с `read_registry`), `gitlab-ca-cert` (ключ в секрете обязан называться `gitlab.local.crt`).
- Переменная CI `GITLAB_CA_CERT`: тип File, не Protected.

## 6. TLS и найденные грабли

Самоподписанный сертификат (CN=`gitlab.local`, SAN: DNS и IP) используется для UI и Registry. Он добавлен в системный trust store Kali и k3s-node.

| Проблема | Решение |
|---|---|
| Registry realm на приватный IP или `http` отвергается клиентом | Использовать только hostname и HTTPS |
| `certsSecretName` в чарте runner требует имя `<hostname>.crt` | Ключ секрета `gitlab.local.crt` |
| CoreDNS: один `hosts` на server block, ручные правки `coredns.yaml` перезаписываются при рестарте k3s | Настройка только через ConfigMap `coredns-custom` |
| containerd использует системный trust store и `/etc/hosts` узла, а не CoreDNS | Запись `gitlab.local` в `/etc/hosts` k3s-node (Ansible) |
| Helm `pending-upgrade` после прерванного релиза | Откат или удаление зависшего релиза перед повтором |
| Trivy не видел `.trivyignore` | У job'а стоял `GIT_STRATEGY: none`; включён `fetch`, файл указан флагом `--ignorefile` |
| Exit code 137 у сборки Java | OOM при параллельных сборках; помогает Retry без параллельной нагрузки или лимит `MAVEN_OPTS` |

Общий вывод: любая нестыковка в цепочке «имя, сертификат, DNS, containerd» проявляется как ошибка загрузки образа, а не TLS, поэтому диагностику надо начинать с узла, а не с пода.

## 7. Безопасность

### 7.1 Результаты Trivy: до и после

| Образ | Первый скан (тег `3c5b90d6`) | Итог (пайплайн #34) |
|---|---|---|
| Java: ledgerwriter, balancereader, transactionhistory | jar: 11 (6 HIGH, 5 CRITICAL); Ubuntu-слой чист | Ubuntu 0, jar 0, `pebble` удалён |
| Python: frontend, userservice, contacts | Debian 13.6: 20 (17 HIGH, 3 CRITICAL) и 4 HIGH в Python | Debian 13.7: 0; находок Python нет |
| PostgreSQL: accounts-db, ledger-db | Alpine 3.24.1: 9 HIGH; gosu: 22–25 (1 CRITICAL) | Alpine 3.24.2: 0; `trivy_scan` пройден |

TODO: вставь строки `Total:` из лога `trivy_scan` пайплайна #34 по всем 8 образам (см. п. 12.6).

### 7.2 Что и как исправлено

| Находка | Исправление |
|---|---|
| tomcat-embed-core 10.1.55 (3 CRITICAL) | `tomcat.version` 10.1.59 в трёх `pom.xml` (10.1.58 в Maven Central не опубликована) |
| netty-handler / netty-codec 4.1.135 | `netty.version` 4.1.137.Final |
| jackson-core / databind | `jackson-bom.version` 2.22.3; явная версия `2.22.2` у `jackson-databind` заменена ссылкой на свойство, иначе она перебивала BOM |
| postgresql 42.7.11 | `postgresql.version` 42.7.12 |
| Go stdlib в `/usr/bin/pebble` (3 HIGH) | Бинарник не запускается (PID 1: `java -jar app.jar`), владельца в dpkg нет. Удалён в финальной стадии Dockerfile: `RUN rm -f /usr/bin/pebble` |
| Debian: gzip, pcre2, sqlite, openssl, perl-base (17) | `apt-get update && apt-get upgrade -y` в финальной стадии Python-образов |
| msgpack, urllib3 2.7.0 (HIGH) | Вендоренные копии внутри pip (`pip/_vendor/`), а не зависимости приложения. Pip в рантайме не нужен: `python -m pip uninstall -y pip` |
| Alpine: libcrypto3, libuuid и др. (9) | Новый digest базового образа `postgres:16.15-alpine` и `apk upgrade --no-cache` |
| gosu на Go 1.24.6 (до 25 находок, 1 CRITICAL) | В образ ставится gosu из Alpine (Go 1.26.8), встроенный `/usr/local/bin/gosu` удаляется |

Урок по gosu: симлинк `ln -sf` не помог. В запущенном поде был уже новый бинарник (`gosu --version` показал `go1.26.8`), но Trivy продолжал отчитываться по старому файлу из нижнего слоя образа. Помогло явное удаление (`rm -f`): запись об удалении в верхнем слое Trivy учитывает. Скриншот: вывод `kubectl exec` в `ledger-db-0` и отчёт до и после.

### 7.3 Принятые риски

В `.trivyignore` оставлены ровно два CVE, оба в `spring-webmvc` 6.2.19. Игнорируются глобально, поэтому для каждого записано обоснование.

| CVE | Что затрагивает | Почему не эксплуатируется | Проверка |
|---|---|---|---|
| CVE-2026-47884 | RCE через `XsltView` | XSLT в сервисах не используется | `grep -rniE "xslt" src/services` пуст |
| CVE-2026-47890 | Повреждение потока Server-Sent Events | SSE не используется | `grep -rniE "SseEmitter\|text/event-stream\|ServerSentEvent" src/services` пуст |

Исправление есть только в Spring Framework 7.0.9, то есть требует Spring Boot 4 (мажорный переход: Tomcat 11, Jackson 3, Spring Cloud). Проверка Maven Central 2026-10-11 (02:39 UTC): для `spring-webmvc` последняя версия 6.2.x это 6.2.19, для Boot 3.5.x последняя 3.5.16, патча в линейке 6.x нет. План: миграция на Boot 4 отдельной задачей; выход 6.2.20 или Boot 3.5.17 снимет вопрос без миграции.

### 7.4 Гейт качества

`trivy_scan` при изменениях в `src/services` запускается автоматически и имеет `allow_failure: false`: при появлении новой HIGH/CRITICAL с доступным исправлением пайплайн останавливается до `staging`. Ручной запуск остаётся неблокирующим. Honest note: на момент сдачи все образы чистые, поэтому срабатывание гейта на живой находке не продемонстрировано.

### 7.5 Чеклист

| Мера | Статус |
|---|---|
| TLS для UI и Registry по hostname, без `skip-verify` | Выполнено |
| Раздельные JWT-ключи staging и prod | Выполнено |
| Сужение RBAC runner (`gitlab-job`, overwrite по regex) | Выполнено |
| Аудит k3s | Выполнено (п. 8) |
| Сканирование образов и блокирующий гейт | Выполнено |
| SSH только по ключам | Выполнено (п. 9) |
| Воспроизводимость (IaC и RUNBOOK) | Выполнено (п. 10) |

## 8. Аудит Kubernetes API

Конфигурация: `/etc/rancher/k3s/config.yaml.d/audit.yaml` и политика `/var/lib/rancher/k3s/server/audit.yaml`. Уровень Metadata, шумные запросы отфильтрованы, у секретов тела не пишутся. Ротация: 100 МБ ×5 файлов, 30 дней. Проверено: в логе видны `system:admin` и `gitlab-deploy` (операции helm и secrets). Лог лежит на самой VM.

## 9. SSH

| Хост | Результат |
|---|---|
| k3s-node `192.168.122.82` | `passwordauthentication no`, `pubkeyauthentication yes`, `permitrootlogin without-password` |
| Acer (GitLab) `192.168.1.168` | Изначально `passwordauthentication yes` (вход по паролю проходил). Исправлено файлом `/etc/ssh/sshd_config.d/00-hardening.conf`. Проверка: вход по паролю даёт `Permission denied (publickey)`, вход по ключу работает |

TODO: приложи вывод `sshd -T` для обоих хостов (для Acer после правки) и вывод проверки отказа.

## 10. Воспроизводимость

В репозитории (`DO14_prep`): `src/infra/opentofu` (VM k3s-node, cloud-init; `tofu plan`: No changes), `src/infra/ansible` (`k3s-install.yml`, `k3s-node-config.yml`; повторный прогон `changed=0`), `src/deploy/bootstrap` (namespaces, RBAC, `coredns-custom`; `kubectl diff` пуст), `src/ci/runner-values.yaml` (без токена), `src/docs/RUNBOOK.md` (порядок пересоздания и список граблей). `tfstate` лежит локально и в `.gitignore`.

## 11. Известные компромиссы

- Самоподписанные сертификаты (нет внешней цепочки доверия).
- Staging и prod на одном узле и в одной VM, разделены только namespace; единая точка отказа.
- Аудит-лог не отправляется во внешнее хранилище.
- Токен runner (`glrt-...`) попал в чат и не был ротирован; решение принято осознанно. TODO: уточни формулировку или сделай ротацию до сдачи.
- Секреты создаются вручную и не хранятся в git. На раннем этапе JWT-ключ был один на оба окружения (упрощение для стенда), затем разделён.
- Personal Access Token `k3s-registry-pull` (scope `read_registry`) попал на скриншот в чате. TODO: подтверди, что токен отозван и создан заново, либо укажи это как принятый риск (ущерб ограничен чтением Registry).
- На раннем этапе Kaniko работал с `--skip-tls-verify`. Это был временный шаг: в итоге цепочка доверия полностью включена (п. 6).
- Ручные правки файлов k3s (например, `coredns.yaml`) перезаписываются, настройка возможна только через `coredns-custom`.
- Два принятых CVE в `spring-webmvc` (п. 7.3).
- TODO: проверь, задан ли `USER` в Python-образах (в `frontend/Dockerfile` строка `USER` не найдена); если контейнеры работают от root, добавь пункт или исправь.
- Резервная копия `tfstate` и kubeconfig хранится вне репозитория. TODO: сделай копию и укажи где.

## 12. Подтверждения

### 12.1 Пайплайны

Полный цикл (#34): все стадии зелёные, `trivy_scan` пройден, `prod` выкачен вручную.

![Пайплайн #34](img/pipeline-34-passed.png)

Только деплой после включения гейта (#35): `build` и `test` пропущены, `trivy_scan` стал ручным, `staging` выкатил существующий тег. 2 мин 30 с против ~20 мин.

![Пайплайн #35](img/pipeline-35-deploy-only.png)

### 12.2 Работающее приложение

Staging (порт 30080):

![Staging](img/staging-login.png)

Prod (порт 30081): баланс и история транзакций.

![Prod](img/prod-login.png)

Состояние prod, вывод `kubectl`: все поды `Running`, БД на теге `0a54b445`, `/login` отвечает `200` на staging и prod.

```text
statefulset.apps/accounts-db  gitlab.local:5050/keayuo/do14_final/accounts-db:0a54b445
statefulset.apps/ledger-db    gitlab.local:5050/keayuo/do14_final/ledger-db:0a54b445
accounts-db-0 1/1 Running | ledger-db-0 1/1 Running | frontend x2, остальные сервисы Running
prod login: 200
staging login: 200
```

### 12.3 Trivy

Java «до» исправлений (tomcat 10.1.55, netty, jackson, postgresql, spring-webmvc):

![Trivy до](img/trivy-before-java.png)

Итоговые отчёты Java-образов (тег `fb67d638`): `ubuntu 26.04: 0`, `app/app.jar: 0`, строки `Total:` отсутствуют.

Подмена gosu. В запущенном поде `ledger-db-0` (до удаления старого бинарника) симлинк указывал на Alpine-сборку, Trivy же продолжал видеть бинарник из нижнего слоя:

```text
-rwxr-xr-x 1 root root 1977120 Sep  4 17:07 /usr/bin/gosu
lrwxrwxrwx 1 root root      13 Oct 11 03:25 /usr/local/bin/gosu -> /usr/bin/gosu
1.19 (go1.26.8 on linux/amd64; gc)
```

### 12.4 Проверка наличия исправления spring-webmvc

![Maven Central](img/maven-central-spring-check.png)

### 12.5 SSH

k3s-node `192.168.122.82`:

```text
permitrootlogin without-password
pubkeyauthentication yes
passwordauthentication no
```

Acer `192.168.1.168`: до правки `passwordauthentication yes` (вход по паролю проходил), после `00-hardening.conf`:

```text
$ ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no keayuo@192.168.1.168
keayuo@192.168.1.168: Permission denied (publickey).
$ ssh keayuo@192.168.1.168 'echo key-login-ok'
key-login-ok
```

### 12.6 Ещё нужно приложить

- `Total:` из лога `trivy_scan` (#34) по всем 8 образам.
- Запись аудит-лога с `system:admin` и `gitlab-deploy`.
- `tofu plan` (No changes) и `ansible-playbook` (`changed=0`).
- `sshd -T` для Acer после правки (`passwordauthentication no`).

## 13. Хронология проекта

1. **Выбор приложения и подготовка.** Взят Bank of Anthos (GoogleCloudPlatform/bank-of-anthos). Написаны Dockerfile для трёх Java-сервисов, тесты для frontend, все 8 образов сначала собирались и пушились в Docker Hub. Создан Helm-чарт (`values-staging.yaml`, `values-prod.yaml`); исправлена опечатка `mainClass` в `pom.xml` transactionhistory. Пробное развёртывание шло на k3s из DO11 (три VM Vagrant), staging на NodePort 30080.
2. **Решение пересобрать стенд.** Вместо VirtualBox/Vagrant выбраны libvirt/QEMU, OpenTofu и Ansible, а GitLab вынесен на отдельный ноутбук. Multipass (snap) на Kali rolling не работал из-за TLS-бэкенда Qt, поэтому от него отказались.
3. **Инфраструктура.** Создана VM `k3s-node`, k3s установлен Ansible'ом, kubeconfig забран на хост. Установлен GitLab CE, создан пользователь `keayuo` (root только для администрирования), проект и Registry с TLS. Созданы namespaces, RBAC, `gitlab-registry-cred` и `jwt-key`, установлен GitLab Runner.
4. **Первый рабочий пайплайн (#9).** После долгой отладки Kaniko с самоподписанным сертификатом (временно `--skip-tls-verify`) пайплайн прошёл целиком: build, test, staging, prod. Тогда же выявлены уроки: Helm зависал на час и оставлял релиз в `pending-upgrade` (лечится удалением секрета последней ревизии `sh.helm.release.v1.boa.vN` и повтором job), а под StatefulSet иногда не пересоздавался сам и требовал `kubectl delete pod`. В `deploy-role` `serviceaccounts` и `replicasets` добавлены по ошибкам `helm --wait/--atomic`.
5. **Закрытие чеклиста безопасности (по порядку).**
   - TLS на hostname `gitlab.local` и форк Kaniko вместо `--skip-tls-verify`; после смены имени пересозданы `imagePullSecret` (containerd сопоставляет креды по точному хосту, IP и hostname не взаимозаменяемы), добавлена запись в `/etc/hosts` и CA в trust store узла.
   - Раздельные JWT-ключи staging и prod (SHA-256 публичных ключей различаются); временные ключи удалены через `shred -u`.
   - Сужение RBAC runner (`gitlab-job`, overwrite по regex).
   - `rules:changes` и `resolve_tag`: пайплайн #14 (коммит менял `src/services`, тег `a23b2ddf` одинаков для сборки и деплоя), пайплайн #15 (коммит только в Helm: 3 job'а, 25 с вместо ~17 мин).
   - `concurrent=2`; аудит k3s (проверен тестовым namespace и деплоем от `gitlab-deploy`).
   - Воспроизводимость: `src/deploy/bootstrap` (`kubectl diff` пуст), CoreDNS через `coredns-custom`, Ansible-плейбук узла (повторный прогон `changed=0`), `tofu plan` без изменений, `src/docs/RUNBOOK.md`. После одновременной перезагрузки всех трёх машин стенд поднялся сам.
   - Trivy и ремедиация (п. 7): первый скан, неудачный пайплайн #22 (Tomcat 10.1.58 не опубликован), откаты и правки, итоговые пайплайны #34 и #35.

Проверка выдержки: после одновременной перезагрузки всех трёх машин (Kali, Acer-GitLab, VM k3s-node) стенд поднялся без ручных действий: `virsh autostart`, systemd-сервис GitLab и запись `gitlab.local` в `/etc/hosts` на месте.

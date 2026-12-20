# RUNBOOK: пересоздание стенда DO14

Составлен по фактически выполненным шагам. Полное пересоздание с нуля по этому файлу не проверялось.

## 1. GitLab-сервер (Acer, 192.168.1.168)
Сертификат с именем и IP (самоподписанный):

    sudo openssl req -x509 -nodes -days 825 -newkey rsa:2048 \
      -keyout /etc/gitlab/ssl/gitlab.local.key -out /etc/gitlab/ssl/gitlab.local.crt \
      -subj "/CN=gitlab.local" -addext "subjectAltName=DNS:gitlab.local,IP:192.168.1.168"
    sudo chmod 600 /etc/gitlab/ssl/gitlab.local.key
    echo "127.0.0.1 gitlab.local" | sudo tee -a /etc/hosts

В /etc/gitlab/gitlab.rb: external_url 'https://gitlab.local', registry_external_url 'https://gitlab.local:5050',
letsencrypt['enable'] = false (иначе Omnibus пытается выпустить сертификат через ACME и падает),
gitlab_rails['nginx'] и registry['nginx'] с ssl_certificate / ssl_certificate_key на файлы выше,
redirect_http_to_https = true. Затем sudo gitlab-ctl reconfigure.

Причина hostname вместо IP: клиент Kaniko отвергает realm токена на приватный IP и на http.

## 2. Рабочая машина (Kali)
- /etc/hosts: 192.168.1.168 gitlab.local
- Сертификат: копия gitlab.local.crt в /usr/local/share/ca-certificates/, затем update-ca-certificates
- OpenTofu: реестры HashiCorp и OpenTofu недоступны из региона, провайдер dmacvicar/libvirt v0.8.3 (v0.9+ имеет другую схему)
  скачан с GitHub releases и подключён через filesystem_mirror в ~/.tofurc
- libvirt: пул default (virsh pool-define-as default dir --target /var/lib/libvirt/images), сеть default, автозапуск

## 3. Виртуальная машина и k3s
    cd infra/opentofu && tofu init && tofu apply
    virsh autostart k3s-node
    cd ../ansible
    ansible-playbook -i inventory.ini k3s-install.yml
    ansible-playbook -i inventory.ini k3s-node-config.yml
    sed -i 's/127.0.0.1/192.168.122.82/' kubeconfig-k3s-node.yaml
    export KUBECONFIG=$PWD/kubeconfig-k3s-node.yaml

k3s-node-config.yml: запись gitlab.local в /etc/hosts узла (нужна containerd), сертификат в системное хранилище, аудит.

## 4. Объекты кластера
    kubectl apply -f deploy/bootstrap/

Namespaces, ServiceAccount'ы (gitlab-runner, gitlab-job, gitlab-deploy), Role/RoleBinding, DNS-запись gitlab.local (ConfigMap coredns-custom).

## 5. Секреты (не хранятся в git)
JWT-ключи, отдельная пара на каждое окружение:

    openssl genrsa -out jwt.key 4096 && openssl rsa -in jwt.key -pubout -out jwt.key.pub
    kubectl create secret generic jwt-key -n staging --from-file=jwtRS256.key=jwt.key --from-file=jwtRS256.key.pub=jwt.key.pub
    shred -u jwt.key jwt.key.pub      # и повторить с НОВОЙ парой для prod

Pull-секрет реестра. Токен: GitLab, профиль, Personal access token, область read_registry.

    kubectl create secret docker-registry gitlab-registry-cred -n staging \
      --docker-server=gitlab.local:5050 --docker-username=keayuo --docker-password="$TOKEN"
    (то же для prod)

Сертификат для раннера. Имя ключа в Secret обязано быть <hostname>.crt:

    kubectl create secret generic gitlab-ca-cert -n gitlab-runner --from-file=gitlab.local.crt=gitlab.local.crt

## 6. GitLab (интерфейс)
- Пользователь keayuo, проект do14_final
- CI/CD, Variables: GITLAB_CA_CERT, тип File, Visible (многострочное значение не маскируется), Protected выключен
- CI/CD, Runners, New project runner, Run untagged jobs: получить токен glrt-...

## 7. Раннер
    helm repo add gitlab https://charts.gitlab.io
    helm upgrade --install gitlab-runner gitlab/gitlab-runner -n gitlab-runner \
      -f src/ci/runner-values.yaml --set runnerToken="$RUNNER_TOKEN"

В логах: Verifying runner... is valid. Токен в репозиторий не коммитить.

## 8. Первый пайплайн
Первый коммит должен затрагивать src/services, иначе сборка пропустится, а тега в реестре нет.
Образы тегируются SHA последнего коммита, менявшего src/services (job resolve_tag). prod запускается вручную.

## Известные грабли
- Helm upgrade завис, release в pending-upgrade: удалить последний секрет sh.helm.release.v1.boa.vN в namespace, Retry.
- ImagePullBackOff при рабочем реестре: проверить на узле hosts, сертификат в update-ca-certificates, imagePullSecret с тем же хостом (gitlab.local:5050, не IP).
- Раннер: certificate signed by unknown authority при заданном certsSecretName: ключ в Secret должен называться <hostname>.crt.
- CoreDNS: плагин hosts один на server block; правки manifests/coredns.yaml k3s перезаписывает, использовать coredns-custom. После рестарта CoreDNS подождать около 30 секунд.
- StatefulSet после смены тега иногда не пересоздаёт под: kubectl delete pod <имя>-0.
- Сборка пропущена, а образа с тегом нет: изменить файл в src/services.

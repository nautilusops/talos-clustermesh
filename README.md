# talos-clustermesh: два кластера Talos в Hetzner и DigitalOcean с Cilium ClusterMesh

Один `terraform apply` поднимает два кластера Kubernetes на Talos у разных провайдеров, связывает их site-to-site WireGuard через шлюзы и объединяет в Cilium ClusterMesh. Поды и сервисы видны из обоих кластеров по частным адресам, без NAT.

```
Hetzner fsn1                                              DigitalOcean fra1
10.10.0.0/24                                              10.20.0.0/20
cp-1, w-1, w-2 --hcloud route--> gw-hz ==WireGuard== gw-do <--маршрут в Talos-- cp-1, w-1, w-2
pods 10.244.0.0/16                                        pods 10.245.0.0/16
```

Путь пакета под-под между облаками и MTU:

```
pod hz --> node hz --> gw-hz ====== Internet ====== gw-do --> node do --> pod do
 1370      VXLAN +50 = 1420      WireGuard +60 = 1480        VXLAN off     1370
```

`cilium_mtu` = MTU туннеля (1420): Cilium сам вычитает 50 байт VXLAN, под получает 1370.

Порты между площадками:

```
TCP 32379  clustermesh-apiserver (NodePort)   nodes <-> nodes, via tunnel
UDP 8472   VXLAN                              nodes <-> nodes, via tunnel
TCP 4240   cilium-health                      nodes <-> nodes, via tunnel
UDP 51820  WireGuard                          gw <-> gw, Internet
TCP 50000  Talos API, TCP 6443 Kubernetes API admin IP only (public addresses)
```

## Состав

| Что | Где |
|---|---|
| Сеть, шлюз, firewall, образ Talos, 3 ВМ `cx23` в Hetzner | `modules/net-hcloud` |
| VPC (вне стека), шлюз, firewall, образ Talos, 3 Droplet в DO | `modules/net-do` |
| Talos, bootstrap, Cilium inline-манифестом, ClusterMesh | `modules/talos-cluster` |
| cloud-init шлюза: WireGuard, форвардинг, MSS clamp | `templates/wg-gateway.yaml.tftpl` |
| Общий CA Cilium, ключи WireGuard, сборка модулей | `main.tf` |
| Проверка остатков после сноса | `audit.sh` |

Версии: Talos v1.14.7, Kubernetes v1.36.7, Cilium 1.20.5, Terraform 1.16, провайдеры закреплены в `versions.tf`.

## Что нужно заранее

1. Проект в Hetzner Cloud и токен с правами Read & Write.
2. Команда в DigitalOcean и токен Full Access.
3. Токены в `~/.tfenv`:
   ```bash
   export HCLOUD_TOKEN=...
   export DIGITALOCEAN_TOKEN=...
   ```
4. VPC в DO, один раз и вне стека. Первая VPC в регионе становится VPC по умолчанию, а такую DO удалять не даёт:
   ```bash
   doctl vpcs create --name do-vpc --region fra1 --ip-range 10.20.0.0/20
   ```
5. SSH-ключ `~/.ssh/id_ed25519.pub` (переменная `ssh_public_key_path`). Нужен только шлюзам и потому, что DO не создаёт Droplet из custom image без ключа. В Talos SSH нет.
6. `talosctl` той же минорной версии, что Talos (v1.14): нужен `terraform apply` для обновления Cilium. `kubectl` и `cilium` - для проверок.

## Подъём

```bash
cd talos-clustermesh
set -a; source ~/.tfenv; set +a
terraform init
terraform apply
```

Подъём занимает около 4 минут, затем ещё около 3 минут, пока кластеры пройдут `talosctl health`. Дольше всего создаётся снапшот Talos в Hetzner и импорт образа в DO.

Доступ к Talos API и Kubernetes API открыт только с текущего внешнего IP (переменная `admin_cidrs`). Kubeconfig и talosconfig записываются в `.out/` (каталог в `.gitignore`).

## Проверка

```bash
cd .out
KUBECONFIG=kubeconfig-hz kubectl get nodes
KUBECONFIG=kubeconfig-hz cilium clustermesh status --wait
KUBECONFIG=kubeconfig-do cilium clustermesh status --wait
```

Ожидаемый результат: в обоих кластерах `3/3 configured, 3/3 connected`.

Сквозная проверка: сервис с аннотацией `service.cilium.io/global: "true"` создаётся в обоих кластерах, поды за ним только в одном. Запросы из второго кластера доходят до подов первого. На стенде 26.11.2026: pod-to-pod 9-12 мс, 5 МБ через mesh со скоростью 25 МБ/с.

## Снос

```bash
terraform destroy && ./audit.sh
```

`audit.sh` через API обоих провайдеров перечисляет все платные типы ресурсов, независимо от стейта, и завершается с кодом 1, если что-то осталось. VPC по умолчанию в DO не учитывается: она бесплатная.

Стенд стоит около $0,12 в час.

## Решения

- **Один стейт на оба кластера.** Общий CA и адреса нод соседа берутся напрямую, без `terraform_remote_state`. Для продакшена стейты лучше разделить по площадкам.
- **Общий CA Cilium в Terraform** (`tls_self_signed_cert` → `tls.ca`). Сертификаты ClusterMesh выпускает certgen в кластере (`method: cronJob`), ручной обмен сертификатами не нужен, рендер чарта детерминированный.
- **VPN, а не публичные адреса.** Шлюз WireGuard на каждой площадке, Cilium WireGuard выключен, чтобы не было двойного шифрования и лишнего уменьшения MTU.
- **MTU Cilium 1420**, равен MTU туннеля WireGuard. Cilium сам вычитает 50 байт VXLAN, поды получают 1370. При 1370 в переменной поды получали 1320, один поток был медленнее на 22%.
- **Обновление Cilium через `apply`.** Talos применяет inline-манифест только при bootstrap. При изменении манифеста `terraform_data.cilium_sync` запускает `talosctl upgrade-k8s` с той же версией Kubernetes: манифесты синхронизируются через server-side apply, Kubernetes не обновляется. На свежем кластере шаг пропускается.
- **Маршрут к соседу.** В Hetzner он задаётся облачным `hcloud_network_route`, сеть Hetzner `10.0.0.0/8`, чтобы DHCP выдал нодам маршрут на весь диапазон. В DO маршрут на `eth1` задаётся в machine config Talos.
- **Endpoint WireGuard только у шлюза DO.** Шлюз Hetzner узнаёт адрес соседа из рукопожатия, иначе получается цикл зависимостей.
- **Kubernetes 1.36, а не 1.37**: Cilium 1.20 официально проверен до 1.36.

## Известные проблемы

| Симптом | Причина | Решение в коде |
|---|---|---|
| DO: `422 tag ... does not exist` при создании firewall | firewall по тегу требует существующий тег | ресурсы `digitalocean_tag` |
| Talos: `... is already set in v1alpha1 config` | Talos 1.14 собирает конфиг из документов (`KubeNetworkConfig`, `KubeNodeConfig`, ...) | патчи документами, flannel через `$patch: delete`, kube-proxy через `enabled: false` |
| Talos: `diskSelector.match is required` | патч `UnattendedInstallConfig` теряет селектор | для облачных образов документ не трогать |
| DO: шлюз без WireGuard, в логе cloud-init `unacceptable character` | DO портит UTF-8 в user_data | шаблон только на ASCII |
| Hetzner: частный интерфейс шлюза `DOWN` | Ubuntu не настраивает его сама | netplan с DHCP в cloud-init |
| DO: `403 Can not delete default VPCs` при сносе | первая VPC в регионе становится VPC по умолчанию | VPC вне стека, `data "digitalocean_vpc"` |
| Hetzner: `resource_unavailable` | в локации кончились ВМ этого типа | повторить `apply` или сменить тип или локацию |
| Пинг со шлюза до нод соседа не проходит | ответ идёт на адрес туннеля 192.168.99.x, к нему нет маршрута | не ошибка, проверять с нод и подов |

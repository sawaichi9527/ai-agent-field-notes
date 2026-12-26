# Ubuntu 開機 2 分鐘 16 秒 — systemd-networkd-wait-online 逾時（網路實際由 NetworkManager 管理）

> 2026-12-26 於本機實測。環境：Ubuntu 24.04.5 LTS（GNOME 46，X11）、VM（kernel 7.0.0-56-generic）、
> NetworkManager + systemd-networkd 並存（cloud image，`/etc/netplan/50-cloud-init.yaml`）。
> 本案例和 repo 既有 `2026-11-20-grace-c1-kernel-undo-switch`（GRUB kernel pointer）與
> `2026-11-25-nuc6-alc283-cold-boot-not-reboot`（音訊冷開機）機制不同；repo 原本沒有
> `systemd-analyze` 開機時間分析，這是第一篇。

---

## 0. 結論

- `systemd-analyze`：**9.691 s kernel + 2 min 6.339 s userspace = 2 min 16.030 s**。
- `systemd-analyze blame` 第一名：**`systemd-networkd-wait-online.service` 2 min 166 ms，failed**。
- 根因：主機網路由 **NetworkManager** 管理（`ens33 connected netplan-ens33`；`networkctl` 顯示
  ens33/lo 對 networkd 皆 **unmanaged**），但 cloud image 留下的
  `/etc/systemd/system/network-online.target.wants/systemd-networkd-wait-online.service`
  symlink（日期早於 VM provisioning）仍在，networkd wait-online 等預設 2 分鐘後 timeout exit 1。
- 阻塞鏈：`systemd-networkd-wait-online` → `network-online.target` → `iscsid`/`open-iscsi`
  → `remote-fs-pre.target` → `remote-fs.target` → `apport.service` → `multi-user.target`
  → `graphical.target` → `gdm`。
- 上一輪開機（`-1`）同一天 16:41:26 也出現同一失敗 — **每輪開機都發生**，不是偶發。
- 修正：`systemctl disable` + `mask` systemd-networkd-wait-online；保留
  NetworkManager-wait-online（195 ms）。
- 預期：下次開機約 **15–20 s**（kernel 9.7 s + userspace 約 6–10 s），省約 2 分鐘；需重開機後
  以 `systemd-analyze` 實測確認（本次未重開機）。

---

## 1. 量測

```console
$ systemd-analyze
Startup finished in 9.691s (kernel) + 2min 6.339s (userspace) = 2min 16.030s
graphical.target reached after 2min 6.308s in userspace.

$ systemd-analyze blame | head
2min 166ms systemd-networkd-wait-online.service
    2.644s dev-sda2.device
    2.217s NetworkManager.service
    1.896s snapd.seeded.service
    1.813s accounts-daemon.service
    1.684s snapd.service
    1.570s gnome-remote-desktop.service
    1.565s systemd-udev-trigger.service
    1.305s gpu-manager.service
    1.292s polkit.service
```

`critical-chain` 的尾巴在 graphical 之前，但真正擋時間的是它下面的目標：

```
graphical.target @2min 6.308s
└─multi-user.target @2min 6.307s
  └─apport.service @2min 5.977s +327ms
    └─remote-fs.target @2min 5.962s
      └─remote-fs-pre.target @2min 5.960s
```

`systemd-analyze critical-chain network-online.target` / `systemctl list-dependencies` 可看到
`network-online.target` 在等 `systemd-networkd-wait-online`（見下節）。

---

## 2. 根因證據

### 2.1 該 unit 是「逾時失敗」不是「慢」

```console
$ journalctl -b -u systemd-networkd-wait-online.service
21:48:26 systemd[1]: Starting systemd-networkd-wait-online.service...
21:50:26 systemd-networkd-wait-online[980]: Timeout occurred while waiting for network connectivity.
21:50:26 systemd[1]: systemd-networkd-wait-online.service: Main process exited, code=exited, status=1/FAILURE
21:50:26 systemd[1]: Failed to start systemd-networkd-wait-online.service
```

`systemctl list-units --failed` 只有這一個失敗 unit。

### 2.2 網路其實由 NetworkManager 管得好好的

```console
$ nmcli -t device status
ens33:ethernet:connected:netplan-ens33
lo:loopback:connected (externally):lo

$ networkctl list
IDX LINK TYPE     OPERATIONAL SETUP
  1 lo   loopback carrier     unmanaged
  2 ens33 ether   routable    unmanaged

$ journalctl -b -u NetworkManager-wait-online.service
Starting NetworkManager-wait-online.service...
Finished NetworkManager-wait-online.service.     # 195 ms
```

`systemctl is-enabled`：`NetworkManager-wait-online enabled`、`systemd-networkd-wait-online enabled`
（兩者都被 image 啟用；前者 195 ms、後者 2 分鐘 timeout）。

### 2.3 誰拉它進來、為什麼之前沒人發現

```console
$ ls -la /etc/systemd/system/network-online.target.wants/
NetworkManager-wait-online.service -> /usr/lib/systemd/system/...
systemd-networkd-wait-online.service -> /lib/systemd/system/...   # symlink 日期 8/11，早於 provisioning

$ systemctl show network-online.target -p After
After=network.target systemd-networkd-wait-online.service NetworkManager-wait-online.service cloud-init.service
```

cloud image 同時帶了兩個 wait-online；networkd 側在這台主機上永遠等不到 managed link →
等 2 分鐘 timeout。`cloud-init` services 這次是 inactive，沒有額外延遲；`NetworkManager-wait-online`
雖然 enabled 且快速完成，仍被 networkd 那個拖住。

### 2.4 上一輪開機也一樣

```console
$ journalctl -b -1 | grep -E "networkd-wait-online|Timeout occurred"
16:41:26 systemd[1]: systemd-networkd-wait-online.service: ... status=1/FAILURE
```

→ 系統性問題，非偶發。

---

## 3. 修正與驗證

```bash
sudo systemctl disable systemd-networkd-wait-online.service
sudo systemctl mask systemd-networkd-wait-online.service
# 保留 NetworkManager-wait-online.service enabled（195 ms，維持 network-online 語意）
```

驗證（不需重開機即可確認設定收斂）：

```console
$ systemctl is-enabled systemd-networkd-wait-online.service
masked
$ ls /etc/systemd/system/network-online.target.wants/
NetworkManager-wait-online.service
$ systemctl list-dependencies network-online.target
network-online.target
└─NetworkManager-wait-online.service
$ systemctl show network-online.target -p After | tr ' ' '\n' | grep wait-online
NetworkManager-wait-online.service
```

注意：目前這次開機的 `masked failed` 狀態會留到重開機（原本已失敗的 unit 不會自動清掉）；
下次開機才會看到新時間。重開機後驗證：

```bash
systemd-analyze
systemd-analyze blame | head -15
systemctl --failed --no-pager
journalctl -b | grep -E "wait-online|Timeout occurred"
```

回滾：`sudo systemctl unmask systemd-networkd-wait-online.service && sudo systemctl enable systemd-networkd-wait-online.service`

---

## 4. 可選 trimming（已一併停用，皆可 `systemctl enable --now <unit>` 還原）

修正 wait-online 後剩下的 unit 都是秒級且並行，不是關鍵路徑大頭；本機仍停用了下列 VM 上
非必要的服務：

| Unit | 開機耗時 | 說明 |
|---|---|---|
| `gnome-remote-desktop.service` | 1.57 s | 未使用遠端桌面；只 `disable` 不 `stop`，避免中斷可能的遠端工作階段 |
| `gpu-manager.service` | 1.31 s | VM 無專有 GPU 切換需求 |
| `power-profiles-daemon.service` | 1.23 s | VM 的 GNOME 電源設定檔無意義 |
| `avahi-daemon.{service,socket}` | 1.22 s | 不需要 mDNS 探索（service 與 socket 都要停，否則 socket 仍會 trigger） |
| `multipathd.{service,socket}` | 474 ms | 單碟 VM，無 multipath 儲存；順帶消掉 `sda: failed to get sysfs uid` 的 udev 雜訊 |
| `apport.service` | 327 ms | 不需要崩潰上報 |

指令：

```bash
sudo systemctl disable --now \
  multipathd.service multipathd.socket avahi-daemon.service avahi-daemon.socket \
  power-profiles-daemon.service apport.service gpu-manager.service
sudo systemctl disable gnome-remote-desktop.service
```

**節省不是相加的**（這些大多並行）；kernel 9.7 s 是 VM 本身的速度，無明顯可調大項。

---

## 5. 非阻塞 log 雜訊（未處理）

- `gkr-pam: couldn't unlock the login keyring`、`app-gnome-gnome-keyring-secrets-*.scope` 與
  `app-gnome-user-dirs-update-gtk-*.scope` failed — autologin 下 keyring/session 的競態，不影响開機時間。
- kernel：`piix4_smbus ... SMBus base address uninitialized`、`No TPM device found`、
  `drm_fb_helper_damage_work hogged CPU`、`W^X violation` — VM/BIOS 既有訊息。

---

## 6. 可迁移的教訓

1. **慢開機是依賴鏈，不是慢 unit**：`blame` 是排行榜，`critical-chain` 才指出誰擋住誰；
   這次 unit 本身是「啟動後 timeout」，被它擋住的 *target* 讓 GDM 等 2 分鐘。
2. **網路正常時，失敗的 wait-online 仍可能主宰開機**：先確認真正的網路管理員
   （`nmcli device status` vs `networkctl list`）；對未使用管理員的 wait-online 是純 2 分鐘稅。
3. **image 帶來的 symlink 會撐過 provisioning**：檢查 `/etc/systemd/system/*.target.wants/*`；
   `mask` 防止 cloud-init/netplan 重新啟用 `disable` 移除的東西。
4. **比對前幾輪開機**（`journalctl -b -1`）再判斷是否偶發。
5. **`disable` 不會停掉正在跑的 unit，socket-triggered 的服務也一樣**：用 `disable --now`；
   停服務時若仍警告 "triggering units are still active"，要把 socket 一併 disable/stop。

---

## 7. 後續追蹤（2026-12-26 下午）：apt-daily 仍會直接跑 wait-online，每次 timer 多 30 秒

boot -2 在 08:43:24 與 12:02:53 各出現一次：

```
systemd-networkd-wait-online[6677]: Timeout occurred while waiting for network connectivity.
apt-helper[6675]: E: Sub-process /lib/systemd/systemd-networkd-wait-online returned an error code (1)
```

這次不是開機（`systemd-networkd-wait-online.service` 早已停用）：`apt-daily.service` /
`apt-daily-upgrade.service` 的 `ExecStartPre=-/usr/lib/apt/apt-helper wait-online` 在 apt timer 觸發時執行。
apt-helper 看到 `systemd-networkd.service` active（但它不管理任何 link，實際由 NetworkManager 管）
就直接執行 `/lib/systemd/systemd-networkd-wait-online`，**不是**經由 systemd unit。因此：

- `mask` 掉 `systemd-networkd-wait-online.service` 只解決開機側，對 apt-helper 的直接執行無效（binary 還在）。
- 每次 apt timer 仍會等 30 秒（boot -2 兩次；boot 0 的 timer 是當日 20:33、次日 06:53）。
- APT 本身沒壞：timeout 後幾秒 `update-success-stamp` 更新、0 個可升級、`dpkg --audit` 乾淨、無 reboot-required。

修法（本機 2026-12-26 14:28 已套用）：

```
/etc/systemd/system/apt-daily.service.d/10-no-wait-online.conf
/etc/systemd/system/apt-daily-upgrade.service.d/10-no-wait-online.conf
[Service]
ExecStartPre=
```

`systemctl daemon-reload`；`systemctl show apt-daily.service -p ExecStartPre` 應為空。另外本機原本只 `disable`、未 `mask`；
已補 `systemctl mask systemd-networkd-wait-online.service` 以符合 §3。

教訓：**停用一個 unit 不等於停用它的 binary。** 上游 service 若直接 exec 某個 helper，`systemctl disable/mask`
不會擋到那條路；要改的是呼叫端的 `ExecStartPre`。

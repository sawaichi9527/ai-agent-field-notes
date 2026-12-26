# Ubuntu 24.04 開機黑畫面只剩 X 游標 — session 有起來，但 mutter 不再重繪（stage update_scheduled 卡住）

**日期**：2026-12-26（UTC）
**主機**：Ubuntu 24.04.5 LTS VM（GNOME 46、gnome-shell 46.0、mutter 46.2-1ubuntu0.24.04.18、X11、kernel 7.0.0-56-generic、VMware SVGA II / vmwgfx、無 DRI3 → llvmpipe）
**範圍**：boot -2（正常）、boot -1（卡住）、boot 0（重開後正常），並回溯 boot -10..0

---

## 0. 先講結論

**卡住的是 boot -1（2026-12-26 13:47:26–13:59:41 UTC）。** 這不是 Xorg/GPU 壞掉、不是 kernel crash、也不是 OOM。日誌顯示 autologin、Xorg、gnome-shell、DING 都正常啟動，工作階段登記成功，但之後**完全沒有再重繪**，且沒有任何錯誤——這正是已知的 **mutter 競態 bug [LP #2089709](https://bugs.launchpad.net/ubuntu/+source/mutter/+bug/2089709)**（stage 的 `update_scheduled` 旗標卡住）。本機安裝的 mutter `46.2-1ubuntu0.24.04.18` 正是該 bug 頁所述未修的版本；修復 `46.2-1ubuntu0.24.04.20/.21` 當時未進 noble-updates。

**判斷依據是「缺了什麼」而不是「多了什麼錯誤」**：失敗那次的工作階段有 start、沒有 error、沒有 crash、沒有重啟；Xorg 日誌與下一次成功開機幾乎逐行相同。每次開機都有的 vmwgfx 警告（`mob memory overflow`、`No surface to present from.`、DRI3）不能解釋為何只有某一次失敗。

---

## 1. 開機對照

| Boot | 時間（UTC） | 長度 | 桌面 | 結束方式 | 結果 |
|---|---|---|---|---|---|
| **-2** | 12-26 08:00:22–13:47:11 | 5h46m | GNOME X11 | 13:47:06 GNOME `endSessionDialog`（桌面選重開機）→ logind reboot | 健康 |
| **-1** | 12-26 13:47:26–13:59:41 | 12m15s | GNOME X11 啟動成功但畫面不更新 | 13:59:12 Ctrl+Alt+F3 → tty3 → 登入 → 13:59:37 `sudo shutdown -h now` → poweroff | **卡住** |
| **0** | 12-26 14:01:52– | — | GNOME X11 | 進行中 | 正常 |

### boot -1 的關鍵時間線

```
13:47:26  kernel 開機（前一次是暖重開機：-2 結束於 13:47:11）
13:47:30  gdm-autologin：session opened；Xorg 啟動（VT 2）
13:47:33  gnome-shell[1963]: Running GNOME Shell (using mutter 46.2) as a X11 window and compositing manager
13:47:38  gnome-shell: GNOME Shell started at 13:47:34 / Registering session with GDM
13:47:38  gnome-shell: Launching DING process；DING 完成初始化
13:47:38 → 13:59:12   gnome-shell 完全沉默約 11.5 分鐘：無 crash、無 error、無重啟
13:59:12  systemd: Started getty@tty3.service（使用者按 Ctrl+Alt+F3）
13:59:30  login[2889]: session opened for user <user>（第一次密碼失敗，第二次成功）
13:59:37  sudo[3229]: <user> : TTY=tty3 ... COMMAND=/usr/sbin/shutdown -h now
13:59:41  Reached target poweroff.target
14:01:51  冷開機 → boot 0；14:02:04 GNOME Shell started → 桌面正常
```

### 排除的替代原因

- **不是 gnome-shell crash**：只有一次 `Running GNOME Shell`，沒有重啟；沒有 coredump（`coredumpctl` 不存在、`/var/crash` 空、無 systemd-coredump）；`X connection to :0 broken` 只在 13:59:37 關機時出現。
- **不是 OOM**：boot -1 無 OOM、無 oomd kill，當時記憶體充足。
- **不是 Xorg 問題**：失敗的 boot -1 與成功的 boot 0 的 Xorg 日誌幾乎完全相同（只差時間、PID、loader magic 與關機尾段）。`(EE) No surface to present from.`、`open /dev/fb0: Permission denied`、Gallium3D Xa / DRI3 警告在健康開機也都有。
- **不是暖重開機本身**：當天多次暖重開機（-8/-7/-5/-4/-3 等）桌面都正常；-6 另有一次可能的 greeter 事件（見 §3）。這是機率性競態。
- **不是單次啟動錯誤**：boot -1 啟動期警告的分類，在健康的 -2 與 0 都出現；失敗當下沒有任何獨有錯誤。

---

## 2. 根因：mutter stage 的 `update_scheduled` 旗標洩漏

對應 Launchpad **[LP #2089709](https://bugs.launchpad.net/ubuntu/+source/mutter/+bug/2089709)**「Ubuntu 24.04 sometimes logs in to a black screen if the mouse is moved during login」：

- 在 mutter 的 `handle_frame_clock_frame()` 中，一個已排程的 frame 若因 stage 尚未 realized / mapped 而被丟棄，舊版（46.x）沒有清除 `ClutterStagePrivate.update_scheduled`。
- 旗標卡在 TRUE 之後，之後所有 `clutter_stage_schedule_update()` 都變成 no-op（同時 input events 還在排隊），**stage 就不再重繪**。
- X 游標由獨立的 cursor plane 繪製，所以游標仍會動、仍顯示為 X 形；背景是 root window 的黑色。
- 因此日誌特徵是：**shell 仍存活、已註冊 GDM、無 crash、無錯誤**，但螢幕停在黑畫面。
- 上游修復：mutter commit `24083e1e`（*stage: Clear update_scheduled field when update discarded*，MR !4152），已進入 mutter 47.3 / 48.0+；noble 由 SRU 回報為 `46.2-1ubuntu0.24.04.20` / `.21`。
- 觸發條件：每次開機後的第一次登入／工作階段交接；**在登入／交接期間移動滑鼠會大幅提高機率**（這是 SRU 測試計畫的結論）。本機是 GDM 自動登入，但交接窗口仍在；使用者在黑畫面時移動游標偵測是否當機，反而更容易踩到。

### 版本狀態（2026-12-26 當時）

| 套件 | 版本 |
|---|---|
| `libmutter-14-0` / `mutter-common` | **`46.2-1ubuntu0.24.04.18`**（LP SRU 測試計畫明列未修；其重現器用 .18 得到 4/6 次黑畫面） |
| `gnome-shell` | `46.0-0ubuntu6~24.04.18` |
| `gdm3` | `46.2-1ubuntu1~24.04.11` |

- `noble-updates` 候選仍是 `.18`（LP #2089709 的修復當時未釋出）。
- `noble-proposed` 是 `.19`，其 changelog 只有 LP #2166435，**不含** LP #2089709。
- 修復版在測試 PPA **[ppa:chris-bainbridge/sru](https://launchpad.net/~chris-bainbridge/+archive/ubuntu/sru)**：`46.2-1ubuntu0.24.04.20`（2026-11-24 上傳）；`.21` 仍在 SRU 流程。
- 工作階段是 X11（`XDG_SESSION_TYPE=x11`、`/etc/gdm3/custom.conf` 有 `WaylandEnable=false`）。此 bug 影響 X11 與 Wayland，且與 GPU 驅動無關。

### 側面觀察

`gnome-shell: Can't update stage views actor unnamed [MetaWindowActorX11] is on because it needs an allocation.` 的次數（分析當下 ~14:10）：失敗的 boot -1 **0**；健康的 5h46m boot -2 **1594**；健康的 boot 0 **276**。這與「stage 從未更新」一致，但不是直接證據——失敗那次沒有開任何視窗，本來就不會出現視窗配置警告。

---

## 3. 歷史上的第二次可能發生（boot -6，GDM greeter）

2026-12-25 21:38–23:56 的 boot -6：

```
23:55:13  Stopped target gnome-session-x11@ubuntu.target；正常登出
23:55:15  gnome-shell[1838]: Shutting down GNOME Shell；Session 1 logged out
23:55:16  New session c1 of user gdm；gnome-shell[54752]: Running GNOME Shell ... X11
          （greeter shell，沒有 "GNOME Shell started"）
23:56:09  Started getty@tty3.service
23:56:15  login session opened
23:56:29  sudo reboot（tty3）
23:56:32  reboot.target
```

23:55:16 啟動的是 **GDM greeter 的 shell**（新 session c1 of user gdm），不是使用者 shell 重啟；沒有 crash、coredump、GDM kill。greeter 在 52 秒內沒完成使用者登入，然後使用者進 tty3 重開機——**可能是同類失敗（greeter 畫面不更新）的第二次發生**，但無畫面紀錄，屬假設。這支持「不只使用者 session，greeter 也可能踩到」。

---

## 4. 修法與 workaround

### 根治

```bash
# 測試 PPA（非一般用途；或等 noble-updates SRU 釋出）
sudo add-apt-repository ppa:chris-bainbridge/sru
sudo apt update
sudo apt install libmutter-14-0 mutter-common
apt policy libmutter-14-0          # 應為 46.2-1ubuntu0.24.04.20 或更新
```

然後登出／重新登入（或重開機）。官方 SRU 釋出後改用 `sudo apt upgrade` 即可。**本機當時尚未套用**，這一步留給使用者決定。

### 發生時的輕量復原（不必整台重開）

- `Super+L` 鎖定後再登入，通常桌面就回來（LP 留言）。
- 或從 tty 執行 `sudo systemctl restart gdm3`。
- 重開機也可（下一次開機贏了競態）；但這不是「修好」，只是重新擲骰。

### 降低觸發機率

開機後直到桌面出現前，盡量不要晃動滑鼠；自動登入期間尤其避免在交接窗口輸入。

---

## 5. 重現／驗證指令（唯讀）

```bash
# 開機清單與時間
journalctl --list-boots

# 失敗那次的關鍵事件
journalctl -b -1 -o short-iso --no-pager | \
  grep -E 'GNOME Shell started|Registering session|getty@tty3|login\[|COMMAND=/usr/sbin/shutdown|poweroff.target'

# 失敗期間的 warning/error（應為空）
journalctl -b -1 --since '2026-12-26 13:47:38' --until '2026-12-26 13:59:12' -p warning --no-pager

# 版本與候選
apt policy libmutter-14-0 mutter

# 失敗 vs 成功的 Xorg 日誌 diff（時間戳/PID 先去正規化）
diff <(sed -E 's/^\[[^]]*\]//' ~/.local/share/xorg/Xorg.0.log.old) \
     <(sed -E 's/^\[[^]]*\]//' ~/.local/share/xorg/Xorg.0.log)
```

驗證修復：`apt policy libmutter-14-0` 顯示 `.20`+；之後第一次登入不再黑畫面（或按 LP 重現器做 pointer storm 壓測）。

---

## 6. 可迁移的教訓

1. **X 游標活著 ≠ compositor 有在畫。** 游標在獨立 cursor plane；X 游標是 root cursor 時，要往「session 有起來但沒 present」查，而不是直接怪 GPU。
2. **失敗可以是無聲的。** 這類 bug 沒有 error、沒有 crash、沒有 coredump；要讀 session lifecycle（`Running` / `started` / `Registering`）與之後「什麼都沒發生」。
3. **每次開機都有的警告不能解釋「只有那次失敗」。** 先跨健康開機計數同一 warning，再放進因果鏈；`No surface to present from.` 和 `mob memory overflow` 就是被這個方法排除的。
4. **版本「最新」不等於「有修」。** `.18` 是當時 noble-updates 最新，卻正是未修版；要對 bug tracker / proposed / PPA 的狀態查。
5. **重開機不是根因修復。** 它只是重新擲骰；`Super+L` / `restart gdm3` 是更輕的復原，真正的修復是升級 mutter。

---

## 7. 限制

- 唯讀分析，未實際重現黑畫面（無截圖、無互動取樣）；根因是「日誌特徵 + 已知 bug + 版本狀態」的高度相符推論，而非 100% 直接證實。
- 未在本機安裝 mutter 修復版，因此沒有「升級後不再發生」的實測數據。
- boot -6 的 greeter 事件是「可能同類」的假設，無畫面紀錄。

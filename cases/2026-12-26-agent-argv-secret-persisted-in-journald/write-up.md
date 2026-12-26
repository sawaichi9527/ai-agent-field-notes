# Agent 的 `bash -c` 指令列裡放了 GitHub PAT — 它被永久寫進 journald 與 syslog

**日期**：2026-12-25/26（UTC）
**主機**：Ubuntu 24.04.5 LTS（systemd 255 / journald / rsyslog；DSH bash tool `dsh-subprocess-local`）
**範圍**：boot -5、-4、-3、-2 的 journal、`/var/log/syslog`、DSH session transcript

---

## 0. 先講結論

使用者把一組 fine-grained GitHub PAT 貼進對話，讓 agent 用它讀取 `sawaichi9527/ai-agent-field-notes` 的案例。agent 以一般的 bash tool 執行：

```bash
TOK="github_pat_<REDACTED>"; curl -s -H "Authorization: Bearer $TOK" \
  https://api.github.com/repos/.../contents/...
```

**DSH bash tool 會把完整命令字串放進 transient systemd scope 的 unit description**，systemd 啟動時把 description 寫進 journald；journald 會跨開機保留，rsyslog 再把它複製到 `/var/log/syslog`。token 也因使用者貼在對話中而進了 DSH session transcript（壓縮檔）。三者都是 secret 的副本。

**處理順序：先撤銷/輪替 token，再清日誌。** 日誌只是副本，撤銷才是根治。

---

## 1. 證據

### 1.1 journald

- `journalctl --no-pager | grep -cE 'github_pat_[A-Za-z0-9_]{10,}'` → **25 行**（排除本次稽核指令本身）。
- 分布：boot -5 **6** 行、boot -4 **3** 行、boot -3 **2** 行、boot -2 **14** 行；boot -1、0 無。
- boot -2 的時間範圍：10:35:26–13:33:17 UTC。
- 每行都是 scope 的 unit description，形如（已遮罩）：

```
systemd[1]: Started dsh-subprocess-<id>.scope - /path/to/node .../runner.js -- bash -c "TOK=\"github_pat_<REDACTED>\"; curl -s -H \"Authorization: Bearer $TOK\" ..."
```

### 1.2 `/var/log/syslog`

- 同一個 93 字元 token 出現 **25 行**；檔案權限 `syslog:adm 0640`，使用者屬於 `adm` 群組 → 可讀。
- 這代表即使 journal 被清，syslog 還有一份。

### 1.3 DSH session transcript

- 路徑形如 `~/.dsh/sessions/<project>/<session>/session.v4.jsonl.zstd`；使用者當時貼上的訊息就含 token。
- `.zstd` 是壓縮的：**直接 `grep` 看不到**（會誤判「乾淨」）；要 `zstd -dc` 後再查。

### 1.4 假的陽性

- `~/.local/share/pnpm/store/...` 有一個 `github_pat_` 命中：那是 **21 字元、含 JS 模板插值** 的測試 fixture（與真 token 不同），不是外洩。
- 搜尋時若用 `grep 'github_pat_'`，自己的命令字串也會出現在 journal（`dsh-subprocess`）與 session transcript 裡，會把計數墊高。先排除 `dsh-subprocess` 行。

### 1.5 沒有出現的地方

- `~/.bash_history` 無。
- `workspace-*` 內無。
- 本機 `.dsh` 內**未壓縮**的檔案沒有（grep 直接搜 `~/.dsh` 找不到；token 在 `.zstd` 內）。

---

## 2. 根因：command string → unit description → journald → syslog

1. DSH 的 bash tool 用 `systemd-run` 風格的 transient scope 包住每次指令；scope 的 **description 就是完整命令字串**（含 `bash -c "..."` 的引號內容）。
2. systemd 啟動 scope 時記錄：`Started <unit>.scope - <description>`；journald 將它寫入 persistent journal（`/var/log/journal`，預設保留跨開機）。
3. rsyslog forwarding 把同一行再寫入 `/var/log/syslog`。
4. 因為 token 就在 description 裡，**指令還沒執行完，它已經被記了兩份**。
5. 另外，使用者把 token 貼進 chat → session transcript 第三份；指令執行期間 `/proc/<pid>/cmdline`（`ps`）還看得到第四份（短暫）。
6. 這不是 DSH 特有；任何會把 command string 記到 job/unit/log 的 supervisor（CI runner、container runtime、`systemd-run --description`、shell wrapper）都可能有同樣行為。

---

## 3. 暴露面

| 副本 | 持久性 | 可讀者 |
|---|---|---|
| journald（persistent） | 跨開機，直到輪替/清理 | `adm` / `systemd-journal` 群組、root |
| `/var/log/syslog` | 跨開機，直到輪替 | `adm` 群組、root |
| session transcript（`.zstd`） | 直到 session 被刪 | 使用者、root |
| process argv（執行期間） | 短暫 | 同使用者、root（視 `hidepid`） |
| bash history | 若互動式 shell | 使用者、root（本次沒有） |

在單一使用者的工作站上，主要風險是「備份、支援包、log 上傳、共用 `adm` 群組」把 token 帶出機器；在共享主機上，其他 `adm` 使用者可直接讀取。

---

## 4. 處置

### 4.1 先輪替

GitHub → Settings → Developer settings → Personal access tokens → Fine-grained tokens → Revoke / Rotate。輪替後舊值失效，日誌裡的副本就變成無害字串。

### 4.2 之後不要再把 secret 放進 argv

- **檔案 / stdin / FD**：把 token 寫進 mode 600 的檔或 `/dev/shm`，用 `curl -H @<header-file>` 或 `curl --config <file>`（`-H @file` 讓 token 不進 curl 的 argv）；用完刪除。
- **git**：`credential.helper` / `GIT_ASKPASS` / netrc（權限 600），勿放 `git clone https://user:token@...`。
- **agent**：讓命令從「外部注入的環境變數」或「命令自己讀取的檔案」取得 secret；不要把 secret 寫進 `bash -c` 字串。環境變數仍可被同使用者/root 從 `/proc/<pid>/environ` 讀到，所以檔案/FD 更佳。
- **URL token**：瀏覽器 argv 裡也可能有 `?token=...`（例如 local web GUI 的一次性登入 URL）；長效 token 不應放 URL。

### 4.3 清日誌（輪替之後才做，破壞性）

- journald：`journalctl --rotate` 後針對舊 journal 檔清理（或刪除）；注意 `/var/log/journal` 是 persistent。
- syslog：`/var/log/syslog` 與其輪替檔。
- session transcript：必要時刪除/替換含 token 的該 session；或至少知道它還在。
- 先備份再清、先輪替再清；清完再稽核一次。

### 4.4 稽核（計數，不印值）

```bash
# journal（排除本次稽核自己的命令列）
journalctl --no-pager | grep -v 'dsh-subprocess' | \
  grep -cE 'github_pat_[A-Za-z0-9_]{10,}'

# syslog（含輪替）
grep -cE 'github_pat_[A-Za-z0-9_]{10,}' /var/log/syslog*

# 執行中的 argv
ps -eo pid,args | grep -iE 'token|github_pat_' | grep -v grep

# session transcript（需先解壓）
for f in ~/.dsh/sessions/*/*/session.v4.jsonl.zstd; do
  n=$(zstd -dc "$f" 2>/dev/null | grep -cE 'github_pat_[A-Za-z0-9_]{10,}')
  [ "$n" -gt 0 ] && echo "$n $f"
done
```

---

## 5. 可迁移的教訓

1. **指令列就是 log 行。** 任何會把 command string 寫進 unit description / job log / audit 的 supervisor，都會在你執行前先複製一次 secret。
2. **`argv` 在執行期可讀。** `ps` / `/proc/<pid>/cmdline`；長效 URL token 也適用。
3. **壓縮不是移除。** 對 `.zstd` 直接 `grep` 得到 0 不代表乾淨；先解壓再查。
4. **先輪替、再清日誌。** 日誌是副本；撤銷才是根治。
5. **稽核要排除自己。** 搜尋字串會出現在自己的命令列與 session transcript；先濾掉 `dsh-subprocess`，並注意測試 fixture。
6. **CI/agent runtime 也要套用。** DSH 只是這次的樣本；unit description、container `inspect`、job log 都是同類面。

---

## 6. 限制

- 未檢查備份系統 / 磁碟映像 / 其他機器的日誌副本；那些需要各自的稽核。
- 未執行日誌清理（破壞性且需先輪替）；本紀錄只列出位置與方法。
- 本次回報 push 時，token 是從 session transcript 讀入記憶體/0600 header file 使用，未再進 argv；但這不改變「該 token 已外洩、應輪替」的結論。

#!/bin/bash
# 戒烟打卡：把 smokelog-data 仓库里的每日 MD 拉进 Obsidian vault
# 幂等：只写有变化的文件；仓库不可达时静默退出（不报错）
set -u

VAULT="$HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/Obsidian Vault/personal/戒烟打卡"
REPO="gordoncheunghk/smokelog-data"
DIR="smoke"

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
mkdir -p "$VAULT"

command -v gh >/dev/null 2>&1 || { echo "gh 未安装"; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

if ! gh api "repos/$REPO/contents/$DIR" --jq '.[] | .name' > "$TMP/list" 2>"$TMP/err"; then
  if grep -q '404' "$TMP/err"; then
    : > "$TMP/list"   # 目录还不存在（还没同步过）→ 当成空列表，继续重建索引
  else
    echo "仓库读取失败：$(head -2 "$TMP/err")"
    exit 0
  fi
fi

changed=0
while IFS= read -r f; do
  case "$f" in
    smoke_*.md) ;;
    *) continue ;;
  esac
  [ "$f" = "smoke_all.md" ] && continue
  gh api "repos/$REPO/contents/$DIR/$f" --jq '.content' 2>/dev/null | base64 --decode > "$TMP/$f" 2>/dev/null || continue
  if [ -s "$TMP/$f" ] && ! cmp -s "$TMP/$f" "$VAULT/$f"; then
    cp "$TMP/$f" "$VAULT/$f"
    changed=$((changed+1))
  fi
done < "$TMP/list"

# ---- 重建索引 README ----
{
  echo "# 🚭 戒烟打卡存档"
  echo
  echo "⬆️ [personal/](../README.md)"
  echo
  echo "> App：https://gordoncheunghk.github.io/smokelog/ · 数据仓库：https://github.com/${REPO}"
  echo "> Mac 端脚本：\`~/smokelog/sync-vault.sh\`（每天自动跑，只拉有变化的文件）"
  echo
  echo "## 📄 每日记录"
  echo
  echo "| 日期 | 根数 | 承诺 | 念头 | 挺过 | 均时差 | 文件 |"
  echo "|------|------|------|------|------|--------|------|"
  days=$(ls "$VAULT"/smoke_*.md 2>/dev/null | sort -r)
  if [ -z "$days" ]; then
    echo "| — | — | — | — | — | — | （还没有存档） |"
  else
    n=0
    while IFS= read -r f; do
      [ -z "$f" ] && continue
      base=$(basename "$f")
      d=$(grep -m1 '^date:' "$f" | sed 's/^date: *//')
      sm=$(grep -m1 '^smoked:' "$f" | sed 's/^smoked: *//')
      dc=$(grep -m1 '^daily_commit:' "$f" | sed 's/^daily_commit: *//')
      cr=$(grep -m1 '^cravings:' "$f" | sed 's/^cravings: *//')
      rs=$(grep -m1 '^resisted:' "$f" | sed 's/^resisted: *//')
      ag=$(grep -m1 '^avg_gap_min:' "$f" | sed 's/^avg_gap_min: *//')
      echo "| ${d:-$base} | ${sm:-—} | ${dc:-—} | ${cr:-—} | ${rs:-—} | ${ag:-—} | [$base]($base) |"
      n=$((n+1))
      [ $n -ge 60 ] && break
    done <<< "$days"
  fi
  echo
  echo "## 📈 合计"
  echo
  total=$(ls "$VAULT"/smoke_*.md 2>/dev/null | wc -l | tr -d ' ')
  echo "- 已有存档：**${total}** 天"
  latest=$(ls "$VAULT"/smoke_*.md 2>/dev/null | sort | tail -1)
  if [ -n "$latest" ]; then
    echo "- 最近一天：$(grep -m1 '^date:' "$latest" | sed 's/^date: *//') · $(grep -m1 '^smoked:' "$latest" | sed 's/^smoked: *//') 根"
  fi
} > "$TMP/README.new"

if ! cmp -s "$TMP/README.new" "$VAULT/README.md" 2>/dev/null; then
  cp "$TMP/README.new" "$VAULT/README.md"
  changed=$((changed+1))
fi

echo "$(date '+%Y-%m-%d %H:%M') 同步完成：更新 ${changed} 个文件"

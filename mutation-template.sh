#!/usr/bin/env bash
# mutation-template.sh — 「検査が効いている」ことを、壊して確かめるための骨組み。
#
# **テストが通ったことは、検査が効いていることの証明にならない。**
# 証明は、**実装を壊したときに検査が落ちること**でしかない。
# この台本は、その1往復（壊す → 走らせる → 戻す）を安全に繰り返すためのもの。
#
# 使い方:
#   1) この台本を複製し、いちばん下の `mutations()` に自分の変異を並べる
#   2) bash mutation-template.sh              … 変異を順に当てて結果を出す
#      bash mutation-template.sh --demo       … 使い捨ての例で、台本自身が動くことを確かめる
#      bash mutation-template.sh --list       … 当てずに、変異の一覧だけを出す
#
# 環境変数:
#   MUT_ROOT      変異を当てる根（既定: git の作業ツリーの最上位）
#   MUT_PYTHON    使う python（既定: 見つかった python3）
#   MUT_ISOLATE   1 なら **git archive で隔離した複製へ当てる**（既定 1）
#
# ─────────────────────────────────────────────────────────────
# 【この台本が守っていること】どれも、実際に踏んで痛い目を見たもの。
#
# (1) **実物に当てない。** 既定で `git archive HEAD | tar -x` の複製へ当てる。
#     実物に当てると、定時実行や別のセッションと衝突する窓が開く。
#     `MUT_ISOLATE=0` で実物に当てられるが、**そのときは確認を求める**。
#
# (2) **戻すのは git ではなく、当てる前に取った複製から。**
#     `git checkout -- <file>` は**未コミットの変更まで消す**。
#     変異の前に人が書きかけていたものが、変異の後片付けで消える。
#
# (3) **戻したことを sha256 で確かめる。** 「戻したつもり」を残さない。
#
# (4) **バイトコードが戻らない問題への対策を3つとも入れる。**
#     `.pyc` の有効性は「ソースの mtime（**秒**）とサイズ」だけで決まる。
#     変異と復元が同じ秒に起き、バイト数も同じだと（例: 1文字を同じ長さの別語に替えた）、
#     **ソースを戻してもバイトコードが戻らず、変異したコードが動き続ける**。
#       - `python -B`（バイトコードを書かない）
#       - `PYTHONPYCACHEPREFIX` を**毎回作り直した空のディレクトリ**へ
#       - 復元後に `os.utime` で mtime を**先へ進める**
#     ※ macOS の python は `sys.pycache_prefix` が既定で設定されていることがあり、
#       `__pycache__` を見ても気づけない。だから3つとも要る。
#
# (5) **置換の対象がちょうど1箇所でなければ止める。** 0箇所なら変異が当たっておらず、
#     2箇所以上ならどこが効いたのか分からない。**どちらも「検出できなかった」とは別の話**なので、
#     結果を3つに分ける＝**検出できた / 検出できなかった / 変異を当てられなかった**。
#     2値にすると、当てられなかった回が「検出できた」側にも「穴」側にも紛れる。
#
# (6) **一時ファイルは実行ごとに別の名前。** 固定の名前にすると、2つ同時に走ったとき
#     結果を取り違える。
# ─────────────────────────────────────────────────────────────
set -uo pipefail

MUT_PYTHON="${MUT_PYTHON:-$(command -v python3 || echo /usr/bin/python3)}"
MUT_ISOLATE="${MUT_ISOLATE:-1}"
DEMO=0; LIST=0
for a in "$@"; do
  case "$a" in
    --demo) DEMO=1 ;;
    --list) LIST=1 ;;
    --help|-h) sed -n '2,40p' "$0"; exit 0 ;;
    *) echo "知らない引数: $a" >&2; exit 2 ;;
  esac
done

N_CAUGHT=0      # 壊したら落ちた＝検査が効いている
N_MISSED=0      # 壊しても通った＝穴
N_SKIPPED=0     # 変異そのものを当てられなかった
SUMMARY=""

TMP="$(mktemp -d "${TMPDIR:-/tmp}/mutation.XXXXXX")" || exit 2
cleanup() { [ -n "${WORK_OWNED:-}" ] && rm -rf "$WORK_OWNED"; rm -rf "$TMP"; }
trap cleanup EXIT

# ---------------------------------------------------------------- 根を決める

setup_root() {
  if [ "$DEMO" = 1 ]; then
    ROOT="$TMP/demo"; mkdir -p "$ROOT"
    write_demo_files
    echo "根: 使い捨ての例（${ROOT}）"
    return
  fi
  local top; top="$(git rev-parse --show-toplevel 2>/dev/null)"
  if [ -z "$top" ]; then
    echo "!! git の作業ツリーの中で実行してください（--demo なら不要）" >&2; exit 2
  fi
  if [ "$MUT_ISOLATE" = 1 ]; then
    ROOT="$TMP/iso"; mkdir -p "$ROOT"
    ( cd "$top" && git archive HEAD ) | tar -x -C "$ROOT" || {
      echo "!! git archive に失敗しました（HEAD がコミットされていますか）" >&2; exit 2; }
    echo "根: 隔離した複製（$ROOT ← $top の HEAD）"
    echo "   **未コミットの変更は複製に入っていません。**変異を当てたいものは先にコミットしてください"
  else
    ROOT="${MUT_ROOT:-$top}"
    echo "根: **実物**（${ROOT}）"
    if [ -t 0 ]; then
      printf '実物に変異を当てます。定時実行や別のセッションと衝突しますか？ 続けるなら yes: '
      read -r ans; [ "$ans" = "yes" ] || { echo "やめました"; exit 1; }
    else
      echo "!! 端末ではないので、実物への変異は実行しません（fail-close）" >&2; exit 1
    fi
  fi
}

# ---------------------------------------------------------------- 1回ぶん

# run_mutation <名前> <ROOT からの相対パス> <置換前> <置換後> <テストのコマンド>
run_mutation() {
  local name="$1" rel="$2" from="$3" to="$4" testcmd="$5"
  local file="$ROOT/$rel"
  echo "──────────────────────────────────────────────"
  echo "[$name] $rel"

  if [ "$LIST" = 1 ]; then echo "  （一覧のみ・当てていません）"; return; fi
  if [ ! -f "$file" ]; then
    echo "  ⏭  変異を当てられなかった: そのファイルが無い"
    N_SKIPPED=$((N_SKIPPED+1)); SUMMARY="$SUMMARY\n  ⏭ ${name}（ファイルが無い）"; return
  fi

  # (2) 戻す先を、当てる前に**バイト単位で**取っておく（git ではなく複製から戻す）
  local backup="$TMP/backup.$$.$N_CAUGHT$N_MISSED$N_SKIPPED"
  cp -p "$file" "$backup"
  local sha_before; sha_before="$(shasum -a 256 "$file" | awk '{print $1}')"

  # (5) ちょうど1箇所でなければ当てない
  "$MUT_PYTHON" - "$file" "$from" "$to" <<'PYEOF'
import sys
path, frm, to = sys.argv[1], sys.argv[2], sys.argv[3]
src = open(path, encoding="utf-8").read()
n = src.count(frm)
if n != 1:
    print("  置換の対象が %d 箇所（1箇所でなければ、どこが効いたか分からない）" % n)
    sys.exit(3)
open(path, "w", encoding="utf-8").write(src.replace(frm, to))
PYEOF
  if [ $? -ne 0 ]; then
    echo "  ⏭  変異を当てられなかった"
    N_SKIPPED=$((N_SKIPPED+1)); SUMMARY="$SUMMARY\n  ⏭ ${name}（当てられなかった）"
    rm -f "$backup"; return
  fi

  # (4) バイトコードを毎回使い捨てにする ＋ (6) 出力先も実行ごとに別名
  local cache out rc
  cache="$(mktemp -d "$TMP/pycache.XXXXXX")"
  out="$(mktemp "$TMP/out.XXXXXX")"
  ( cd "$ROOT" && PYTHONPYCACHEPREFIX="$cache" PYTHONDONTWRITEBYTECODE=1 \
      bash -c "$testcmd" ) >"$out" 2>&1
  rc=$?
  rm -rf "$cache"

  # (2)(3) 戻して、戻ったことを確かめる ＋ (4) mtime を先へ進める
  cp -p "$backup" "$file"; rm -f "$backup"
  local sha_after; sha_after="$(shasum -a 256 "$file" | awk '{print $1}')"
  "$MUT_PYTHON" -c "import os,sys,time; t=time.time()+2; os.utime(sys.argv[1],(t,t))" "$file"
  if [ "$sha_before" != "$sha_after" ]; then
    echo "  !! 戻せていません（sha256 が一致しない）。手で確かめてください: $rel"
    N_SKIPPED=$((N_SKIPPED+1)); SUMMARY="$SUMMARY\n  !! ${name}（戻せていない）"; return
  fi

  if [ $rc -ne 0 ]; then
    echo "  ✅ 壊したら落ちた（この変異は検出できている）: $(tail -1 "$out" | cut -c1-90)"
    N_CAUGHT=$((N_CAUGHT+1)); SUMMARY="$SUMMARY\n  ✅ $name"
  else
    echo "  ❌ 壊しても通った（**この変異を検出できていない＝穴**）"
    N_MISSED=$((N_MISSED+1)); SUMMARY="$SUMMARY\n  ❌ $name ← 穴"
  fi
}

# ---------------------------------------------------------------- 使い捨ての例

write_demo_files() {
  cat > "$ROOT/calc.py" <<'PYEOF'
def clamp(x, lo, hi):
    """lo と hi のあいだに丸める。"""
    if x < lo:
        return lo
    if x > hi:
        return hi
    return x
PYEOF
  # わざと**片側しか見ていない**検査を置く。下の M2 がこれを暴く
  cat > "$ROOT/test_calc.py" <<'PYEOF'
from calc import clamp

def test_lower():
    assert clamp(-5, 0, 10) == 0

def test_inside():
    assert clamp(3, 0, 10) == 3
PYEOF
}

# ---------------------------------------------------------------- 変異の一覧
#
# **ここだけを書き替えて使う。**上の骨組みには手を入れない。
#   run_mutation "名前" "根からの相対パス" '置換前' '置換後' "テストのコマンド"
# 置換前は**ちょうど1箇所に当たる**文字列にすること（複数行でよい）。

mutations() {
  if [ "$DEMO" = 1 ]; then
    local T="$MUT_PYTHON -m pytest -q test_calc.py"
    # M1: 下限の丸めを壊す → test_lower が落ちるはず（＝検査が効いている）
    run_mutation "M1 下限を丸めない" calc.py \
'    if x < lo:
        return lo' \
'    if False:
        return lo' \
"$T"
    # M2: 上限の丸めを壊す → **落ちないはず**（上限を見る検査が無い＝穴）
    run_mutation "M2 上限を丸めない" calc.py \
'    if x > hi:
        return hi' \
'    if False:
        return hi' \
"$T"
    # M3: 存在しない文字列 → 当てられない（**穴とは別に数える**）
    run_mutation "M3 当たらない置換" calc.py \
'このような行はファイルに無い' 'x' "$T"
    return
  fi

  # ↓↓↓ ここから下を、自分の変異に書き替える ↓↓↓
  echo '変異が1つも書かれていません。この台本の mutations() を編集するか、--demo を試してください。'
  # 例:
  # local T="python3 -m pytest -q tests/test_foo.py"
  # run_mutation "M1 fail-close を外す" src/foo.py \
  #   'if not ok:
  #      raise RuntimeError' \
  #   'if False:
  #      raise RuntimeError' \
  #   "$T"
}

# ---------------------------------------------------------------- 実行

setup_root
mutations
echo "──────────────────────────────────────────────"
if [ "$LIST" = 1 ]; then exit 0; fi
printf '%b\n' "結果:$SUMMARY"
echo "検出できた $N_CAUGHT 件 ／ **検出できなかった（穴）$N_MISSED 件** ／ 変異を当てられなかった $N_SKIPPED 件"
echo "※ 「当てられなかった」を穴に数えていません。混ぜると、書き間違えた変異が穴に見えます"
# 穴が0件でも、**当てられなかったものが在れば緑にしない**（fail-close）
[ "$N_MISSED" -eq 0 ] && [ "$N_SKIPPED" -eq 0 ]

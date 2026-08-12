#!/bin/bash
# preflight.sh — コミット前チェックを1コマンドにまとめる（2026-08-01 新設 / 2026-08-02 5検査へ整理）
#
# 【なぜ要るか】この作業ツリーは複数タブで共有されており、index も共有される。
# 2026-08-01 だけで3回、別タブの変更が自分のコミットに混ざる事故が起きた
# （CLAUDE.md「複数タブが同一作業ツリーで動く」／CURRENT.md §24）。
# 毎回 git status → git add → git diff --cached と手で追う代わりに、ここで一度に見る。
#
# 【読み取りのみ】このスクリプトは何も変更しない。git add / commit / stash / checkout / restore を
# 1つも実行しない。preflight が index を触ったら本末転倒なので、ここは守ること。
#
# 【fail-close】判定できなかった検査は緑にせず「不明」にし、終了コードを非0にする。
# 「情報が無ければ素通り」は、止めたい相手だけが素通りする（CLAUDE.md「設計上の既定」）。
#
# 使い方:
#   tools/preflight.sh <これからコミットするパス> [パス...]
#
# 終了コード: 0=5検査すべて緑 / 1=赤または不明がある（コミットしないこと）
#
# 【検査の番号と、旧来の a)〜f) の対応】
#   検査1 = a) 他タブの pytest
#   検査2 = b) 進行中のマージ
#   検査3 = c) 指定パス以外のステージ ＋ d) 本番データの混入
#   検査4 = e) ブランチと main との差
#   検査5 = f) 未コミットの内訳
# 過去の記録（handoff_2026-08-01.md §34）は a)/c)/d) の記号で書かれているので、記号も残す。

set -u

if [ -t 1 ]; then
  RED=$'\033[31m'; YEL=$'\033[33m'; GRN=$'\033[32m'; DIM=$'\033[2m'; OFF=$'\033[0m'
else
  RED=''; YEL=''; GRN=''; DIM=''; OFF=''
fi

PROBLEM=0
# ST[n] は検査nの結果。色に頼らず [OK]/[NG]/[??] の文字でも読めるようにする
# （端末以外へリダイレクトしたときやテストから読むときに、色だけだと判定できない）。
ST[1]='??'; ST[2]='??'; ST[3]='??'; ST[4]='??'; ST[5]='??'

note() { printf '  %s\n' "$*"; }
ok()      { ST[$1]='OK'; printf '  %s[OK]%s %s\n' "$GRN" "$OFF" "$2"; }
bad()     { ST[$1]='NG'; PROBLEM=1; printf '  %s[NG]%s %s\n' "$RED" "$OFF" "$2"; }
unknown() { ST[$1]='??'; PROBLEM=1; printf '  %s[??]%s %s（判定できないので緑にしない）\n' "$YEL" "$OFF" "$2"; }

TOP=$(git rev-parse --show-toplevel 2>/dev/null) || TOP=''
[ -n "$TOP" ] || { echo "gitリポジトリの中で実行すること"; exit 1; }
cd "$TOP" || exit 1

# 本番データの判定（唯一の定義点）。検査3(d) と 検査5 の両方がこれを使う。
# state/ logs/ backups/ 配下、screening_results.json、末尾 .prev の生成物退避。
PROD_RE='^(state/|logs/|backups/)|(^|/)screening_results\.json$|\.prev$'
is_prod() { printf '%s\n' "$1" | grep -Eq "$PROD_RE"; }

echo "=============================================="
echo " preflight（読み取りのみ・$(date '+%Y-%m-%d %H:%M:%S')）"
echo "=============================================="

# ---- 検査1 = a) 他タブで pytest が走っていないか ------------------------------
echo
echo "検査1 / a) 他タブの pytest"
# 【2026-08-01 修正】作った当日に**偽陽性**が出た。旧実装は
#   pgrep -fl "pytest" | grep -v "preflight"
# で、コマンド行に文字列 "pytest" を**含むだけ**のプロセスを拾っていた。
# 実測: この検査自身のパイプライン（`sed -n /a) 他タブの pytest/...` など）が引っかかり、
# 6件と表示されたが実体は0件だった。grep -v preflight では自分のパイプラインを除けない。
#
# 直し方: 「pytest を**起動している**プロセス」だけに絞り、自分の系統を pid/ppid で外す。
#   - python -m pytest / py.test / パスの末尾が pytest の実行形 だけをコマンド行の形で判定
#   - $$（このスクリプト）自身と、その子（ps の ppid が $$）を除外
#     ＝ここで起動する ps・grep・awk が自分を拾うことが構造的に無くなる
#
# 【2026-08-02 修正・偽陽性2件目】上の pid/ppid だけでは**呼び出し側のシェル**を除けない。
# 実例: `tools/preflight.sh … ; python3 -B -m pytest …` と1行に並べて実行すると、
# その zsh の**コマンド行そのもの**に文字列 `python3 -B -m pytest` が含まれ、
# しかも zsh は preflight の親なので pid≠$$・ppid≠$$ をすり抜けて [NG] になる（実体は0件）。
#
# **除外の規則は文字列ではなく親子関係で決める＝preflight 自身の「祖先」を除外する。**
#   - 「コマンド行に pytest という文字列を含むシェルを除く」は**採らない**。
#     本物の pytest をシェル経由で起動した場合に**見逃す側へ倒れる**ため
#   - 祖先は、いま読んでいるプロセス一覧の pid→ppid を辿って作る（差し替え口の下でも同じ経路）
#   - 他タブのシェルは自分の祖先ではないので、**そのシェルも、その先の本物の pytest も残る**
# **新しい閾値は0件**（辿るのは親子関係だけで、時間も件数も使わない）。
# 危険側（偽陰性）に倒れていないことは、実際に pytest 相当のプロセスを走らせて
# 検出できることで担保する（0件と出る側だけを確かめても「見落としていない」証拠にならない）。
#
# 【MM_PREFLIGHT_PS_FILE】テスト用の差し替え口。差し替えるのは**この検査が読む入力**（プロセス一覧）
# だけで、絞り込みの正規表現と自己除外は本物を通す（tests/test_alerts_dry_run.py の案Aと同じ流儀）。
# 差し替えが効いている間は必ずその旨を印字する＝本番で黙って盲目にならない。
#
# 【2026-08-02 限定】差し替えが効くのは **PYTEST_CURRENT_TEST が同時に立っているときだけ**。
# pytest はテスト関数の実行中にこの変数を立て、subprocess へ継承される（実測）。
# これを条件に足すことで、本番で MM_PREFLIGHT_PS_FILE が誤って設定されていても
# **差し替えは無視され、本物の ps を見る**＝検査1が盲目になる経路が塞がる。
# 無視したことも黙らずに印字する（設定した人が気づけるように）。
PS_SRC='ps'
if [ -n "${MM_PREFLIGHT_PS_FILE:-}" ] && [ -n "${PYTEST_CURRENT_TEST:-}" ]; then
  note "${DIM}[テスト差し替え] プロセス一覧を ${MM_PREFLIGHT_PS_FILE} から読む${OFF}"
  PS_SRC='file'
  PSOUT=$(cat "$MM_PREFLIGHT_PS_FILE" 2>/dev/null) || PS_SRC='fail'
else
  if [ -n "${MM_PREFLIGHT_PS_FILE:-}" ]; then
    note "${YEL}[差し替えを無視] MM_PREFLIGHT_PS_FILE は設定されているが PYTEST_CURRENT_TEST が無い。本物の ps を見る${OFF}"
  fi
  PSOUT=$(ps -eo pid=,ppid=,command= 2>/dev/null) || PS_SRC='fail'
fi
if [ "$PS_SRC" = 'fail' ]; then
  unknown 1 "プロセス一覧を取得できなかった"
else
  # 【2026-08-02 修正・2件】旧式は
  #   [^ ]*python[0-9.]* +-m +pytest
  # で、次の2つを取りこぼしていた（どちらも fail-open）。
  #  (1) python と -m の間のオプション。`python3 -B -m pytest` が素通りする。
  #      CLAUDE.md は変異テストに `python3 -B` を課しているので、いちばん踏みやすい形だった。
  #  (2) **実プロセスの名前**。この環境の python3 は ps に
  #      `…/Python.app/Contents/MacOS/Python -B -m pytest …` と出る＝**P が大文字で数字が付かない**。
  #      小文字 python 固定では実プロセスに当たらず、当たっていたのは
  #      「python3 -m pytest …」という文字列を含む**シェルの command 行**のほうだった【実測】。
  # よって「pytest を起動している形」を、実行ファイル名の大小と経路の違いに耐える形で書く。
  # 祖先の集合（自分自身を含む）。同じ一覧の pid→ppid を辿るだけで、時間も件数も使わない。
  # 循環と自己参照は「既に入れた pid に戻ったら止める」で防ぐ（回数の上限は置かない）。
  ANC=$(printf '%s\n' "$PSOUT" | awk -v me="$$" '
      { parent[$1] = $2 }
      END {
        cur = me
        while (cur != "" && !(cur in seen)) {
          seen[cur] = 1
          out = out "," cur
          cur = (cur in parent) ? parent[cur] : ""
        }
        print out ","
      }')
  PYT=$(printf '%s\n' "$PSOUT" \
        | grep -E '(^| )[^ ]*[Pp]ython[0-9.]*( +-[^ ]+)* +-m +pytest( |$)|(^| )[^ ]*/pytest( |$)|(^| )py\.test( |$)' \
        | awk -v me="$$" -v anc="$ANC" '
            index(anc, "," $1 ",") == 0 && $2 != me')
  if [ -n "$PYT" ]; then
    bad 1 "**pytest が走っている。測り直しの結果が混ざる。終わるまで待つこと**"
    printf '%s\n' "$PYT" | sed 's/^/     /'
  else
    ok 1 "走っていない（0件）"
  fi
fi

# ---- 検査2 = b) 進行中のマージ ------------------------------------------------
echo
echo "検査2 / b) 進行中の操作（.git/MERGE_HEAD）"
# .git を直書きしない: worktree では .git は「gitdir: …」と書かれた**ファイル**なので、
# .git/MERGE_HEAD は存在し得ず、マージ中を見落とす（fail-open）。git に訊く。
GITDIR=$(git rev-parse --git-dir 2>/dev/null) || GITDIR=''
if [ -z "$GITDIR" ]; then
  unknown 2 "git ディレクトリの場所を特定できなかった"
elif [ -e "$GITDIR/MERGE_HEAD" ]; then
  bad 2 "**MERGE_HEAD あり＝別タブがマージ中。コミットするとその途中経過を巻き込む**"
  note "マージ元: $(git log -1 --format='%h %s' "$(cat "$GITDIR/MERGE_HEAD")" 2>/dev/null)"
  U=$(git diff --name-only --diff-filter=U)
  [ -n "$U" ] && { note "未解決:"; printf '%s\n' "$U" | sed 's/^/     /'; }
elif [ -e "$GITDIR/rebase-merge" ] || [ -e "$GITDIR/rebase-apply" ]; then
  bad 2 "**rebase 進行中**"
else
  ok 2 "なし（MERGE_HEAD・rebase とも 0件）"
fi

# ---- 検査3 = c) 指定パス以外のステージ ＋ d) 本番データの混入 -------------------
echo
echo "検査3 / c) 指定パス以外のステージ ・ d) 本番データの混入"
if ! STAGED=$(git diff --cached --name-only 2>/dev/null); then
  unknown 3 "ステージの内容を取得できなかった"
elif [ "$#" -eq 0 ]; then
  # fail-close: 照合するパスが分からない＝検査3が成立していない。緑にはしない。
  unknown 3 "コミットするパスが渡されていないので c) を照合できない"
  note "使い方: tools/preflight.sh <コミットするパス...>"
  if [ -n "$STAGED" ]; then
    note "参考: いまステージされているもの $(printf '%s\n' "$STAGED" | grep -c .) 件"
    printf '%s\n' "$STAGED" | sed 's/^/     /'
  else
    note "参考: ステージは空（0件）"
  fi
else
  # 空白を含むパス（実例: `SaveFile (1).csv`）で壊れないよう行単位で読む。
  UNEXPECTED=''; PRODSTAGED=''; N_STAGED=0
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    N_STAGED=$((N_STAGED+1))
    hit=''
    for want in "$@"; do
      case "$f" in
        "$want") hit=1 ;;            # 完全一致
        "${want%/}"/*) hit=1 ;;      # ディレクトリ指定
      esac
    done
    [ -z "$hit" ] && UNEXPECTED="$UNEXPECTED$f"$'\n'
    is_prod "$f" && PRODSTAGED="$PRODSTAGED$f"$'\n'
  done <<EOF
$STAGED
EOF

  C3=0
  if [ -n "$UNEXPECTED" ]; then
    bad 3 "c) **渡していないものがステージされている（別タブの可能性）**"
    printf '%s' "$UNEXPECTED" | sed 's/^/     /'
    C3=1
  else
    note "${GRN}[OK]${OFF} c) ステージは指定どおり（${N_STAGED} 件）"
  fi
  if [ -n "$PRODSTAGED" ]; then
    bad 3 "d) **本番データがステージに入っている（state/ logs/ backups/ screening_results.json *.prev）**"
    printf '%s' "$PRODSTAGED" | sed 's/^/     /'
    C3=1
  else
    note "${GRN}[OK]${OFF} d) 本番データの混入なし（0件）"
  fi
  [ "$C3" -eq 0 ] && ok 3 "c) d) とも問題なし"
fi

# ---- 検査4 = e) ブランチと main との差 -----------------------------------------
echo
echo "検査4 / e) ブランチと main との差"
BR=$(git branch --show-current 2>/dev/null) || BR=''
note "ブランチ: ${BR:-（detached HEAD）}"
note "HEAD    : $(git log -1 --format='%h %s' 2>/dev/null)"
if [ -z "$BR" ]; then
  bad 4 "**detached HEAD。ここでコミットするとどのブランチにも乗らない**"
elif ! git rev-parse --verify -q refs/heads/main >/dev/null 2>&1; then
  unknown 4 "refs/heads/main が無いので main との差を出せない"
elif ! LR=$(git rev-list --left-right --count main...HEAD 2>/dev/null); then
  unknown 4 "main との差を計算できなかった"
else
  BEHIND=$(printf '%s\n' "$LR" | awk '{print $1}')
  AHEAD=$(printf '%s\n' "$LR" | awk '{print $2}')
  note "main との差: ${AHEAD} コミット進んでいる / ${BEHIND} コミット遅れている"
  if [ "$BR" = 'main' ]; then
    ok 4 "main にいる（進み ${AHEAD} / 遅れ ${BEHIND}）"
  else
    ok 4 "ブランチ ${BR}（進み ${AHEAD} / 遅れ ${BEHIND}）"
  fi
fi

# ---- 検査5 = f) 未コミットの内訳 -----------------------------------------------
echo
echo "検査5 / f) 未コミットの内訳"
if ! PORCELAIN=$(git status --porcelain 2>/dev/null); then
  unknown 5 "作業ツリーの状態を取得できなかった"
else
  N_CODE=0; N_PROD=0; N_UNTRACKED=0
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    st=${line:0:2}; path=${line:3}
    path=${path#\"}; path=${path%\"}
    if [ "$st" = '??' ]; then
      N_UNTRACKED=$((N_UNTRACKED+1))
    elif is_prod "$path"; then
      N_PROD=$((N_PROD+1))
    else
      N_CODE=$((N_CODE+1))
    fi
  done <<EOF
$PORCELAIN
EOF
  note "コード・文書（追跡下）: ${N_CODE} 件"
  note "本番データ            : ${N_PROD} 件${DIM}（触らない・ステージしない）${OFF}"
  note "未追跡                : ${N_UNTRACKED} 件"
  ok 5 "内訳を出した（コード ${N_CODE} / 本番データ ${N_PROD} / 未追跡 ${N_UNTRACKED}）"
fi

# ---- 判定 --------------------------------------------------------------------
echo
echo "=============================================="
echo " 検査の結果（[NG] と [??] はコミットしない理由）"
printf '   検査1 他タブの pytest        [%s]\n' "${ST[1]}"
printf '   検査2 進行中のマージ         [%s]\n' "${ST[2]}"
printf '   検査3 ステージの中身         [%s]\n' "${ST[3]}"
printf '   検査4 ブランチと main との差 [%s]\n' "${ST[4]}"
printf '   検査5 未コミットの内訳       [%s]\n' "${ST[5]}"
echo "=============================================="
if [ "$PROBLEM" -eq 0 ]; then
  printf ' %s[OK] 5検査すべて緑。コミットしてよい%s\n' "$GRN" "$OFF"
else
  printf ' %s[NG] 赤または不明がある。**コミットしないこと**%s\n' "$RED" "$OFF"
fi
echo "=============================================="
exit "$PROBLEM"

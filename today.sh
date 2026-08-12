#!/usr/bin/env bash
# その日の各タブの報告を1本に束ね、~/Desktop/today.md に書き出して開く。
#
# **元は docs/chat_rules.md の「各タブの報告の回収の形」に書いてあった1行**
# （2026-08-08 に道具化。以後はこのファイルが唯一の定義点で、作法の側は全文を持たない）。
# 先頭行に束ねた時刻と件数を出すのは、名前が毎回同じ today.md だと束ね直したかが
# 見た目で分からないため（8/8 に古い today.md を2回渡す事故が起きた）。
#
# 【★NEW（2026-08-08 追加 / 2026-08-09 判定を差し替え）】
# 見出しの先頭に `★NEW ` を付け、先頭行に「未読 N件」を出す。88件の束ねの中の4件を
# 読み落とす事故が同じ日に3回起きたため、**どれをまだ読んでいないかを目で分かる形にする**
# のが目的。見出しの形（`===== パス =====`）は変えていない。
#
# 【判定は「読んだ印」で行う（2026-08-09 変更）】★NEW が付くのは
# **~/Desktop/reports/.read にファイル名が無いもの**。時刻では判定しない。
#   理由（1行）: 時刻で判定すると**誰も読んでいなくても、次に束ねただけで ★NEW が消える**。
#   実際 8/8 に「★NEW を読まずに返信して落とした」が少なくとも5回起きており、
#   **消える条件が「読んだ」ではなく「時間が経った」だった**ことがその形。
#   `.read` は**人が明示した事実**、時刻は**機械の推定**なので、事実の側を採る。
#   `.today_last` は**残すが ★NEW の判定には使わない**（打ち直しても ★NEW が変わらない
#   ことの確認に要る＝下の隔離テスト。消すのは別の判断なので、この回ではしない）。
#
# 【読んだ印の付け方】`today --read <ファイル名…>` で `.read` へ**追記**する。
#   - 受け取るのは**ファイル名だけ**（パスを渡されても basename にする）
#   - **追記のみ**。消す経路は作らない（「読んだ」を取り消す操作は事故の側へ倒れる）
#   - 同じ名前は二重に書かない
#   - **reports/ に無い名前は受け取らない**（打ち間違いで「読んだ」ことにしない＝fail-close）
#
# 【印が読めないときは全件を未読にする】`.read` が無い初回・読めないときは、
# **全件に ★NEW を付ける**。落とすより多めに出す側へ倒す——★NEW が多いのは
# 読めば済むが、付かなかったものは**読まれずに落ちる**（それが上の事故の形）。
#
# 【記録する時刻は「束ね始めた時刻」】束ね終わりではなく**開始時刻**を残す。
#
# 元の報告 ~/Desktop/reports/*.md は消さない。何度でも打ち直してよい。
#
# 【日付の引数（2026-08-09 追加）】`today 20260808` のように YYYYMMDD を1つ渡すと、
# その日ぶんを束ねる。引数が無ければ当日。**日付をまたぐと当日ぶんが 0 件になり、
# 前日の全件が「対象外」へ落ちる**（2026-08-09 00:06 に実測。137件が対象外に出た）。
# 日付を渡した回は **記録（STAMP）を更新しない**——過去日の打ち直しで「いま束ねた」ことに
# すると、次の当日の回の ★NEW が消える＝**読み落としの側へ倒れる**（上の事故と同じ形）。
#
# 【対象外の出し方（2026-08-09 変更）】区画は**束ねた本体より後ろ**に置く。
# 00:06 の回で 137行の一覧が ★NEW より前に入り、読む側が ★NEW に着く前に止まった。
# 名前を出すのは SKIP_NAME_MAX 件以下のときだけで、超えたら件数だけにする。
set -u

# ---- 自分の呼び出し方（別名 `today` に依存しない）2026-08-12 追加 ------------------
# 【なぜ】`today` は**対話シェルの別名**なので、非対話シェル（スクリプト・`bash -c`・
# Claude Code の `!`）では **`command not found`** になる。**打ったのに1件も付かない**が
# 実際に起きた（2026-08-11・`.read` に0件）。help や案内に `today …` と出していると、
# **そのまま貼った人が同じ穴に落ちる**。
# 【どうする】案内に出す打ち方は**すべて `bash <このファイルの絶対パス> …` に統一する**。
# `$0` や `basename` ではなく `BASH_SOURCE` から**絶対パスに直して**持つ＝
# `bash tools/today.sh` のように相対で呼ばれた回でも、**そのまま貼れる行**になる。
SELF_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/$(basename "${BASH_SOURCE[0]}")"
SELF_CMD="bash ${SELF_PATH}"

usage() {
  # **`--read-all` はここに出さない**（v67）。help から外すと決めたもので、
  # 打てば動くが確認を求める。**消してはいない**ことは、その分岐のコメントに書いてある。
  # 【打ち方は別名ではなくフルパスで出す】上の SELF_CMD の注記を見よ。
  echo "usage: ${SELF_CMD}                       … 未読の要点を出し、**出したものにだけ**読んだ印を付ける（既定）" >&2
  echo "       ${SELF_CMD} --full [YYYYMMDD]     … 全文の束ねを作って開く（v67 まではこれが引数なしだった）" >&2
  echo "       ${SELF_CMD} --brief [--mark] [YYYYMMDD] … 要点を標準出力へ（--mark で印。日付を渡すと過去日ぶん）" >&2
  echo "       ${SELF_CMD} --count [YYYYMMDD]    … 未読の件数を1行だけ出す（.read も today.md も触らない）" >&2
  echo "       ${SELF_CMD} --last [N]            … 読んだ印に関係なく直近N件の要点（既定10・印は付けない・日をまたぐ）" >&2
  echo "       ${SELF_CMD} --read <ファイル名…>   … 指定した報告に読んだ印を付ける（束ねない）" >&2
  echo "       ${SELF_CMD} --unread N            … 当日の直近N件の**読んだ印を外す**（N は必須・台帳は退避する）" >&2
  echo "       ${SELF_CMD} <YYYYMMDD>            … 過去日ぶんの全文の束ね（--full <日付> と同じ）" >&2
  echo "" >&2
  echo "  既読にしたものを読み直すには --last N（印を見ないし付けない）。" >&2
  echo "  間違って付いた印は --unread N で外せます（当日ぶん・台帳は退避します）。" >&2
  # 【バッククォートは必ず退避する】二重引用符の中の ` は**コマンド置換**になる。
  # 退避しないと `today: command not found` が出て、**本文からその語が消える**（2026-08-12 に実測）。
  echo "  **\`today\` は対話シェルの別名なので、貼り付けや自動実行では使わないこと**（上の形で打つ）。" >&2
  exit 2
}

# 書き出し先は2つ。**同じ名前を使わない**（2026-08-11）。
#   OUT_BRIEF … 引数なし（既定）＝未読の要点。**人がいちばん見るものを today.md にする**
#   OUT_FULL  … --full ＝全文の束ね。**v67 まではこちらが today.md だった**ので名前を変えた
# **1つの名前を2つの中身で使い回さない**＝後から開いた人が、
# どちらの中身を見ているのか**ファイル名からは判別できなくなる**（中身を読むまで分からない）。
# 既定のほうを today.md に残したのは、**打つ語が today の1語になった**ため
# （`today` と打って `today.md` が出来る、が一番ずれない）。
OUT_BRIEF="$HOME/Desktop/today.md"
OUT_FULL="$HOME/Desktop/today_full.md"
OUT="$OUT_FULL"
STAMP="$HOME/Desktop/.today_last"          # 前回束ね始めた時刻（エポック秒）を1行だけ持つ
NOW="$(date +%s)"
REPORTS="$HOME/Desktop/reports"
READ_FILE="$REPORTS/.read"                 # 読み終えた報告のファイル名を1行ずつ
                                           # （付けるのは追記だけ。外すのは --unread N のみ＝退避してから書き換える）

# ---- 欄の定義の出どころ（唯一の定義点は CLAUDE.md 側）--------------------------
# 【欄の名前はここに1つも書き写さない】collect_reports.sh:130 と同じ理由＝写すと2箇所になり、
# 片方だけ直る。CLAUDE.md の `## 報告の型` の「あわせて必ず出すもの」から毎回読む。
# 読めなかったときは **検査だけを飛ばして本体は続ける**（沈黙を0件と読ませない）。
CLAUDE_MD="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)/CLAUDE.md"

# 報告のパスを標準入力（1行1パス）で受け、$1 のモードで出す。
#   check … 欄の欠けだけを出す（collect_reports.sh:129-205 と同じ抽出・同じ緩い判定）
#   brief … 各報告について「ファイル名・タブ番号・時刻」＋**欄の節だけ**を出す
# **2つのモードで欄の抽出を共有する**（別々に書くと、片方だけ CLAUDE.md の変更に追随する）。
report_fields_py() {
  # **`python3 - <<'PY'` と書いてはいけない。** それだと標準入力がヒアドキュメント（＝
  # プログラム本文）に食われ、パイプで渡したパスの一覧が届かず、**常に0件で緑になる**。
  # 実測: 最初にその形で書いたところ、未読5件のはずが「未読 0件の要点」「欄の欠けなし（0件）」
  # と出た（2026-08-10・隔離した複製）。collect_reports.sh が `python3 -c '<本文>'` を
  # 使っているのは同じ理由。ここでは本文を一時ファイルへ落として標準入力を空けておく。
  _fields_prog="$(mktemp "${TMPDIR:-/tmp}/today_fields.XXXXXX")" || return 2
  cat > "$_fields_prog" <<'PY'
import os
import re
import sys

MODE = sys.argv[2]
SECTION_MAX_LINES = 12      # 1つの節から出す最大行数（長い節は末尾を畳む）
HEAD_LINES = 5              # 節が1つも無い報告で、代わりに出す先頭の行数
LEAD_SCAN_LINES = 15        # 「書き込み／課金」の行を探す範囲（先頭から何行目まで）
LEAD_MAX_LINES = 2          # そのうち出す最大件数（本文まで引きずらないため）
# 1報告から並べる見出しの上限（2026-08-12 追加・タブ5の案3）。
# **超えたら「ここで畳んだ」と明記する**＝黙って切ると、**目次が全部だと読まれる**。
# 20 にしたのは、この日の報告の見出し数が最大 18 だったため（実測。畳みは起きないが、
# 長い報告が来たときに**畳んだことが見える**形にしておく）。変えるならここ1箇所。
HEADINGS_MAX = 20


def fail(why):
    print("欄の欠けの検査: **欄の定義を読めなかった**（" + why + "）。"
          "検査だけを飛ばしました（本体は続けています）。**0件ではありません**")
    raise SystemExit(0)


paths = [p for p in sys.stdin.read().splitlines() if p.strip()]
try:
    src = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError as e:
    fail(type(e).__name__ + ": " + sys.argv[1])

# CLAUDE.md の「報告の型」の節だけを見る。節が動いたら読めない扱いにする（推測しない）。
head = [i for i, l in enumerate(src) if l.startswith("## ") and "報告の型" in l]
if not head:
    fail("CLAUDE.md に「報告の型」の節が無い")
s = head[0]
e = next((i for i in range(s + 1, len(src)) if src[i].startswith("## ")), len(src))

# must＝「あわせて必ず出すもの」の欄だけ。**4区分（【…】）は抽出もしない**
# （collect_reports.sh が 18cd061 で「4区分を機械で見るのをやめる」と決めた判断に揃える）。
#
# 【別名】欄名のうしろの `〔同義: A／B〕` は「この語で書いてあっても同じ欄とみなす」。
# 欄名を変えず別名を足す形にしたのは、**既に書かれた報告が遡って埋まる**ため
# （2026-08-10 追加。CLAUDE.md 側にも同じ理由を書いた＝定義はあちらが唯一で、ここは読むだけ）。
# **別名を書くのは CLAUDE.md だけ。ここに1語も書き写さない**（写すと2箇所になり片方だけ直る）。
ALIAS_RE = re.compile(r"〔同義[:：]([^〕]*)〕")
must, after = [], False
for l in src[s:e]:
    if "あわせて必ず出すもの" in l:
        after = True
        continue
    if not after or not l.startswith("- "):
        continue
    body = l[2:]
    m_al = ALIAS_RE.search(body)
    alts = [x.strip() for x in re.split(r"[／/]", m_al.group(1)) if x.strip()] if m_al else []
    body = ALIAS_RE.sub("", body).strip()   # 別名は欄名の一部にしない（表示にも判定にも混ぜない）
    if "**" in body:                   # 強調された項目は「…」で括られた必須文字列だけを採る
        names = [q for q in re.findall(r"「([^」]+)」", body) if len(q) >= 8]
    else:                              # それ以外は行頭の語（最初の区切りまで）が欄名
        names = [re.split(r"[。・]|は、", body)[0]]
    must += [(n, alts) for n in names]
seen = {}
for n, a in must:
    if n and n not in seen:
        seen[n] = a
must = list(seen.items())
if not must:
    fail("節はあるが欄名を1つも取り出せなかった")

# 緩い判定＝欄名の「核」（末尾の言い回しを落としたもの）が含まれていればよしとする。
core = lambda n: re.split(r"にした場合|：", n)[0]


def satisfied(name, alts, text):
    """欄名の核か、CLAUDE.md が認めた別名のどれかが本文に在れば「在る」。
    **別名の一覧は CLAUDE.md 側にしか無い**（ここは受け取って当てるだけ）。"""
    return core(name) in text or any(a in text for a in alts)


def heading_level(line):
    t = line.lstrip()
    n = len(t) - len(t.lstrip("#"))
    return n if (n and t[n:n + 1] == " ") else 0


def pick_section(lines, i):
    """i 行目を起点に、その欄の中身の範囲 (start, end) を返す（end は含まない）。
    見出しなら次の同格以上の見出しまで。見出しでなければ、その行から空行までを1つとみなす。"""
    lvl = heading_level(lines[i])
    j = i + 1
    while j < len(lines):
        l = lines[j]
        if lvl:
            if heading_level(l) and heading_level(l) <= lvl:
                break
        else:
            if not l.strip() or heading_level(l):
                break
        j += 1
        if j - i >= SECTION_MAX_LINES:
            break
    while j > i + 1 and not lines[j - 1].strip():
        j -= 1
    return i, j


if MODE == "check":
    bad, unread = [], []
    for p in paths:
        try:
            t = open(p, encoding="utf-8", errors="replace").read()
        except OSError as ex:
            unread.append(p.rsplit("/", 1)[-1] + "（" + type(ex).__name__ + "）")
            continue
        miss = [n for n, alts in must if not satisfied(n, alts, t)]
        if miss:
            bad.append((p.rsplit("/", 1)[-1], miss))
    print("欄の欠けの検査（CLAUDE.md「報告の型」から読んだ "
          + str(len(must)) + " 欄・緩い判定）: " + " / ".join(n for n, _ in must))
    print("")
    if bad:
        print("**欄が欠けている報告 " + str(len(bad)) + "件**（" + str(len(paths)) + "件中）:")
        print("")
        for base, miss in bad:
            print("- `" + base + "` — 欠け: " + " / ".join(miss))
    else:
        print("欄の欠けなし（" + str(len(paths)) + "件）")
    if unread:
        print("")
        print("読めなかった報告 " + str(len(unread)) + "件（**欠け0件と混ぜない**）: "
              + " / ".join(unread))
    raise SystemExit(0)

# ---- brief ----
n_nosec = n_missing = n_unreadable = 0
# 見出しの語だけをモードで替える（抽出はまったく同じ）。
# **`--last` で「未読 N件」と出すと嘘になる**——印を見ていないので、既読も混ざっている。
LABEL = "直近" if MODE == "last" else "未読"
print("## " + LABEL + " " + str(len(paths)) + "件の要点（欄の節だけ・"
      + str(len(must)) + " 欄: " + " / ".join(n for n, _ in must) + "）")
for p in paths:
    base = p.rsplit("/", 1)[-1]
    m = re.match(r"tab(\d+)", base)
    tab = ("タブ" + m.group(1)) if m else "タブ不明"
    try:
        import datetime
        ts = datetime.datetime.fromtimestamp(os.path.getmtime(p)).strftime("%H:%M:%S")
    except OSError:
        ts = "--:--:--"
    print("")
    print("### " + base + "  ／ " + tab + " ／ " + ts)
    try:
        lines = open(p, encoding="utf-8", errors="replace").read().splitlines()
    except OSError as ex:
        n_unreadable += 1
        print("- **読めなかった**（" + type(ex).__name__ + "）。**節なしとは別に数える**")
        continue
    text = "\n".join(lines)
    miss = [n for n, alts in must if not satisfied(n, alts, text)]
    if miss:
        n_missing += 1
        print("- **欄が欠けている**: " + " / ".join(miss))
    # ---- 3欄の前に、必ず出すもの2つ（2026-08-11 追加）---------------------------
    # 【なぜ足したか】brief は3欄の節**だけ**を出していたので、**本文にしか無い結論が
    # 束ねから落ちていた**。実害: 2026-08-11 に cover.png の在りかが落ち、
    # 読む側（Claude）が場所を**断定して人に探させた**。
    # ここで出した行は下の `printed` に渡し、欄の抽出と**二重に出さない**。
    #   ① 見出し行（`# 【タブN】…`）… 誰の・いつの報告かが、節を読まなくても分かる
    #   ② 「書き込み／課金」の行 … 本番を触ったか・いくら使ったかは、3欄のどれにも入らない
    # **どちらも「無い」ときは無いと書く**（黙って落とさない＝この節を足した理由そのもの）。
    lead = set()
    i_head = next((i for i, l in enumerate(lines) if heading_level(l) == 1), None)
    if i_head is None:
        print("- **見出し行（`# …`）が無い**")
    else:
        print(lines[i_head])
        lead.add(i_head)
    i_lead = [i for i, l in enumerate(lines[:LEAD_SCAN_LINES])
              if ("書き込み" in l or "課金" in l) and i not in lead]
    if not i_lead:
        print("- 「書き込み／課金」の行なし（先頭 " + str(LEAD_SCAN_LINES)
              + " 行に見当たらない。**触っていないという意味ではない**）")
    for i in i_lead[:LEAD_MAX_LINES]:
        print(lines[i])
        lead.add(i)
    # ---- 元の依頼（1報告1行だけ）2026-08-12 追加・タブ5の案4 ---------------------
    # 【なぜ1行だけか】`元の依頼` は本文中で何度も引かれることがあり、全部出すと
    # **同じ文が並んで、どれが最初の依頼か分からなくなる**。**最初の1行だけ**を出す。
    # 無ければ「無い」と書く（黙って落とさない＝この節を足した理由と同じ）。
    i_req = next((i for i, l in enumerate(lines) if "元の依頼" in l and i not in lead), None)
    if i_req is None:
        print("- 「元の依頼」の行なし")
    else:
        print(lines[i_req])
        lead.add(i_req)

    # ---- 本文の見出しの並び（2026-08-12 追加・タブ5の案1〜3）---------------------
    # 【案1 なぜ3欄より前か】3欄は**結末**であって、**何をやったか**は本文の見出しにしかない。
    # 先に目次が出ていれば、読む側は「この報告は何の話か」を1画面で掴んでから結末を読める。
    # 【案2 なぜ `#` を落として字下げか】この束ねは各報告を `### <ファイル名>` で区切っている。
    # 報告本文の `## …` をそのまま流すと **区切りより上位の見出しになり、報告の境目が消える**
    # （どこからが次の報告か分からなくなる）。だから**記号は落とし、深さは字下げで表す**。
    # 【案3 上限】HEADINGS_MAX を超えたら**畳んだことを明記**する。
    # 【printed に入れない】ここは**目次**であって節の中身ではない。入れてしまうと、
    # 下の3欄の抽出が「その見出しの行は出し済み」と判断して**節の頭を落とす**。
    heads = [(heading_level(l), l) for l in lines if heading_level(l) in (2, 3)]
    if not heads:
        print("- 本文の見出し（`##`／`###`）なし")
    else:
        print("- 本文の見出し " + str(len(heads)) + "件:")
        for lvl, l in heads[:HEADINGS_MAX]:
            body = l.lstrip()[lvl:].strip()          # 先頭の `#` を落とす（案2）
            print("  " * (lvl - 1) + "- " + body)    # 深さは字下げで表す
        if len(heads) > HEADINGS_MAX:
            print("  …（見出しは " + str(HEADINGS_MAX) + "件でここで畳んだ。全部で "
                  + str(len(heads)) + "件・全文は元ファイルを見る）")

    found_any = False
    printed = set(lead)      # 既に出した行番号。**平文で3欄が続けて書かれた報告**では
                             # 範囲が重なるので、重なったぶんを二重に出さない
                             # （実測: 重複を消す前は tab5 の3行が3回出た）
    for name, alts in must:
        c = next((x for x in [core(name)] + alts if x in text), core(name))
        idx = next((i for i, l in enumerate(lines) if c in l), None)
        if idx is None:
            continue
        found_any = True
        a, b = pick_section(lines, idx)
        rest = [k for k in range(a, b) if k not in printed]
        if not rest:
            continue         # まるごと前の節に含まれていた
        print("")
        for k in rest:
            print(lines[k])
            printed.add(k)
        if b - a >= SECTION_MAX_LINES:
            print("  …（この節はここで畳んだ。全文は today.md か元ファイルを見る）")
    if not found_any:
        # **黙って落とさない**。節が1つも無いことを明記し、代わりに先頭を出す。
        n_nosec += 1
        print("")
        print("- **節なし**（" + str(len(must)) + " 欄のどれも見つからない）。先頭 "
              + str(HEAD_LINES) + " 行を代わりに出す:")
        shown = 0
        for l in lines:
            if not l.strip():
                continue
            print("  > " + l[:160])
            shown += 1
            if shown >= HEAD_LINES:
                break
        if shown == 0:
            print("  > （中身が空）")
print("")
print("---")
print("内訳: " + LABEL + " " + str(len(paths)) + "件 ／ **節なし " + str(n_nosec)
      + "件** ／ **欄が欠けている " + str(n_missing) + "件** ／ 読めなかった "
      + str(n_unreadable) + "件")
PY
  python3 "$_fields_prog" "$CLAUDE_MD" "$1"
  _fields_rc=$?
  rm -f "$_fields_prog"
  return "$_fields_rc"
}

# ---- 引数なし = 束ね（v67 の決定・2026-08-11）-------------------------------------
# **打つ語を1つにする**＝`today` とだけ打てば「未読の要点を書き出して、出したものに印を付ける」。
# それまでは `today`（全文の束ね）と `brief`（要点＋印）の2語があり、**どちらを打つかを
# 毎回選ばせていた**。全文の束ねは `--full` へ移した（消していない）。
#
# **既定を「印を付ける側」に変えたので、取り消せない操作が既定になった。**
# 埋め合わせは2つ用意してある＝
#   ① `--last N` … 印を見ないし付けない。既読にしたものを読み直す唯一の経路
#   ② `brief` は**出せたものにだけ**印を付ける（fail-close）＝
#      画面にも出ていない報告が既読になることはない
# この2つが無い状態で既定を変えると、**読む前に消える**側へ倒れる。
# **既定のときだけファイルへ書く。** 明示の `--brief` は標準出力のまま残す
# （`today --brief > 好きな場所` が従来どおり効くようにする＝経路を壊さない）。
BRIEF_TO_FILE=0
if [ "$#" -eq 0 ]; then BRIEF_TO_FILE=1; set -- --brief --mark; fi

# 要点の本文を出す**唯一の口**。ファイルへ書くか標準出力へ出すかの分岐をここ1箇所に閉じる。
# **2箇所に書くと、片方だけが成否を見ないまま印を付ける形になりうる**（未読0件の経路と
# 通常の経路で別々に書いていたのを、これで1つにした）。
# 戻り値がそのまま「書き出せたか」＝**この関数が偽を返したら印を付けない**。
brief_emit() {
  local src="$1"
  if [ "$BRIEF_TO_FILE" = 1 ]; then
    if ! cat "$src" > "$OUT_BRIEF"; then
      echo "書き出しに失敗した: ${OUT_BRIEF}（印は付けていない）" >&2
      return 1
    fi
    # **人が次に開く場所を1行で出す。**書き出しただけで場所を言わないと、
    # 「どこに置いたか分からない書き出しは無かったのと同じ」（CLAUDE.md）になる。
    echo "→ ${OUT_BRIEF}"
    return 0
  fi
  cat "$src" || { echo "標準出力への書き出しに失敗した（印は付けていない）" >&2; return 1; }
}

# ---- 対象日の「報告の件数」と「未読の件数」を数える（2026-08-12 追加）---------------
# `--brief` と `--count` の**両方がここを呼ぶ**。2箇所に同じ数え方を書くと片方だけ直るため。
# 返すのは `<報告件数><TAB><未読件数>`。**`.read` にも `today.md` にも書かない**（読むだけ）。
count_reports_for() {
  local ymd="$1" n=0 u=0 b f
  for f in "$REPORTS"/tab*_${ymd}*.md; do
    [ -e "$f" ] || continue                  # 1件も無いときの glob 未展開を落とす
    n=$((n + 1)); b="$(basename "$f")"
    if [ -r "$READ_FILE" ] && grep -qxF "$b" "$READ_FILE" 2>/dev/null; then continue; fi
    u=$((u + 1))                             # 台帳が無い・読めないときは未読へ倒れる（既存の規則と同じ）
  done
  printf '%s\t%s' "$n" "$u"
}

# ---- 対象日より前で、報告が在るいちばん新しい日（2026-08-12 追加・タブ5の案3）-------
# 【なぜ「暦の前日」ではないか】報告が無い日を挟むと、暦の前日を見ても 0件で、
# **未読が在る日を飛ばす**。**実際に報告が在る日のうち、対象日より前でいちばん新しい日**を返す。
# 見つからなければ空を返す（呼ぶ側が「それより前の報告も0件」と書く）。
prev_day_with_reports() {
  local ymd="$1" latest="" d f
  for f in "$REPORTS"/tab*_*.md; do
    [ -e "$f" ] || continue
    d="$(basename "$f" | sed -n 's/^tab[^_]*_\([0-9]\{8\}\).*/\1/p')"
    [ -n "$d" ] || continue                  # 名前から日付を読めないものは並べられない＝落とす
    [ "$d" -lt "$ymd" ] || continue
    if [ -z "$latest" ] || [ "$d" -gt "$latest" ]; then latest="$d"; fi
  done
  printf '%s' "$latest"
}

# ---- --count [YYYYMMDD]: 件数を1行だけ出す（2026-08-12 追加・タブ5の案2）------------
# 【なぜ足すか】**「未読が何件あるか」を知りたいだけの回に、印が付いてしまう**のを避ける。
# 既定（引数なし）は要点を出して**印を付ける**ので、様子を見るために打つと**読む前に消える**。
# `--last` は印を触らないが**本文が出る**ので、件数だけ知りたい回には重い。
# 【この分岐が触らないもの】`.read`（印）・`~/Desktop/today.md`（書き出し先）・`.today_last`（記録）。
# **読むだけ**＝何度打っても状態が動かない。
if [ "${1:-}" = "--count" ]; then
  shift
  COUNT_YMD=""
  if [ "$#" -eq 1 ]; then
    case "$1" in
      [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) COUNT_YMD="$1" ;;
      *) usage ;;
    esac
  elif [ "$#" -gt 1 ]; then
    usage
  fi
  [ -n "$COUNT_YMD" ] || COUNT_YMD="$(date +%Y%m%d)"
  _cnt="$(count_reports_for "$COUNT_YMD")"
  _c_n="${_cnt%%	*}"; _c_u="${_cnt##*	}"
  if [ "$_c_n" -eq 0 ]; then
    # **0件の中身を分けて書く**＝「未読が0件」ではなく「そもそも報告が0件」。
    # ここを同じ文にすると、**日付を打ち間違えた回が「全部読んだ」に見える**。
    _c_p="$(prev_day_with_reports "$COUNT_YMD")"
    if [ -n "$_c_p" ]; then
      _c_pc="$(count_reports_for "$_c_p")"
      echo "対象 ${COUNT_YMD} ／ **報告が0件**（未読の判定はしていない）／ 前日 ${_c_p} の未読が ${_c_pc##*	}件"
    else
      echo "対象 ${COUNT_YMD} ／ **報告が0件**（未読の判定はしていない）／ それより前の報告も0件"
    fi
  else
    echo "対象 ${COUNT_YMD} ／ 報告 ${_c_n}件 ／ **未読 ${_c_u}件**（.read も today.md も触っていない）"
  fi
  exit 0
fi

# ---- --unread N: 直近N件の読んだ印を外す（2026-08-11 追加）-------------------------
# 【なぜ作ったか】**今日、読む前に既読になった報告が7件出た。**
# `.read` は追記のみで**取り消す経路が無かった**ので、間違って付いた印を戻せなかった。
# CLAUDE.md の「**取り消し経路が実装されていない操作**」に当たる状態を、そのままにしない。
#
# 【この道具の中で、ここだけが「消す」側】ほかは全部追記なので、次の3つで範囲を狭くする。
#   1) **N は必須**。`--unread` だけでは止まる＝**全部を戻す形は作らない**。
#      全部戻すのは「昨日までの既読も消える」ことなので、事故のもと（数を言わせる）
#   2) **対象は当日ぶんだけ**（`tab*_<当日>*.md`）＝`today` が見るのと同じ集合。
#      過去日の印は触らない（`--read-all` を当日に限ったのと同じ理由）
#   3) **外す前に `.read` を退避する**（`.read.bak_<日時>`）。
#      **消す操作を作るなら、その操作自身にも取り消し経路を持たせる**
#      ＝この節が防ごうとしている失敗を、この節自身がやらないため（CLAUDE.md）
#
# 【直近の数え方】**当日の報告を mtime の新しい順に並べ、印が付いているものから N 件**。
# `.read` の末尾N行ではない——台帳は**付けた順**なので、末尾が「新しい報告」とは限らない
# （`--read <名前>` で古いものに後から印を付けられる）。**報告の新しさで選ぶ。**
if [ "${1:-}" = "--unread" ]; then
  shift
  # **引数なしで止まる**（③）。usage ではなく理由を出してから止める＝
  # 「打ち方が違う」ではなく「わざとそうしていない」ことを読み手に残す。
  if [ "$#" -eq 0 ]; then
    echo "--unread は外す件数 N が要る（例: ${SELF_CMD} --unread 3）" >&2
    echo "  **全部を戻す形は作っていない**——昨日までの既読まで消えるため。数で指定する。" >&2
    exit 2
  fi
  [ "$#" -eq 1 ] || usage
  UN_N="$1"
  case "$UN_N" in
    ''|*[!0-9]*) echo "--unread の N は正の整数で指定する（受け取った: '${UN_N}'）" >&2; exit 2 ;;
  esac
  [ "$UN_N" -ge 1 ] || { echo "--unread の N は1以上（受け取った: ${UN_N}）" >&2; exit 2; }

  if [ ! -r "$READ_FILE" ]; then
    echo "読んだ印の台帳が無い: ${READ_FILE}（外すものが無い）" >&2
    exit 0
  fi
  YMD="$(date +%Y%m%d)"
  # 当日の報告のうち**印が付いているもの**を、mtime の新しい順に並べる。
  UN_TSV=""
  for f in "$REPORTS"/tab*_${YMD}*.md; do
    [ -e "$f" ] || continue
    b="$(basename "$f")"
    grep -qxF "$b" "$READ_FILE" 2>/dev/null || continue   # 印が無いものは対象外
    m="$(stat -f '%m' "$f" 2>/dev/null)" || continue
    [ -n "$m" ] || continue
    UN_TSV="${UN_TSV}${m}	${b}"$'\n'
  done
  UN_TARGET="$(printf '%s' "$UN_TSV" | sort -rn | head -n "$UN_N" | cut -f2-)"
  n_un="$(printf '%s' "$UN_TARGET" | grep -c . || true)"
  if [ "$n_un" -eq 0 ]; then
    echo "外せる印が0件（当日 ${YMD} の報告で、印が付いているものが無い）" >&2
    exit 0
  fi
  # **退避してから書き換える。**
  UN_BAK="${READ_FILE}.bak_$(date +%Y%m%d_%H%M%S)"
  cp "$READ_FILE" "$UN_BAK" || { echo "退避に失敗した（何も外していない）" >&2; exit 2; }
  UN_TMP="$(mktemp "${TMPDIR:-/tmp}/today_read.XXXXXX")" || exit 2
  # 対象の名前だけを落として書き直す。**一時ファイルへ作ってから差し替える**
  # ＝途中で失敗しても台帳が半分になった状態で残らない。
  if ! grep -vxF -f <(printf '%s' "$UN_TARGET") "$READ_FILE" > "$UN_TMP"; then
    # grep は1行も残らないとき終了コード1を返すので、**中身が空でも失敗扱いにしない**。
    [ -s "$UN_TMP" ] || : > "$UN_TMP"
  fi
  if ! mv "$UN_TMP" "$READ_FILE"; then
    echo "台帳の差し替えに失敗した。退避: ${UN_BAK}" >&2
    rm -f "$UN_TMP"; exit 2
  fi
  printf '%s\n' "$UN_TARGET" | while IFS= read -r b; do
    [ -n "$b" ] && echo "  読んだ印を外した: $b"
  done
  _total=0
  [ -r "$READ_FILE" ] && _total="$(grep -c . "$READ_FILE" 2>/dev/null || echo 0)"
  echo "読んだ印を外した(--unread): 求めた ${UN_N}件 ／ 外した ${n_un}件 ／ 台帳の残り ${_total}件"
  [ "$n_un" -lt "$UN_N" ] && echo "  ※ ${UN_N}件を求めたが、印が付いている当日の報告は ${n_un}件しか無い"
  echo "  退避: ${UN_BAK}（戻すなら cp でこれを ${READ_FILE} へ）"
  echo "  対象日: ${YMD}（過去日の印は触っていない）"
  exit 0
fi

# ---- --read: 読んだ印を付けて終わる（束ねない）---------------------------------
# **reports/ に実在する名前だけを受け取る**。打ち間違いで「読んだ」ことにすると、
# その報告は二度と ★NEW にならず、読まれずに落ちる＝この道具が防ごうとしている事故そのもの。
if [ "${1:-}" = "--read" ]; then
  shift
  [ "$#" -ge 1 ] || usage
  added=0; skipped=0; missing=0
  for a in "$@"; do
    b="$(basename "$a")"
    if [ ! -f "$REPORTS/$b" ]; then
      echo "  受け取らない（reports/ に無い）: $b" >&2
      missing=$((missing + 1)); continue
    fi
    if [ -r "$READ_FILE" ] && grep -qxF "$b" "$READ_FILE" 2>/dev/null; then
      skipped=$((skipped + 1)); continue          # 同じ名前を二重に書かない
    fi
    printf '%s\n' "$b" >> "$READ_FILE" || exit 2
    added=$((added + 1))
  done
  total=0
  [ -r "$READ_FILE" ] && total="$(grep -c . "$READ_FILE" 2>/dev/null || echo 0)"
  echo "読んだ印: 付けた ${added}件 ／ 既に付いていた ${skipped}件 ／ 受け取らなかった ${missing}件"
  # 波括弧は必須。`$READ_FILE（` と書くと全角の `（` まで変数名に食われ、set -u で落ちる
  # （このファイルの下にある `${REPORTS}）` と同じ型。**同じ穴を2026-08-09 に踏んだ**）。
  echo "  台帳: ${READ_FILE}（${total}件）"
  # **1件も受け取れなかったのに 0 で終わらない**（打ち間違いを成功に見せない）。
  [ "$missing" -gt 0 ] && exit 2
  exit 0
fi

# ---- --read-all: いま未読の全件に印を付けて終わる（束ねない）---------------------
# 【この道具の目的と逆を向きうる操作なので、範囲を狭くする】
# ★NEW は「読み落としを防ぐ」ための印なので、**まとめて消す操作は事故の側にも倒れうる**。
# そこで次の3点で範囲を絞る。変えるならここ1箇所。
#   1) **対象は当日ぶんだけ**（`tab*_<当日>*.md`）＝ today が束ねるのとまったく同じ集合。
#      日付は受け取らない。過去日をまとめて既読にする操作は、この道具では作らない
#      （`--read <名前…>` で1件ずつ指定すれば足りる＝取り消せない操作を広げない）
#   2) **付けた名前を1件ずつ画面に出す**。件数だけだと「何を既読にしたか」が残らない
#   3) **引数は取らない**。`--read-all 20260808` のような書き方は usage で弾く
#      （日付を受け取るように見えて当日を消す、が起きない形にする）
# 付けるのが追記だけなのは `--read` と同じ。**外すのは `--unread N` のみ**
# （当日ぶん・N件ずつ・台帳を退避してから）＝一括で付けたものを一括で戻す経路は無い。
if [ "${1:-}" = "--read-all" ]; then
  shift
  [ "$#" -eq 0 ] || usage
  # ---- 確認を求める（v67 の決定・2026-08-11）--------------------------------------
  # **help から外し、打っても即座には効かないようにした。**
  # 既定が `today`（＝出したものにだけ印を付ける）になった以上、
  # **要点を出さずに全部を既読にする**この操作は、**読む前に消す**側にしか働かない。
  # 一度に大量の印を付ける操作なので、**その前に人を1回挟む**
  #（`--unread N` で戻せるようになったが、戻すのは当日ぶん・N件ずつ＝一括で消すのとは釣り合わない）。
  #
  # **fail-close**: 標準入力が端末でないとき（スクリプト・パイプ・非対話シェル）は
  # **確認を取れないので実行しない**。`yes | today --read-all` のような形で
  # 素通りさせないため、`read` の成否と入力の中身の両方を見る。
  if [ ! -t 0 ]; then
    echo "--read-all: 端末ではないので確認を取れない。**実行しない**（印は1件も付けていない）" >&2
    echo "  要点を出しつつ印を付けるなら: ${SELF_CMD}（引数なし）" >&2
    exit 2
  fi
  _n_pending=0
  for f in "$REPORTS"/tab*_"$(date +%Y%m%d)"*.md; do
    [ -e "$f" ] || continue
    b="$(basename "$f")"
    if [ -r "$READ_FILE" ] && grep -qxF "$b" "$READ_FILE" 2>/dev/null; then continue; fi
    _n_pending=$((_n_pending + 1))
  done
  echo "--read-all は、要点を出さずに **未読 ${_n_pending}件を全部** 既読にします。" >&2
  echo "  戻すなら ${SELF_CMD} --unread N（当日ぶん・N件ずつ）。読み直すだけなら ${SELF_CMD} --last N。" >&2
  echo "  要点を出しつつ印を付けたいなら、こちらを使ってください: ${SELF_CMD}（引数なし）" >&2
  printf '  本当に全部を既読にしますか。よければ yes と入力: ' >&2
  if ! IFS= read -r _ans; then
    echo "" >&2
    echo "--read-all: 入力を読めなかったので**実行しない**（印は1件も付けていない）" >&2
    exit 2
  fi
  if [ "$_ans" != "yes" ]; then
    echo "--read-all: 中止した（入力が 'yes' ではない）。**印は1件も付けていない**" >&2
    exit 2
  fi
  YMD="$(date +%Y%m%d)"
  n_target=0; added=0; skipped=0
  for f in "$REPORTS"/tab*_${YMD}*.md; do
    [ -e "$f" ] || continue                  # 1件も無いときの glob 未展開を落とす
    n_target=$((n_target + 1))
    b="$(basename "$f")"
    if [ -r "$READ_FILE" ] && grep -qxF "$b" "$READ_FILE" 2>/dev/null; then
      skipped=$((skipped + 1)); continue      # 同じ名前を二重に書かない
    fi
    printf '%s\n' "$b" >> "$READ_FILE" || exit 2
    added=$((added + 1))
    echo "  読んだ印を付けた: $b"
  done
  total=0
  [ -r "$READ_FILE" ] && total="$(grep -c . "$READ_FILE" 2>/dev/null || echo 0)"
  echo "読んだ印(--read-all): 対象 ${n_target}件 ／ 付けた ${added}件 ／ 既に付いていた ${skipped}件"
  # 対象日を必ず出す。「当日ぶんだけ」という前提が外れている回（日付をまたいだ直後など）に、
  # **0件で成功したのか対象がそもそも違うのか**を読む側が見分けられるようにする。
  echo "  対象日: ${YMD}（today が束ねるのと同じ集合）"
  echo "  台帳: ${READ_FILE}（${total}件）"
  # **対象0件でも exit 0**。`--read` の `missing>0 → exit 2` は打ち間違いを成功に
  # 見せないためのもので、引数を取らないこちらでは打ち間違いが起きない。
  # 「当日の報告がまだ無い」は正常な0件なので、失敗にはしない（対象日を上に出している）。
  exit 0
fi

# ---- 沈黙の閾値（**唯一の置き場**・2026-08-10 追加）----------------------------
# ここだけ直せば、⚠ を付ける境目が変わる（shell から Python へ引数で渡している。定義は1箇所）。
# 60分の根拠: 今日の実測 n=275 の**中央値 15分・最大 458分**（未明の中断）で、60分は分布の**下から94.2%**（90%=45分と95%=64分のあいだ）。
# 0 にすると ⚠ を付けない（閾値を置かない前の振る舞いに戻る）。
SILENCE_OVER_MIN=60

# ---- タブの沈黙（2026-08-10 追加）----------------------------------------------
# 【何のためか】報告が来ないタブは、**束ねの中では「行が無い」だけ**で、
# 「まだ書いていない」と「止まっている」が見分けられない。最後の報告からの経過を1行で出す。
# 【閾値】2026-08-10 に **60分**と決めた（上の `SILENCE_OVER_MIN`）。**超えたタブに ⚠ を付ける**。
#   判定の語（遅い・異常）は出さない——⚠ は「60分を超えた」という事実だけを指す。
#   **経過が最長のタブ1つを太字にする**のは従来どおり（閾値とは別の目印）。
#   **その日の実測の分布（中央値・75%・90%）も同じ行に出す**＝閾値を見直す材料を残す。
# 【6タブを必ず出す】報告が1件も無いタブは **`0件`** と出す。**行を落とさない**——
#   落とすと「沈黙」と「まだ起動していない」が同じ見え方になる。
# 【読むだけ】`.read` にも `today.md` にも触らない。
#
# 【busy/idle（2026-08-10 追加）】`~/.claude/sessions/<pid>.json` の `status` から取る。
#   スラッシュコマンドは道具から打てないので、**同じ名簿の実体であるこのディレクトリを直接読む**
#   （欄: pid / name / status / statusUpdatedAt / cwd / kind）。無い・読めないときは黙って省く。
# 【タブ番号との対応（2026-08-11 に取れる形にした）】
#   **名簿そのものにタブ番号は無い。** `name` の由来は実装で確かめた（CLI 2.1.226 内の
#     function Ypu(e){ return `${…basename(e)…||"claude"}-${randomBytes(1).toString("hex")}` }
#   ＝**cwd の basename ＋ 乱数1バイトの16進**。**後半2文字は乱数で、情報を持たない**
#   （`nameSource:"derived"` はこの関数の出力に付く印）。`cwd` も市場監視のタブは全部同じ。
#   **だから名簿の中だけを見るかぎり対応は取れない。**
#
#   取れるのは**外から**＝**そのセッションが自分で書いた報告のファイル名**。
#   会話の記録 `~/.claude/projects/<cwdのslug>/<sessionId>.jsonl` に、書き込みの
#   `"file_path":".../reports/tabN_<日付>_<時刻>.md"` がそのまま残っている。
#   **沈黙の行が使っている鍵（報告のファイル名）と同じ鍵**なので、突き合わせの意味がずれない。
#
#   【fail-close の条件】次を**すべて**満たしたときだけ番号を付ける。1つでも欠けたら `?` にする。
#     ① その記録に tabN の書き込みが1件以上ある（他タブの報告を**読んだ**だけの行も混じるので）
#     ② 最頻の N が**過半数**（割れているものは採らない）
#     ③ **同じ N を2つ以上のセッションが名乗っていない**（重複したら両方 `?`）
#   **間違った番号を付けるくらいなら、付けない。**
#
#   【この方法が正しいことの確認・2026-08-11 実測】6セッション全部で番号が付き、1〜6が
#   1つずつ埋まった。**独立な別の手がかり**（指示文の先頭に人が書く `【タブN`）の最頻値と
#   **6件とも一致**。さらに**この実装を書いたセッション自身**（`market-monitor-42`）が
#   タブ4 と出る＝答えが分かっている1件で合っている。読む量は6本で 39.3MB・0.13秒。
tab_silence_line() {
  _sil_prog="$(mktemp "${TMPDIR:-/tmp}/today_silence.XXXXXX")" || return 0
  cat > "$_sil_prog" <<'PY'
import collections
import datetime
import glob
import json
import os
import re
import statistics
import sys

reports, ymd = sys.argv[1], sys.argv[2]
# 名簿と会話の記録の置き場。既定は本物で、**引数で差し替えられる**（作り物の名簿で
# 検査するため。既定を変えないので、渡さなければ振る舞いは同じ）。
SESS_DIR = sys.argv[4] if len(sys.argv) > 4 else os.path.expanduser('~/.claude/sessions')
PROJ_DIR = sys.argv[5] if len(sys.argv) > 5 else os.path.expanduser('~/.claude/projects')
# 閾値は shell の SILENCE_OVER_MIN が唯一の置き場。0 か未指定なら ⚠ を付けない。
try:
    over_min = float(sys.argv[3])
except (IndexError, ValueError):
    over_min = 0.0
now = datetime.datetime.now()
pat = re.compile(r'^tab(\d)_(\d{8})_(\d{6})')
by = {}
for f in glob.glob(os.path.join(reports, 'tab*_*.md')):
    m = pat.match(os.path.basename(f))
    if not m or m.group(2) != ymd:
        continue
    by.setdefault(int(m.group(1)), []).append(
        datetime.datetime.strptime(m.group(2) + m.group(3), '%Y%m%d%H%M%S'))

cells, gaps_all, longest, longest_n = [], [], -1.0, None
over_tabs = []
for n in range(1, 7):
    ts = sorted(by.get(n, []))
    if not ts:
        cells.append('タブ%d 0件' % n)          # 沈黙と未起動を分けるため行を落とさない
        continue
    el = (now - ts[-1]).total_seconds() / 60
    gaps_all += [(b - a).total_seconds() / 60 for a, b in zip(ts, ts[1:])]
    if el > longest:
        longest, longest_n = el, n
    cells.append('タブ%d %d分' % (n, round(el)))
    if over_min and el > over_min:               # 閾値を超えたタブに ⚠ を付ける
        over_tabs.append(n)
        cells[-1] += ' ⚠'
if longest_n is not None:                        # 最長の1つは太字（⚠ とは別の目印）
    i = longest_n - 1
    cells[i] = '**' + cells[i] + '**'
line = 'タブの沈黙（最後の報告からの経過）: ' + '／'.join(cells)
if over_min:                                     # 閾値そのものと、超えた本数を必ず出す
    line += '　｜　⚠ = %d分超: ' % round(over_min)
    line += ('**%dタブ（%s）**' % (len(over_tabs), '・'.join('タブ%d' % n for n in over_tabs))
             if over_tabs else '0タブ')
if gaps_all:
    s = sorted(gaps_all)
    line += '　｜　今日の報告の間隔 n=%d・中央値 %d分・75%% %d分・90%% %d分（閾値の見直し用）' % (
        len(s), round(statistics.median(s)), round(s[int(len(s) * 0.75)]),
        round(s[int(len(s) * 0.90)]))
else:
    line += '　｜　今日の間隔はまだ測れない（報告が2件以上あるタブが無い）'
print(line)

# ---- セッションの busy/idle と、タブ番号の対応 ------------------------------------
# 読むのは名簿（既定 `~/.claude/sessions/*.json`）と会話の記録だけ。
# 無い/読めない/0件なら、その旨を1行出して終わる。

# 記録は詰めた JSON（`"file_path":"…"`）だが、空白入りで書かれても拾えるようにしておく
# ——**書式に賭けると、外れたときに「0件」と見分けが付かない**（作り物の名簿で実際に踏んだ）。
WROTE = re.compile(rb'"file_path"\s*:\s*"[^"]*/reports/tab([1-6])_\d{8}_\d{6}\.md"')


def transcript_of(sid, cwd):
    """そのセッションの会話の記録。cwd から導けなければ sessionId で探し直す。"""
    p = os.path.join(PROJ_DIR, re.sub(r'[^A-Za-z0-9]', '-', cwd or ''), sid + '.jsonl')
    if os.path.exists(p):
        return p
    g = glob.glob(os.path.join(PROJ_DIR, '*', sid + '.jsonl'))
    return g[0] if g else None


def tab_of(sid, cwd):
    """(タブ番号, 付けられない理由) を返す。**決められないときは番号を付けない。**"""
    if not sid:
        return None, 'sessionIdが無い'
    tp = transcript_of(sid, cwd)
    if not tp:
        return None, '記録が無い'
    try:
        raw = open(tp, 'rb').read()
    except Exception as e:
        return None, type(e).__name__
    c = collections.Counter(int(m.group(1)) for m in WROTE.finditer(raw))
    if not c:
        return None, 'まだ報告を書いていない'
    n, k = c.most_common(1)[0]
    if k * 2 <= sum(c.values()):            # 過半数でなければ採らない（②）
        return None, '割れている'
    return n, ''


sess, unread_err = [], None
try:
    for sf in sorted(glob.glob(os.path.join(SESS_DIR, '*.json'))):
        try:
            s = json.load(open(sf, encoding='utf-8'))
        except Exception:
            continue
        if s.get('kind') != 'interactive':
            continue
        su = s.get('statusUpdatedAt')
        tab, why = tab_of(s.get('sessionId') or '', str(s.get('cwd') or ''))
        sess.append([s.get('name') or '?', s.get('status') or '?',
                     round((now.timestamp() * 1000 - su) / 60000) if su else None,
                     str(s.get('cwd') or ''), tab, why])
    dup = {n for n, cnt in collections.Counter(
        r[4] for r in sess if r[4] is not None).items() if cnt > 1}
    for r in sess:                          # 同じ番号を2つ以上が名乗ったら両方とも外す（③）
        if r[4] in dup:
            r[4], r[5] = None, 'タブ%d を名乗るセッションが複数' % r[4]
except Exception as e:                      # 名簿が読めないことを 0件 と読ませない
    unread_err = type(e).__name__

if unread_err:
    print('セッションの busy/idle: **取れなかった**（%s）' % unread_err)
elif not sess:
    print('セッションの busy/idle: **名簿が0件**（~/.claude/sessions/ に interactive が無い）')
else:
    nb = sum(1 for r in sess if r[1] == 'busy')
    ni = sum(1 for r in sess if r[1] == 'idle')
    # 番号が付いたものを先に、付かなかったものを後ろに（付かないものを隠さない）
    sess.sort(key=lambda r: (r[4] is None, r[4] or 0, r[0]))
    parts = []
    for nm, st, age, cwd, tab, why in sess:
        tag = '**idle**' if st == 'idle' else st
        head = ('タブ%d' % tab) if tab is not None else '**?**'
        parts.append('%s %s %s%s' % (head, nm, tag,
                                     ('（%d分）' % age) if age is not None else ''))
    print('セッション %d件（busy %d／idle %d）: %s' % (len(sess), nb, ni, '／'.join(parts)))
    unknown = [(r[0], r[5]) for r in sess if r[4] is None]
    print('※ タブ番号は**そのセッションが自分で書いた報告 `tabN_*.md` の最頻値**から取っている'
          '（過半数・重複なしのときだけ採る。名簿の `name` は cwd＋乱数なので使えない）。'
          '番号が付かなかったもの: %s'
          % ('0件' if not unknown
             else '%d件（%s）' % (len(unknown),
                                  '・'.join('%s=%s' % (nm, why) for nm, why in unknown))))
PY
  # 名簿・記録の置き場は、検査のときだけ差し替える（既定＝本物。渡さなければ振る舞いは同じ）。
  if [ -n "${TODAY_SESSIONS_DIR:-}" ]; then
    python3 -B "$_sil_prog" "$REPORTS" "$1" "$SILENCE_OVER_MIN" \
            "$TODAY_SESSIONS_DIR" "${TODAY_PROJECTS_DIR:-}" || true
  else
    python3 -B "$_sil_prog" "$REPORTS" "$1" "$SILENCE_OVER_MIN" 2>/dev/null || true
  fi
  rm -f "$_sil_prog"
}

# ---- --brief: 未読だけを、欄の節に絞って出す（束ねない・印も付けない）-----------
# 【何のためか】今日の束ねは 117件・未読 54件で、全文は 1.3MB になった。**全部読むのは無理**で、
# 読み落としが起きる。そこで **CLAUDE.md が必須と定めた欄の節だけ**を抜き出して出す。
# 【落とさない】欄が1つも見つからない報告は「**節なし**」と明記して先頭数行を代わりに出す。
# 黙って落とすと、この道具が防ごうとしている読み落としを、この道具自身がやることになる。
# 【書かない】`.read` にも `today.md` にも触らない＝**読むだけ**。印は従来どおり
# `--read` / `--read-all` を人が打ったときだけ付く。
#
# 【`--mark` を付けたときだけ書く】（2026-08-11 追加）
# `--brief --mark` は ①未読の要点を標準出力へ書き ②**書き出せた報告にだけ**印を付ける。
# **fail-close にする**＝次のどれかなら**1件も印を付けない**:
#   (1) 未読が0件（出力が空）… 付ける相手がいない
#   (2) 要点の生成に失敗した（`report_fields_py` が非0で終わった）
#   (3) **標準出力への書き出しに失敗した**（リダイレクト先が一杯・書けない等）
# (3) を見るために、**先に一時ファイルへ作ってから `cat` で出す**。
# 直接パイプで出すと、書き出しの成否が分かる前に印が付く＝
# 「確認とコミットを同じ操作にまとめない」（CLAUDE.md）と同じ型になる。
# なお**リダイレクト先が開けない場合**（`> /no/such/dir/x.md`）は、
# シェルがこのスクリプトを起動する前に落ちるので、そもそも印は付かない。
# ---- --last N: 読んだ印に関係なく、直近 N 件の要点を出す（印は付けない）-----------
# 【`--brief` との違いを1行で】`--brief` は**未読**を出す（＝読めば消える）。
# `--last` は**直近**を出す（＝何度でも同じものが出る）。**印を1件も触らない**ので、
# 「さっき既読にしたが、もう一度あの要点を見たい」に答えられるのはこちらだけ。
#
# 【当日で切らない】`--brief` は `tab*_<当日>*.md` に絞るが、こちらは**日をまたいで拾う**。
# 「直近8件」を当日に絞ると、日付が変わった直後に**8件を求めて2件しか出ない**＝
# 件数を指定したのに黙って減る形になる（沈黙を0件と読ませない、と同じ理由）。
#
# 【並び】**新しいものから**出す。`--brief` の名前順とは別にした——
# `tabN_<日時>` は先頭がタブ番号なので、名前順に並べても時刻順にならない。
# 時刻は **mtime** で取る（名前の日時ではなく）＝作法 §8「ファイル名の時刻は書いた時刻」に合わせ、
# 並べ替えの根拠を1つに決める。
if [ "${1:-}" = "--last" ]; then
  shift
  LAST_N="${1:-10}"                          # 既定は10件
  [ "$#" -le 1 ] || usage
  # **数でなければ止まる**（`--last abc` が「既定の10件」に化けないようにする＝fail-close）。
  case "$LAST_N" in
    ''|*[!0-9]*) echo "--last の N は正の整数で指定する（受け取った: '${LAST_N}'）" >&2; exit 2 ;;
  esac
  [ "$LAST_N" -ge 1 ] || { echo "--last の N は1以上（受け取った: ${LAST_N}）" >&2; exit 2; }

  ALL_TSV=""
  n_all=0
  for f in "$REPORTS"/tab*_*.md; do
    [ -e "$f" ] || continue                  # 1件も無いときの glob 未展開を落とす
    m="$(stat -f '%m' "$f" 2>/dev/null)" || continue
    [ -n "$m" ] || continue                  # mtime を読めないものは並べられない＝落とす
    n_all=$((n_all + 1))
    ALL_TSV="${ALL_TSV}${m}	${f}"$'\n'
  done
  if [ "$n_all" -eq 0 ]; then
    echo "# 直近の要点 $(date '+%Y-%m-%d %H:%M:%S') ／ **報告が0件**（${REPORTS} に \`tab*_*.md\` が無い）"
    exit 0
  fi
  LAST_PATHS="$(printf '%s' "$ALL_TSV" | sort -rn | head -n "$LAST_N" | cut -f2-)"
  n_shown="$(printf '%s' "$LAST_PATHS" | grep -c . || true)"
  echo "# 直近の要点 $(date '+%Y-%m-%d %H:%M:%S') ／ **直近 ${n_shown}件**（求めた ${LAST_N}件 ／ 報告は全部で ${n_all}件）"
  echo ""
  echo "**新しいものから並べている。読んだ印は見ていないし、付けてもいない**"
  echo "（未読だけを見たいときは \`${SELF_CMD} --brief\`。印を付けたいときは \`${SELF_CMD} --brief --mark\`）"
  # **求めた数より少ないときは黙らない。** 「8件と言ったのに5件しか出ない」を
  # 読む側が気づけるようにする（上の見出しに両方の数が出ている）。
  if [ "$n_shown" -lt "$LAST_N" ]; then
    echo ""
    echo "※ **${LAST_N}件を求めたが ${n_shown}件しか無い**（全部で ${n_all}件）"
  fi
  echo ""
  printf '%s' "$LAST_PATHS" | report_fields_py last
  exit 0
fi

if [ "${1:-}" = "--brief" ]; then
  shift
  # ---- 日付を受け取る（2026-08-12 追加・タブ5の案4）--------------------------------
  # 【なぜ足すか】**過去日の未読を閉じる経路が無かった。**
  # `--full <日付>` は束ねるだけで印を付けず、`--read` は**ファイル名を全部並べる**必要があり、
  # `--read-all` は**当日ぶんしか見ない**うえ v67 で「打たない」と決めている。
  # その結果、**日をまたいだ未読が閉じられないまま溜まる**（8/11 ぶんが130件）。
  # 【順序は問わない】`--brief --mark 20260811` でも `--brief 20260811 --mark` でも同じ。
  #   打ち間違いのほうが多いので、**受け取れる形を広くし、知らない語だけを弾く**（未知は usage）。
  # 【日付を渡した回は today.md を上書きしない】BRIEF_TO_FILE は「引数なし」の回だけ 1 になるので、
  #   日付つきの回は**標準出力**に出る。過去日の中身が `~/Desktop/today.md`（＝当日の未読を見る場所）に
  #   化けると、**開いた人がどちらを見ているかファイル名から判別できない**（冒頭の OUT_BRIEF の注記と同じ理由）。
  BRIEF_MARK=0
  BRIEF_YMD=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --mark) BRIEF_MARK=1; shift ;;
      [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9])
        [ -z "$BRIEF_YMD" ] || usage      # 日付を2つ渡されたら止まる（どちらを見たか曖昧にしない）
        BRIEF_YMD="$1"; shift ;;
      *) usage ;;
    esac
  done
  if [ -n "$BRIEF_YMD" ]; then YMD="$BRIEF_YMD"; else YMD="$(date +%Y%m%d)"; fi
  UNREAD_PATHS=""
  n_target=0
  for f in "$REPORTS"/tab*_${YMD}*.md; do
    [ -e "$f" ] || continue                  # 1件も無いときの glob 未展開を落とす
    n_target=$((n_target + 1))
    b="$(basename "$f")"
    if [ -r "$READ_FILE" ] && grep -qxF "$b" "$READ_FILE" 2>/dev/null; then
      continue                               # 読んだ印がある＝未読ではない
    fi
    UNREAD_PATHS="${UNREAD_PATHS}${f}"$'\n'
  done
  n_unread="$(printf '%s' "$UNREAD_PATHS" | grep -c . || true)"

  # 本文を**一時ファイルへ作る**（上の (3) を見るため。--mark が無い回も同じ道を通す＝
  # 経路を2つに割らない。片方だけ直る事故を避ける）。
  BRIEF_TMP="$(mktemp "${TMPDIR:-/tmp}/today_brief.XXXXXX")" || exit 2
  {
    # 【対象が0件の回は「未読 0件」と書かない】2026-08-12・タブ5の案3。
    # **「未読が0件」と「そもそも報告が0件」は別のこと**なのに、同じ文で出していた。
    # 前者は**全部読んだ**、後者は**まだ1件も出ていない＝判定していない**。
    # 同じ文にすると、**日付を打ち間違えた回も、日をまたいだ直後の回も「全部読んだ」に見える**
    # （検出0件を、正しい0件か空振りかで書き分ける＝CLAUDE.md「検出0件は区別して書く」）。
    if [ "$n_target" -eq 0 ]; then
      echo "# 未読の要点 $(date '+%Y-%m-%d %H:%M:%S') ／ 対象 ${YMD} ／ **今日の報告が0件**（未読の判定はしていない）"
    else
      echo "# 未読の要点 $(date '+%Y-%m-%d %H:%M:%S') ／ 対象 ${YMD} ／ 今日の報告 ${n_target} 件 ／ **未読 ${n_unread}件**"
    fi
    echo ""
    tab_silence_line "$YMD"
    echo ""
  } >> "$BRIEF_TMP" || { rm -f "$BRIEF_TMP"; exit 2; }

  if [ "$n_target" -eq 0 ]; then
    {
      _b_p="$(prev_day_with_reports "$YMD")"
      if [ -n "$_b_p" ]; then
        _b_pc="$(count_reports_for "$_b_p")"
        echo "## 今日の報告が0件。**未読の判定はしていない**／前日 ${_b_p} の未読が ${_b_pc##*	}件（報告 ${_b_pc%%	*}件）"
        echo ""
        echo "前日ぶんを閉じるなら（要点を出してから印を付ける）:"
        echo ""
        echo "    ${SELF_CMD} --brief --mark ${_b_p}"
      else
        echo "## 今日の報告が0件。**未読の判定はしていない**／それより前の報告も0件"
      fi
    } >> "$BRIEF_TMP" || { rm -f "$BRIEF_TMP"; exit 2; }
    brief_emit "$BRIEF_TMP" || { rm -f "$BRIEF_TMP"; exit 2; }
    rm -f "$BRIEF_TMP"
    # 対象が0件＝印を付ける相手がいない。**「0件でも成功したから付けた」にしない**。
    [ "$BRIEF_MARK" = 1 ] && echo "読んだ印(--mark): 対象が0件のため**付けていない**" >&2
    exit 0
  fi

  if [ "$n_unread" -eq 0 ]; then
    echo "## 未読 0件（対象 ${YMD} の ${n_target} 件はすべて \`.read\` に入っている）" >> "$BRIEF_TMP"
    brief_emit "$BRIEF_TMP" || { rm -f "$BRIEF_TMP"; exit 2; }
    rm -f "$BRIEF_TMP"
    # **(1) 未読0件では印を付けない。**付ける相手がいないうえ、
    # 「0件でも成功したから印を付けた」は、次の回の未読を消す側へ倒れる。
    [ "$BRIEF_MARK" = 1 ] && echo "読んだ印(--mark): 未読0件のため**付けていない**" >&2
    exit 0
  fi

  if ! printf '%s' "$UNREAD_PATHS" | report_fields_py brief >> "$BRIEF_TMP"; then
    # **(2) 生成に失敗。**中身が欠けたものを出して印を付けると、読んでいない報告が既読になる。
    echo "要点の生成に失敗した（印は付けていない）" >&2
    rm -f "$BRIEF_TMP"
    exit 2
  fi

  if ! brief_emit "$BRIEF_TMP"; then
    # **(3) 書き出しに失敗。**ここで印を付けると、**どこにも出ていない報告が既読になる**。
    rm -f "$BRIEF_TMP"
    exit 2
  fi
  rm -f "$BRIEF_TMP"

  # ---- ここから先は「書き出せた」ことが確定している。--mark のときだけ印を付ける ----
  if [ "$BRIEF_MARK" = 1 ]; then
    added=0; skipped=0
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      b="$(basename "$f")"
      if [ -r "$READ_FILE" ] && grep -qxF "$b" "$READ_FILE" 2>/dev/null; then
        skipped=$((skipped + 1)); continue    # 同じ名前を二重に書かない
      fi
      printf '%s\n' "$b" >> "$READ_FILE" || { echo "台帳へ書けなかった: $b" >&2; exit 2; }
      added=$((added + 1))
      echo "  読んだ印を付けた: $b" >&2       # **印の記録は標準エラーへ**＝
                                              # 標準出力は brief の本文だけにする
                                              # （リダイレクトした要点に混ぜない）
    done <<EOF
$UNREAD_PATHS
EOF
    echo "読んだ印(--mark): 出した ${n_unread}件 ／ 付けた ${added}件 ／ 既に付いていた ${skipped}件" >&2
    echo "  台帳: ${READ_FILE}" >&2
  fi
  exit 0
fi

# 対象外の名前を出す上限。**根拠は実測**＝2026-08-07 に名前の形で弾かれた報告が
# **5件**（docs/TODO.md:102）。1件ずつ直せる規模はこの辺りまでで、名前が要る。
# 一方 2026-08-09 00:06 の日付またぎは **137件**で、これは1件ずつ直す作業にならない
# （原因が1つなので、件数さえ見えれば足りる）。「1画面に収まるか」ではなく
# **人が1件ずつ動くか**で切った。変えるならここ1箇所。
SKIP_NAME_MAX=5

# ---- --full: 全文の束ね（v67 まで「引数なし」だったもの）---------------------------
# **消していない。移しただけ。** 引数なしは要点＋印（上の分岐）になったので、
# 全文を読みたい回はここへ回す。`--full <YYYYMMDD>` で過去日も束ね直せる
# （`today <YYYYMMDD>` の形も従来どおり効く＝8桁は下の case が拾う）。
if [ "${1:-}" = "--full" ]; then shift; fi

# 束ねる日付。引数が無ければ当日。**束ねる側と対象外を数える側で同じ1つ**を使う
# （2回 date を呼ぶと日付をまたいだ回に食い違う）。
ARG_YMD=0
if [ "$#" -gt 1 ]; then usage; fi
if [ "$#" -eq 1 ]; then
  case "$1" in
    [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) TODAY_YMD="$1"; ARG_YMD=1 ;;
    *) usage ;;
  esac
else
  TODAY_YMD="$(date +%Y%m%d)"
fi

# 前回の時刻。★NEW の判定には使わない（冒頭の【判定は「読んだ印」で行う】を見よ）。
LAST=0
if [ -r "$STAMP" ]; then
  v="$(head -n 1 "$STAMP" 2>/dev/null | tr -dc '0-9')"
  [ -n "$v" ] && LAST="$v"
fi

n=0
new=0
UNREAD_LIST=""
ALL_PATHS=""                               # 欄の検査へ渡す（束ねた対象と同じ集合）
BODY="$(mktemp "${TMPDIR:-/tmp}/today_body.XXXXXX")" || exit 2
for f in "$REPORTS"/tab*_${TODAY_YMD}*.md; do
  [ -e "$f" ] || continue                  # 1件も無いときの glob 未展開を落とす
  n=$((n + 1))
  ALL_PATHS="${ALL_PATHS}${f}"$'\n'
  base="$(basename "$f")"
  mark=""
  # **`.read` に無いものが未読**。台帳が無い・読めないときは全件が未読になる
  # （grep が失敗するので下の条件が偽になり、★NEW が付く側へ倒れる）。
  if [ -r "$READ_FILE" ] && grep -qxF "$base" "$READ_FILE" 2>/dev/null; then
    :                                      # 読んだ印がある＝未読ではない
  else
    mark="★NEW "
    new=$((new + 1))
    UNREAD_LIST="${UNREAD_LIST}  ${base}"$'\n'
  fi
  {
    echo
    echo "${mark}===== $f ====="
    echo
    cat "$f"
  } >> "$BODY"
done

# 対象外＝reports/ の直下にあるファイルのうち、上の glob に当たらなかったもの。
# **数え方は tools/collect_reports.sh の N_SKIP に揃える**（写しは置かない。あちらが先にある
# 実装で、対象外を数える変数と basename の一覧を持ち、glob 未展開を [ -e ] で落とす形）。
# 揃えていない点は2つ、どちらも意図したもの:
#   - **ディレクトリを数えない**（[ -f ]）。collect_reports は *.md の glob なので done/ が
#     そもそも入らないが、こちらは直下のファイルを全部見るため明示的に落とす
#   - **0件でも必ず出す**。collect_reports は 0件のとき注記を足さないが、ここは
#     「見ていない」と「0件だった」を分けるため 0 を書く（設計上の既定の fail-close 側）
N_SKIP=0
SKIP_LIST=""
for f in "$REPORTS"/*; do
  [ -e "$f" ] || continue                  # 1件も無いときの glob 未展開を落とす
  [ -f "$f" ] || continue                  # done/ などのディレクトリは数えない
  base="$(basename "$f")"
  case "$base" in
    tab*_${TODAY_YMD}*.md) ;;              # 束ねた側と同じ形＝対象
    *) N_SKIP=$((N_SKIP + 1)); SKIP_LIST="${SKIP_LIST}  ${base}"$'\n' ;;
  esac
done

{
  echo "# 束ね $(date '+%Y-%m-%d %H:%M:%S') ／ 対象 ${TODAY_YMD} ／ 今日の報告 $n 件 ／ **未読 ${new}件** ／ 対象外 ${N_SKIP}件"
  echo
  tab_silence_line "$TODAY_YMD"
  # **未読は名前を全部出す。件数だけにしない。** ここは読み落としを防ぐための場所で、
  # 対象外（下の区画）とは目的が違う——あちらは「原因が1つなら件数で足りる」ので
  # SKIP_NAME_MAX で畳むが、**未読は1件ずつ人が読む対象**なので畳むと畳んだぶんが落ちる。
  if [ "$new" -gt 0 ]; then
    echo
    # 【別名ではなくフルパスを出す】`today` は**対話シェルの別名**なので、
    # 非対話シェル（スクリプト・`bash -c`・Claude Code の `!`）では
    # **`command not found` になって1件も印が付かない**（2026-08-11 実測）。
    # 打ったつもりで残る、のいちばん多い形なので、**そのまま貼れる行**を出す。
    echo "## 未読 ${new}件（\`.read\` に無いもの・全部読んだら下の1行）"
    echo
    echo "    bash ${BASH_SOURCE[0]} --read-all"
    echo
    printf '%s' "$UNREAD_LIST"
  else
    echo
    echo "## 未読 0件（今日の ${n} 件はすべて \`.read\` に入っている）"
  fi
  # 欄の欠けの検査（collect_reports.sh:129-205 から移した）。
  # **未読の名前より後ろ・本体より前**に置く。collect_reports は「束ねの先頭」に置いていたが、
  # こちらは**未読の名前が先頭に来る規則**（上の注記）を壊さない位置にした。
  # 束ねた対象が0件のときは走らせない（0件に対する「欠けなし」は意味を持たない）。
  if [ "$n" -gt 0 ]; then
    echo
    printf '%s' "$ALL_PATHS" | report_fields_py check
  fi
  cat "$BODY"
  # 対象外は**本体の後ろ**。件数は先頭行に出ているので、ここを読まなくても数は分かる。
  if [ "$N_SKIP" -gt 0 ]; then
    echo
    echo "## 対象外 ${N_SKIP}件（束ねていない・reports/ に残っている）"
    echo
    if [ "$N_SKIP" -le "$SKIP_NAME_MAX" ]; then
      printf '%s' "$SKIP_LIST"
    else
      # `${REPORTS}` の波括弧は必須。`$REPORTS）` と書くと全角の `）` まで変数名に食われ、
      # set -u で落ちてこの1行が丸ごと消える（隔離テストで実測。2026-08-09）。
      echo "  （${SKIP_NAME_MAX}件を超えたので名前は出さない。見るなら: ls ${REPORTS}）"
    fi
  fi
} > "$OUT"
rm -f "$BODY"

# 記録の更新は束ねが書けたあとに行う（書けなかった回を「束ねた」ことにしない）。
# **日付を渡された回は更新しない**（過去日の打ち直しで当日の ★NEW を消さない）。
if [ "$ARG_YMD" -eq 0 ]; then
  printf '%s\n' "$NOW" > "$STAMP" 2>/dev/null || true
fi

# 既定の側と同じく、置いた場所を1行で出す（開くだけだと、次に探すとき名前が分からない）。
echo "→ ${OUT}"
open -e "$OUT"

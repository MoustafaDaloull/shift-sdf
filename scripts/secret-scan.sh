#!/usr/bin/env bash
# =============================================================================
# كاشف الأسرار — AS-020
# -----------------------------------------------------------------------------
# لماذا يُفحص مبكرًا وفي أكثر من طبقة:
#
# السر المدفوع يبقى في تاريخ Git **حتى بعد حذفه**. العلاج ليس تعديل الملف ولا
# إعادة كتابة التاريخ — العلاج تدوير المفتاح لدى مزوّده، وهو إجراء خارجي مكلف
# قد يمتد أثره إلى بوابة الدفع وحساب السحابة. منعه قبل الالتزام يكلّف ثانية.
#
# والخطّافات المحلية **وسيلة راحة لا بوابة**: `--no-verify` يتخطّاها تقنيًا
# (وهو ممنوع بحكم الدستور §6(3)). البوابة الحاكمة هي CI على طلب الدمج.
#
# ولهذا السبب نفسه لا يكفي فحص **الحالة الراهنة**: سرٌّ أُضيف في التزام ثم
# حُذف في الذي يليه يمرّ نظيفًا في `--all` بينما هو قائم في التاريخ ومكشوف لكل
# من يستنسخ المستودع. الوضعان `--range` و`--history` يفحصان **كل سطر أُضيف**
# في كل التزام من المدى، لا الشجرة الأخيرة وحدها.
#
# الاستخدام:
#   bash scripts/secret-scan.sh                  فحص الملفات المُدرَجة (pre-commit)
#   bash scripts/secret-scan.sh --all            فحص كل الملفات المتعقَّبة (الشجرة الراهنة)
#   bash scripts/secret-scan.sh --range <revs>   كل سطر أُضيف في التزامات المدى
#                                                (pre-push · CI على طلب الدمج)
#                                                مثال: --range origin/main..HEAD
#                                                      --range <sha> --not --remotes
#   bash scripts/secret-scan.sh --history        كل سطر أُضيف في كل التزام من كل مرجع
#
# لماذا `--history` ليس الوضع الافتراضي في كل تشغيل: كلفته تنمو مع عمر
# المستودع، وتشغيله في كل بناء يُبطئ الخط بلا مقابل — السر الجديد يمسكه
# `--range` على التزامات الطلب قبل أن يصير تاريخًا. `--history` يُشغَّل عند
# إغلاق شريحة وعند التدقيق الدوري.
#
# الخروج: 0 نظيف · 1 سرّ مرصود **أو تعذّر الفحص** (خطأ git لا يُقرأ نظافة) ·
#         2 خطأ استدعاء.
# =============================================================================

set -uo pipefail

SCRIPT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# M4 — يعمل من جذر المستودع أيًّا كان مجلد الاستدعاء: `git ls-files` و`git grep`
# نسبيّان إلى المجلد الحالي، فاستدعاؤه من مجلد فرعي كان يفحص جزءًا ويقول «نظيف».
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "secret-scan: ليس مستودع git" >&2; exit 2; }
cd "$ROOT" || exit 2

# M5 — الاستثناءات تُقرأ من ملف الإعداد وحده: متغيّر بيئة لا يُسكِت الكاشف.
unset SECRET_SCAN_EXCLUDE_GLOBS
# shellcheck source=config/shift.env
. "$SCRIPT_ROOT/scripts/config/shift.env" || exit 2

MODE="${1:-staged}"
FAILED=0

red()   { printf '\033[31m%s\033[0m\n' "$1"; }
green() { printf '\033[32m%s\033[0m\n' "$1"; }

TMP="$(mktemp -d)" || exit 2
trap 'rm -rf "$TMP"' EXIT

# ── أنماط الأسرار — مُعرَّفة مرة واحدة ويستعملها كل وضع ──────────────────────
# الأنماط تغطي الصيغ الشائعة لمفاتيح المزوّدين وقواعد البيانات والرموز، مع
# تجنّب الإيجابيات الكاذبة على القوالب والأمثلة.
#
# الصنف (PATTERN_CLASS):
#   P — صيغة مزوّد مُعرَّفة: تعمل على **كل** ملف، بما فيه Markdown والوثائق
#       وقوالب `.env.example` — مفتاحٌ حقيقي في وثيقة تسريبٌ كأي تسريب. تُسقَط
#       فقط قيمةٌ ظاهرة الوهمية (`EXAMPLE` · `xxxxxx` · `<...>`).
#   U — رابط بكلمة مرور (`scheme://user:pass@host`): كـP، وتُسقَط كلمة مرور وهمية.
#   G — قاعدة عامة (اسم يوحي بسر = قيمة): تُستثنى منها مسارات
#       SECRET_SCAN_EXCLUDE_GLOBS (قوالب · وثائق · Markdown) وتُسقَط القيم الوهمية.
#   Y — كـG، ومحصورة في ملفات YAML (`password: value` في كود TS/JS نوعٌ لا قيمة).
PATTERN_LABELS=(
    "مفتاح خاص (PEM)"
    "مفتاح AWS"
    "مفتاح Google API"
    "حساب خدمة Google"
    "مفتاح بوابة دفع (sk_/rk_ live/test)"
    "رمز Slack"
    "رابط Slack webhook"
    "رمز GitHub"
    "رمز GitHub (github_pat_)"
    "رمز GitLab (glpat-)"
    "مفتاح Anthropic (sk-ant-)"
    "مفتاح OpenAI (sk-proj- / sk-)"
    "JWT مُضمَّن"
    "رابط بكلمة مرور (scheme://user:pass@host)"
    "كلمة مرور بقيمة حقيقية"
    "متغيّر سرّي بقيمة (KEY=value)"
    "كلمة مرور في YAML (password: value)"
)
PATTERN_REGEXES=(
    '-----BEGIN [A-Z ]*PRIVATE KEY-----'
    'AKIA[0-9A-Z]{16}'
    'AIza[0-9A-Za-z_-]{35}'
    '"type"[[:space:]]*:[[:space:]]*"service_account"'
    '[rs]k_(live|test)_[0-9A-Za-z]{16,}'
    'xox[baprs]-[0-9A-Za-z-]{10,}'
    'hooks\.slack\.com/services/[A-Za-z0-9_/]{20,}'
    'gh[pousr]_[0-9A-Za-z]{36}'
    'github_pat_[0-9A-Za-z_]{22,}'
    'glpat-[0-9A-Za-z_-]{20,}'
    'sk-ant-[A-Za-z0-9_-]{20,}'
    'sk-(proj-|svcacct-)?[A-Za-z0-9_-]{32,}'
    'eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.'
    '[A-Za-z][A-Za-z0-9+.-]*://[^/[:space:]:@"'"'"'<>]+:[^/[:space:]@"'"'"'<>]+@[A-Za-z0-9._-]+'
    '(password|passwd|secret|api_?key|token)[[:space:]]*[=:][[:space:]]*["'"'"'][^"'"'"'{}$]{12,}["'"'"']'
    '^[[:space:]]*(-[[:space:]]+)?(export[[:space:]]+)?[A-Z0-9_]*(PASSWORD|PASSWD|SECRET|_KEY|_TOKEN)[A-Z0-9_]*=[^[:space:]=]'
    '(^|[^A-Za-z0-9_-])[A-Za-z0-9_-]*(password|passwd|secret)[A-Za-z0-9_-]*[[:space:]]*:[[:space:]]+[^[:space:]#]'
)
PATTERN_CLASS=(P P P P P P P P P P P P P U G G Y)

# حساسية حالة الأحرف — لكل نمط على حدة (1 = بلا حساسية).
#
# أنماط المزوّدين تصف **صيغًا مُعرَّفة الحالة**: مفتاح AWS أحرفه كبيرة
# بحكم صيغته، و`ghp_` و`xoxb-` و`eyJ` كذلك. فحصها بـ`-i` يُلغي خصوصية
# الصيغة ويحوّل أي كتلة base64 كبيرة إلى مصنع إنذارات كاذبة: أول تشغيل
# للوضع التاريخي رصد «مفتاح AWS» بحرف صغير واحد داخل صورة PNG مُرمَّزة في
# شعار — وهو ما لا يكون مفتاحًا أبدًا.
#
# نمطا `password = "..."` و`password: value` بلا حساسية: `PASSWORD=` و`ApiKey:`
# و`Token =` صيغ حقيقية يكتبها البشر بأي حالة. أما `KEY=value` فبالأحرف الكبيرة
# حصرًا — صيغة متغيّرات البيئة — كي لا يُقرأ `primary_key=True` سرًّا. وهو مُقيَّد
# بشكل سطر الإسناد في ملفات البيئة والصدفة وقوائم compose: الاسم في أول السطر
# (بعد `export ` أو `- ` اختيارًا) و`=` بلا مسافات. فثوابت الكود مثل
# `const API_KEY = process.env.API_KEY` و`CACHE_KEY = 'settings'` لا تُقرأ سرًّا —
# إنذارٌ كاذب على كود عادي يدفع إلى `--no-verify`، وهو أسوأ من الثغرة التي يسدّها.
PATTERN_ICASE=(0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 1)

# أصول بصرية وخطوط — تُستثنى من فحص القيم في كل الأوضاع ولكل الأصناف.
# سرٌّ مدفون داخل صورة أو خط ليس مسار تسريب معتبرًا، بينما محتواها
# المُرمَّز base64 يُنتج تطابقات عشوائية مع أي نمط طويل بلا استثناء.
ASSET_GLOBS=('*.svg' '*.png' '*.jpg' '*.jpeg' '*.gif' '*.ico' '*.webp'
             '*.woff' '*.woff2' '*.ttf' '*.eot' '*.otf' '*.pdf')
ASSET_EXCLUDES=()
for g in "${ASSET_GLOBS[@]}"; do ASSET_EXCLUDES+=(":(exclude)$g"); done

# الاستثناءات المُعدَّة (قوالب · وثائق · Markdown) — للصنفين G وY وحدهما.
# `read -ra` لا `for g in $VAR`: التوسيع غير المقتبس يُوسّع `*.md` إلى ملفات
# المجلد الحالي قبل أن يصل إلى المقارنة (L2).
read -ra CONFIG_GLOBS <<<"${SECRET_SCAN_EXCLUDE_GLOBS:-}"

path_is_config_excluded() {
    local p="$1" g
    for g in "${CONFIG_GLOBS[@]}"; do
        # shellcheck disable=SC2053  # المطابقة بالنمط مقصودة
        [[ "$p" == $g ]] && return 0
    done
    return 1
}

# قيمة ظاهرة الوهمية: فارغة · مرجع متغيّر أو استدعاء · كلمة قالب معروفة.
value_is_placeholder() {
    local v="$1"
    v="${v#[\"\']}"; v="${v%[\"\'\;,]}"; v="${v%[\"\']}"
    [ -z "$v" ] && return 0
    local lc="${v,,}"
    local starts='^[$%<{[(*@`]'
    local words='(change_?me|example|placeholder|dummy|your[_-]|xxxx|redacted|replace|secret[_ -]?manager|\{\{|\$\{|\$\(|\(|\))'
    local bare='^(null|none|nil|true|false|empty|secret|password|pass|passwd|test|string|required|optional|undefined)$'
    [[ "$lc" =~ $starts ]] && return 0
    [[ "$lc" =~ $words ]] && return 0
    [[ "$lc" =~ $bare ]] && return 0
    return 1
}

# رمزُ مزوّد ظاهر الوهمية (توثيق مزوّد · مثال في وثيقة).
token_is_placeholder() {
    local fake='(EXAMPLE|[xX]{6,}|0{10,}|<|\.\.\.)'
    [[ "$1" =~ $fake ]]
}

# يقرّر هل يُحتسَب السطر المطابق: $1 الصنف · $2 الأحرف بلا حساسية · $3 النمط ·
# $4 المسار · $5 نص السطر.
hit_counts() {
    local cls="$1" icase="$2" re="$3" path="$4" content="$5" tok val rc=1
    [ "$icase" -eq 1 ] && shopt -s nocasematch
    # المطابقة على نص السطر وحده: سجلّ المدى يحمل المسار أيضًا، ومطابقةٌ في
    # المسار ليست سرًّا.
    if [[ "$content" =~ $re ]]; then tok="${BASH_REMATCH[0]}"; else shopt -u nocasematch; return 1; fi
    shopt -u nocasematch
    case "$cls" in
        P)  token_is_placeholder "$tok" || rc=0 ;;
        U)  val="${tok#*://}"; val="${val%@*}"; val="${val#*:}"
            value_is_placeholder "$val" || token_is_placeholder "$val" || rc=0 ;;
        G|Y)
            if [ "$cls" = Y ]; then
                case "$path" in *.yml|*.yaml) ;; *) return 1 ;; esac
            fi
            path_is_config_excluded "$path" && return 1
            # القيمة: ما بعد أول `=` أو `:` في المطابقة حتى أول فراغ.
            val="${tok#*[=:]}${content#*"${tok}"}"
            val="${val#"${val%%[![:space:]]*}"}"
            if [[ "$val" =~ ^\"([^\"]*)\" ]] || [[ "$val" =~ ^\'([^\']*)\' ]]; then
                val="${BASH_REMATCH[1]}"
            else
                val="${val%%[[:space:]#]*}"
            fi
            value_is_placeholder "$val" || rc=0 ;;
    esac
    return "$rc"
}

# يقرأ سجلات `<path>\x1f<loc>\x1f<content>` على stdin لنمطٍ واحد، ويطبع المحتسَب.
filter_hits() {
    local cls="$1" icase="$2" re="$3" path loc content
    while IFS=$'\x1f' read -r path loc content; do
        hit_counts "$cls" "$icase" "$re" "$path" "$content" \
            && printf '%s:%s: %s\n' "$path" "$loc" "$content"
    done
}

report() {  # $1 العنوان · $2 الإصابات
    [ -n "$2" ] || return 0
    red "✗ $1:"
    printf '%s\n' "$2" | head -10 | sed 's/^/    /'
    FAILED=1
}

scan_error() {
    red "✗ تعذّر الفحص ($1) — خطأ git لا يُقرأ «نظيفًا»"
    FAILED=1
}

# ملفات البيئة: `.env` و`.env.<أي شيء>`، والاستثناء الوحيد `.env.example`
# (قالب بأسماء المفاتيح وقيم وهمية).
env_files() { grep -E '(^|/)\.env(\..+)?$' | grep -vE '(^|/)\.env\.example$' || true; }

# ═════════════════════════════════════════════════════════════════════════════
# وضعا المدى والتاريخ — كل سطر أُضيف في كل التزام من المدى
# ═════════════════════════════════════════════════════════════════════════════
# لماذا `git log -p` لا `git grep <كل البصمات>`: تمرير آلاف البصمات معاملاتٍ يتجاوز
# حدّ سطر الأوامر («Argument list too long»)، وكان الخطأ يُبتلَع فيُبلَّغ تاريخٌ
# فيه سرّ «نظيفًا» (H1). `git log -p` يمرّ على التاريخ مرة واحدة كتيّار، ويرى كل
# سطر أُضيف — فكل محتوى وُجد يومًا في أي التزام أُضيف في التزامٍ ما.
#   · `--no-renames`: نقلُ ملف من مسار مستثنى إلى غير مستثنى يُرى إضافةً كاملة.
#   · `--diff-merges=first-parent`: ما أُدخِل في حلّ دمج يُرى أيضًا.
if [ "$MODE" = "--history" ] || [ "$MODE" = "--range" ]; then
    if [ "$MODE" = "--history" ]; then
        REVS=(--all); TITLE="الفحص التاريخي"
    else
        shift
        [ "$#" -gt 0 ] || { echo "الاستخدام: secret-scan.sh --range <revs…>" >&2; exit 2; }
        REVS=("$@"); TITLE="فحص المدى ($*)"
    fi

    REV_COUNT=$(git rev-list --count "${REVS[@]}" 2>/dev/null) || { red "✗ مدى غير صالح: ${REVS[*]}"; exit 1; }
    echo "$TITLE — $REV_COUNT التزامًا"
    echo
    if [ "$REV_COUNT" -eq 0 ]; then
        green "$TITLE: لا التزامات للفحص"
        exit 0
    fi

    # ملف بيئة أُضيف أو عُدِّل يومًا ما في المدى، ولو حُذف بعدها
    if ! git -c core.quotePath=false log --no-renames --diff-filter=ACMRT \
            --format= --name-only -z "${REVS[@]}" >"$TMP/names" 2>"$TMP/err"; then
        scan_error "أسماء الملفات: $(head -1 "$TMP/err")"
    fi
    EVER_ENV=$(tr '\0' '\n' <"$TMP/names" | env_files | sort -u)
    if [ -n "$EVER_ENV" ]; then
        red "✗ ملف بيئة كان مُتعقَّبًا في المدى:"
        printf '%s\n' "$EVER_ENV" | sed 's/^/    /'
        echo "    حذفه لاحقًا لا يزيله من التاريخ — العلاج تدوير كل مفتاح فيه (RS-003)"
        FAILED=1
    fi

    if ! git -c core.quotePath=false log -p --no-color --no-ext-diff --no-textconv \
            --no-renames --diff-merges=first-parent -U0 --format='commit %h' \
            "${REVS[@]}" -- . "${ASSET_EXCLUDES[@]}" >"$TMP/log" 2>"$TMP/err"; then
        scan_error "git log: $(head -1 "$TMP/err")"
    fi

    # سجلٌّ لكل سطر مضاف: <path>\x1f<sha>:<line>\x1f<content>
    # آلة حالة: سطر داخل كتلة (hunk) يبدأ دائمًا بـ' ' أو '+' أو '-' أو '\'،
    # فسطر مضاف نصّه `++ x` لا يُقرأ ترويسة `+++ b/…`.
    awk '
        /^commit / { sha=$2; path=""; inhdr=0; next }
        /^diff --git / { inhdr=1; path=""; next }
        inhdr && /^\+\+\+ / {
            p=substr($0,5); sub(/\t$/,"",p)
            if (p=="/dev/null") path=""; else { sub(/^b\//,"",p); path=p }
            next
        }
        /^@@/ {
            inhdr=0
            if (match($0,/\+[0-9]+/)) ln=substr($0,RSTART+1,RLENGTH-1)+0
            next
        }
        !inhdr && /^\+/ && path!="" { printf "%s\x1f%s:%d\x1f%s\n", path, sha, ln, substr($0,2); ln++; next }
    ' "$TMP/log" >"$TMP/added"

    for i in "${!PATTERN_REGEXES[@]}"; do
        icf=(); [ "${PATTERN_ICASE[$i]}" -eq 1 ] && icf=(-i)
        hits=$(grep -aE "${icf[@]}" -e "${PATTERN_REGEXES[$i]}" "$TMP/added" \
            | filter_hits "${PATTERN_CLASS[$i]}" "${PATTERN_ICASE[$i]}" "${PATTERN_REGEXES[$i]}")
        report "${PATTERN_LABELS[$i]} — في المدى" "$hits"
    done

    echo
    if [ "$FAILED" -eq 1 ]; then
        red "$TITLE: فشل"
        echo
        echo "سرٌّ في التاريخ مكشوف لكل من يستنسخ المستودع، ولو لم يعد في الحالة"
        echo "الراهنة. العلاج تدوير المفتاح لدى مزوّده — لا حذف الملف."
        exit 1
    fi
    green "$TITLE: نظيف — $REV_COUNT التزامًا"
    exit 0
fi

# ═════════════════════════════════════════════════════════════════════════════
# الوضعان الراهنان — المُدرَج أو كل المتعقَّب
# ═════════════════════════════════════════════════════════════════════════════
# قائمة الملفات مفصولة بـNUL: اسمٌ فيه فراغ كان يُقسَم كلمتين فيُتخطّى (H3).
# و`ACMRT` لا `ACM`: ملفٌ أُعيدت تسميته أو تغيّر نوعه محتواه جديدٌ على الفهرس (H4).
if [ "$MODE" = "--all" ]; then
    git -c core.quotePath=false ls-files -z >"$TMP/files" 2>"$TMP/err" || scan_error "git ls-files: $(head -1 "$TMP/err")"
elif [ "$MODE" = "staged" ]; then
    git -c core.quotePath=false diff --cached --name-only -z --diff-filter=ACMRT >"$TMP/files" 2>"$TMP/err" \
        || scan_error "git diff: $(head -1 "$TMP/err")"
else
    echo "وضع غير معروف: $MODE  (الأوضاع: [--all | --range <revs> | --history])" >&2
    exit 2
fi

FILES=()
while IFS= read -r -d '' f; do FILES+=("$f"); done <"$TMP/files"

if [ "${#FILES[@]}" -eq 0 ]; then
    [ "$FAILED" -eq 1 ] && { red "فحص الأسرار: فشل"; exit 1; }
    green "لا ملفات للفحص"
    exit 0
fi

# ── 1) منع إدراج .env ────────────────────────────────────────────────────────
ENV_FILES=$(printf '%s\n' "${FILES[@]}" | env_files)
if [ -n "$ENV_FILES" ]; then
    red "✗ محاولة إدراج ملف بيئة:"
    printf '%s\n' "$ENV_FILES" | sed 's/^/    /'
    echo "    ملفات .env مُستثناة في .gitignore — لا تُدرَج بأي حال (RS-003)"
    FAILED=1
fi

# ── 2) أنماط الأسرار ─────────────────────────────────────────────────────────
#
# يُستعمل `git grep` لا حلقة `grep` لكل ملف: الحلقة تُنتج «عدد الملفات × عدد
# الأنماط» عملية منفصلة، فيتجاوز فحصُ `--all` الدقيقتين على مستودع فيه آلاف
# الأصول — وهو زمن يقع على المسار الحرج لكل تشغيل CI ولكل التزام. `git grep`
# يقرأ الفهرس مرة ويوازي داخليًا.
#
# وضع ما قبل الالتزام: الفهرس وحده، ومحصورًا بالملفات المُدرَجة بمواصفات
# `:(literal)` — اسمٌ فيه `*` أو `[` لا يُقرأ نمطًا.
GREP_SCOPE=(); GREP_WHERE=()
if [ "$MODE" = "staged" ]; then
    GREP_WHERE=(--cached)
    for f in "${FILES[@]}"; do GREP_SCOPE+=(":(literal)$f"); done
fi

for i in "${!PATTERN_REGEXES[@]}"; do
    icf=(); [ "${PATTERN_ICASE[$i]}" -eq 1 ] && icf=(-i)
    git -c core.quotePath=false grep -I -n -z "${GREP_WHERE[@]}" "${icf[@]}" -E \
        -e "${PATTERN_REGEXES[$i]}" -- "${GREP_SCOPE[@]}" "${ASSET_EXCLUDES[@]}" \
        >"$TMP/hits" 2>"$TMP/err"
    rc=$?
    # git grep: 0 = تطابق · 1 = لا تطابق · غير ذلك = خطأ لا يُقرأ نظافة.
    if [ "$rc" -gt 1 ]; then
        scan_error "git grep: $(head -1 "$TMP/err")"
        continue
    fi
    hits=$(tr '\0' '\037' <"$TMP/hits" \
        | filter_hits "${PATTERN_CLASS[$i]}" "${PATTERN_ICASE[$i]}" "${PATTERN_REGEXES[$i]}")
    report "${PATTERN_LABELS[$i]}" "$hits"
done

echo
if [ "$FAILED" -eq 1 ]; then
    red "فحص الأسرار: فشل"
    echo
    echo "السر المدفوع يبقى في تاريخ Git بعد حذفه، وعلاجه تدوير المفتاح لدى"
    echo "مزوّده لا تعديل الملف. لا تتخطَّ هذا الفحص — CI يعيده على طلب الدمج."
    exit 1
fi
green "فحص الأسرار: نظيف"
exit 0

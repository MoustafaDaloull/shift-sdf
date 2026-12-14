---
document_type: Framework Template
framework: Shift SDF
file: templates/design/global-navigation-map.md
version: 0.1.0
status: DRAFT
origin: Shift SDF 0.2.5 — the row grammar read by scripts/route-check.sh (GATE-FE-05 · GATE-FE-06)
language: ar
generalization: reviewed
---

# قالب — `global-navigation-map.md` — سجل المسارات (خريطة التنقل العامة)

> **أين يُنسخ:** سجل بوابة الإدارة إلى `ADMIN_ROUTE_MAP` (افتراضًا `docs/02-design/admin/global-navigation-map.md`)، وسجل تطبيق العملاء — إن كان للمشروع تطبيقان — إلى `CLIENT_ROUTE_MAP` (افتراضًا `docs/00-product/global-navigation-map.md`). المسار والقسم من `scripts/config/shift.env`؛ والقسم (`ADMIN_ROUTE_SECTION` · `CLIENT_ROUTE_SECTION`) للرسائل والإحالة فقط.
>
> **frontmatter الوثيقة عند الاستخدام:**

```yaml
---
document_type: Global Navigation Map
document_title: سجل المسارات — {{بوابة الإدارة | تطبيق العملاء}}
project_name: {{PROJECT_NAME}}
document_version: "{{X.Y}}"
document_status: {{Draft | Approved}}
language: ar
owner: {{OWNER}}
last_updated: {{DATE}}
---
```

## قواعد هذه الوثيقة

- **هذا السجل مصدر المسارات الوحيد.** كل مسار في كود الواجهة (`routes.tsx` · `routes.ts` — `ROUTE_FILE_NAMES`) يُنسخ **حرفيًّا** من صفّ هنا ولا يُشتق؛ وبوابة `QG-ROUTES` (`scripts/route-check.sh`) تُحمّر كل مسار بلا صفّ، وكل مسار نسبي أو مجزّأ على أبٍ وابن، وكل ملف مسارات خارج مجلد موديوله المالك.
- **ملف محمي:** تعديله يحتاج مرجع طلب تغيير أو قرار كسائر المسارات المحمية.
- **بنية الصفّ ثابتة** لأن البوابة تقرؤها بالموضع: الخلية الأولى المعرّف بين علامتَي كود، والثانية المسار بين علامتَي كود، و**الخامسة المالك** (`ROUTE_OWNER_COLUMN`)، و**الأخيرة الحالة**. لا عمود يُضاف قبل المالك، وعمود يُضاف لاحقًا يُضاف قبل الحالة.
- **المعرّف:** `RT-{{MODULE_CODE}}-NNN` في سجل الإدارة، و`RT-CLI-{{MODULE_CODE}}-NNN` في سجل العملاء (`CLIENT_ROUTE_ROW_PREFIX`) — ثابت لا يُعاد ترقيمه. صفّ عملاء خارج `RT-CLI-*` أو يدّعي مسارًا تحت فضاء الإدارة (`ADMIN_ROUTE_NAMESPACE`) فسادُ سجل يُوقف البوابة، والمسار نفسه في السجلين تصادم.
- **المسار** مطلق يبدأ بـ`/`، بمعاملاته بصيغة الموجِّه (`/admin/{{module}}/:id`)؛ ومسارات الإدارة كلها تحت فضاء الإدارة.
- **المالك** قيمة واحدة بلا زخرفة: `MOD-NN` (منه يُشتق مجلد الموديول المالك)، أو `نظام`/`system` لمسار يعيش في `src/app/`. و`MOD-NN→MOD-MM` = الأول يملك المواصفة والثاني مرجع استهلاك. وملكية مشتركة `MOD-NN/MOD-MM` تُستثنى من البناء حتى يُحسم مالك واحد.
- **الحالة:** `APPROVED` وحدها (`ROUTE_ALLOWED_STATUSES`) يجوز بناء كود عليها؛ `PROPOSED` · `DEFERRED` صفوفٌ مستثناة بنصّ قرارها، وكتابة مسارها في الكود خرق لا استثناء صامت.
- شاشة بلا صفّ `APPROVED` يبقى حقل `Route` لها في خطة التنفيذ غير قابل للملء.

---

# سجل المسارات — {{بوابة الإدارة | تطبيق العملاء}}

> {{التطبيق ونطاقه · فضاء المسارات · آخر قرار غيّر السجل — DEC-ID}}

---

## 1. المسارات

| المعرّف | المسار | الشاشة | عنوان التنقل | المالك | رابط مباشر | الحالة |
|---|---|---|---|---|---|---|
| `RT-{{MODULE_CODE}}-001` | `/admin/{{module}}` | SCR-{{MODULE_CODE}}-NNN | {{النص في القائمة}} | MOD-NN | {{نعم — من إشعار/رسالة · لا}} | `APPROVED` |
| `RT-{{MODULE_CODE}}-002` | `/admin/{{module}}/:id` | SCR-{{MODULE_CODE}}-NNN | {{—}} | MOD-NN | {{نعم}} | `PROPOSED` |
| `RT-{{MODULE_CODE}}-NNN` | `/admin/login` | {{—}} | {{—}} | نظام | {{لا}} | `APPROVED` |

> في سجل العملاء: `| \`RT-CLI-{{MODULE_CODE}}-001\` | \`/{{module}}\` | … | MOD-NN | … | \`APPROVED\` |` — والبنية نفسها.

---

## 2. القرارات المرجعية

| القرار | الأثر على السجل |
|---|---|
| {{DEC-ID / CR}} | {{ما أضافه أو غيّره أو استثناه}} |

---

## سجل الإصدارات

| الإصدار | التاريخ | التغيير | الحالة |
|---|---|---|---|
| 1.0 | {{DATE}} | الإصدار الأول — {{N}} مسارًا | Draft |
